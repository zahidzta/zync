#include "windows_gsmtc_bridge.h"

#include <windows.h>

#include <endpointvolume.h>
#include <mmdeviceapi.h>

#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Media.Control.h>
#include <winrt/Windows.Storage.Streams.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <condition_variable>
#include <cstring>
#include <cwctype>
#include <functional>
#include <mutex>
#include <queue>
#include <string>
#include <thread>
#include <utility>
#include <vector>

namespace {

using winrt::Windows::Media::Control::GlobalSystemMediaTransportControlsSession;
using winrt::Windows::Media::Control::
    GlobalSystemMediaTransportControlsSessionManager;
using winrt::Windows::Media::Control::
    GlobalSystemMediaTransportControlsSessionPlaybackStatus;

constexpr int64_t kWindowsToUnixEpochTicks = 116444736000000000LL;
constexpr int64_t kTicksPerMillisecond = 10000LL;
constexpr uint32_t kMaxArtworkBytes = 524288;
constexpr float kVolumeStepScalar = 0.05f;

void CopyHStringToUtf8Buffer(const winrt::hstring& input,
                             char* dest,
                             size_t dest_size) {
  if (dest_size == 0) {
    return;
  }
  std::memset(dest, 0, dest_size);
  if (input.empty()) {
    return;
  }
  const int wide_len = static_cast<int>(input.size());
  const int required = ::WideCharToMultiByte(
      CP_UTF8, 0, input.c_str(), wide_len, nullptr, 0, nullptr, nullptr);
  if (required <= 0) {
    return;
  }
  std::string utf8(static_cast<size_t>(required), '\0');
  const int converted = ::WideCharToMultiByte(
      CP_UTF8, 0, input.c_str(), wide_len, utf8.data(), required, nullptr,
      nullptr);
  if (converted <= 0) {
    return;
  }

  size_t copy_len = static_cast<size_t>(converted);
  if (copy_len >= dest_size) {
    copy_len = dest_size - 1;
    // Avoid splitting a multi-byte UTF-8 sequence when truncating.
    while (copy_len > 0 &&
           (static_cast<unsigned char>(utf8[copy_len]) & 0xC0) == 0x80) {
      --copy_len;
    }
  }
  std::memcpy(dest, utf8.data(), copy_len);
  dest[copy_len] = '\0';
}

int64_t CurrentUtcEpochMs() {
  const auto now = std::chrono::system_clock::now().time_since_epoch();
  return std::chrono::duration_cast<std::chrono::milliseconds>(now).count();
}

int32_t MapPlaybackStatus(
    GlobalSystemMediaTransportControlsSessionPlaybackStatus status) {
  switch (status) {
    case GlobalSystemMediaTransportControlsSessionPlaybackStatus::Playing:
      return kZyncPlaybackPlaying;
    case GlobalSystemMediaTransportControlsSessionPlaybackStatus::Paused:
      return kZyncPlaybackPaused;
    case GlobalSystemMediaTransportControlsSessionPlaybackStatus::Changing:
      return kZyncPlaybackBuffering;
    case GlobalSystemMediaTransportControlsSessionPlaybackStatus::Closed:
    case GlobalSystemMediaTransportControlsSessionPlaybackStatus::Opened:
    case GlobalSystemMediaTransportControlsSessionPlaybackStatus::Stopped:
      return kZyncPlaybackStopped;
    default:
      return kZyncPlaybackUnknown;
  }
}

bool IsOwnZyncSession(
    const GlobalSystemMediaTransportControlsSession& session) {
  if (!session) {
    return false;
  }
  try {
    const auto app_id = session.SourceAppUserModelId();
    std::wstring lower(app_id.c_str());
    for (wchar_t& ch : lower) {
      ch = static_cast<wchar_t>(std::towlower(ch));
    }
    return lower.find(L"zync") != std::wstring::npos;
  } catch (...) {
    return false;
  }
}

bool SnapshotsEqual(const ZyncGsmtcSnapshot& a,
                    const std::vector<uint8_t>& art_a,
                    const ZyncGsmtcSnapshot& b,
                    const std::vector<uint8_t>& art_b) {
  return std::strcmp(a.title, b.title) == 0 &&
         std::strcmp(a.artist, b.artist) == 0 && a.status == b.status &&
         a.position_ms == b.position_ms && a.duration_ms == b.duration_ms &&
         a.can_play == b.can_play && a.can_pause == b.can_pause &&
         a.can_next == b.can_next && a.can_previous == b.can_previous &&
         a.can_seek == b.can_seek && a.volume_percent == b.volume_percent &&
         art_a == art_b;
}

class VolumeChangeCallback final : public IAudioEndpointVolumeCallback {
 public:
  explicit VolumeChangeCallback(std::function<void()> on_change)
      : on_change_(std::move(on_change)) {}

  void Detach() {
    std::lock_guard<std::mutex> lock(mutex_);
    on_change_ = nullptr;
  }

  IFACEMETHODIMP_(ULONG) AddRef() override {
    return static_cast<ULONG>(++ref_count_);
  }

  IFACEMETHODIMP_(ULONG) Release() override {
    const LONG remaining = --ref_count_;
    if (remaining == 0) {
      delete this;
    }
    return static_cast<ULONG>(remaining);
  }

  IFACEMETHODIMP QueryInterface(REFIID riid, void** ppv_object) override {
    if (ppv_object == nullptr) {
      return E_POINTER;
    }
    if (riid == __uuidof(IUnknown) ||
        riid == __uuidof(IAudioEndpointVolumeCallback)) {
      *ppv_object = static_cast<IAudioEndpointVolumeCallback*>(this);
      AddRef();
      return S_OK;
    }
    *ppv_object = nullptr;
    return E_NOINTERFACE;
  }

  IFACEMETHODIMP OnNotify(PAUDIO_VOLUME_NOTIFICATION_DATA) override {
    std::function<void()> cb;
    {
      std::lock_guard<std::mutex> lock(mutex_);
      cb = on_change_;
    }
    if (cb) {
      cb();
    }
    return S_OK;
  }

 private:
  ~VolumeChangeCallback() = default;

  std::atomic<LONG> ref_count_{1};
  std::mutex mutex_;
  std::function<void()> on_change_;
};

class GsmtcBridgeImpl {
 public:
  GsmtcBridgeImpl(ZyncGsmtcStateCallback callback, void* user_data)
      : callback_(callback), user_data_(user_data) {
    std::memset(&latest_snapshot_, 0, sizeof(latest_snapshot_));
    latest_snapshot_.status = kZyncPlaybackStopped;
    latest_snapshot_.volume_percent = -1;
    worker_ = std::thread([this]() { WorkerLoop(); });
    EnqueueTask([this]() { InitializeManager(); });
  }

  ~GsmtcBridgeImpl() {
    {
      std::lock_guard<std::mutex> lock(queue_mutex_);
      stopping_ = true;
    }
    queue_cv_.notify_all();
    if (worker_.joinable()) {
      worker_.join();
    }
  }

  bool GetSnapshot(ZyncGsmtcSnapshot* out_snapshot,
                   uint8_t* out_artwork,
                   uint32_t artwork_capacity,
                   uint32_t* out_artwork_size) {
    if (out_snapshot == nullptr) {
      return false;
    }
    std::lock_guard<std::mutex> lock(snapshot_mutex_);
    *out_snapshot = latest_snapshot_;
    if (out_artwork_size != nullptr) {
      const uint32_t size = static_cast<uint32_t>(latest_artwork_.size());
      if (out_artwork != nullptr && artwork_capacity >= size && size > 0) {
        std::memcpy(out_artwork, latest_artwork_.data(), size);
        *out_artwork_size = size;
      } else {
        *out_artwork_size = 0;
      }
    }
    return true;
  }

  bool Play() {
    return RunCommand([](const GlobalSystemMediaTransportControlsSession& s) {
      const auto info = s.GetPlaybackInfo();
      if (info) {
        const auto controls = info.Controls();
        if (controls.IsPlayEnabled()) {
          return s.TryPlayAsync().get();
        }
        if (controls.IsPlayPauseToggleEnabled() &&
            info.PlaybackStatus() !=
                GlobalSystemMediaTransportControlsSessionPlaybackStatus::
                    Playing) {
          return s.TryTogglePlayPauseAsync().get();
        }
      }
      return s.TryPlayAsync().get();
    });
  }

  bool Pause() {
    return RunCommand([](const GlobalSystemMediaTransportControlsSession& s) {
      const auto info = s.GetPlaybackInfo();
      if (info) {
        const auto controls = info.Controls();
        if (controls.IsPauseEnabled()) {
          return s.TryPauseAsync().get();
        }
        if (controls.IsPlayPauseToggleEnabled() &&
            info.PlaybackStatus() ==
                GlobalSystemMediaTransportControlsSessionPlaybackStatus::
                    Playing) {
          return s.TryTogglePlayPauseAsync().get();
        }
      }
      return s.TryPauseAsync().get();
    });
  }

  bool Next() {
    return RunCommand([](const GlobalSystemMediaTransportControlsSession& s) {
      return s.TrySkipNextAsync().get();
    });
  }

  bool Previous() {
    return RunCommand([](const GlobalSystemMediaTransportControlsSession& s) {
      return s.TrySkipPreviousAsync().get();
    });
  }

  bool Seek(int64_t position_ms) {
    return RunCommand(
        [position_ms](const GlobalSystemMediaTransportControlsSession& s) {
          const int64_t clamped_ms = position_ms < 0 ? 0 : position_ms;
          int64_t start_ticks = 0;
          const auto timeline = s.GetTimelineProperties();
          if (timeline) {
            start_ticks = timeline.StartTime().count();
          }
          const int64_t target_ticks =
              start_ticks + (clamped_ms * kTicksPerMillisecond);
          return s.TryChangePlaybackPositionAsync(target_ticks).get();
        });
  }

  bool AdjustVolume(float delta) {
    bool result = false;
    std::mutex done_mutex;
    std::condition_variable done_cv;
    bool finished = false;

    EnqueueTask([this, delta, &result, &done_mutex, &done_cv, &finished]() {
      try {
        if (!EnsureAudioEndpoint()) {
          result = false;
        } else {
          BOOL muted = FALSE;
          endpoint_volume_->GetMute(&muted);
          float current = 0.0f;
          HRESULT hr = endpoint_volume_->GetMasterVolumeLevelScalar(&current);
          if (FAILED(hr)) {
            ReleaseAudioEndpoint();
            if (EnsureAudioEndpoint()) {
              endpoint_volume_->GetMute(&muted);
              hr = endpoint_volume_->GetMasterVolumeLevelScalar(&current);
            }
          }
          if (SUCCEEDED(hr)) {
            if (delta > 0.0f && muted) {
              endpoint_volume_->SetMute(FALSE, nullptr);
            }
            const float target = std::clamp(current + delta, 0.0f, 1.0f);
            hr = endpoint_volume_->SetMasterVolumeLevelScalar(target, nullptr);
            result = SUCCEEDED(hr);
          }
        }
      } catch (...) {
        result = false;
      }
      {
        std::lock_guard<std::mutex> lock(done_mutex);
        finished = true;
      }
      done_cv.notify_one();
      RefreshSnapshot(false);
    });

    std::unique_lock<std::mutex> lock(done_mutex);
    done_cv.wait(lock, [&finished]() { return finished; });
    return result;
  }

 private:
  void EnqueueTask(std::function<void()> task) {
    {
      std::lock_guard<std::mutex> lock(queue_mutex_);
      if (stopping_) {
        return;
      }
      tasks_.push(std::move(task));
    }
    queue_cv_.notify_one();
  }

  void EnqueueDelayedTask(std::chrono::milliseconds delay,
                          std::function<void()> task) {
    const auto when = std::chrono::steady_clock::now() + delay;
    {
      std::lock_guard<std::mutex> lock(queue_mutex_);
      if (stopping_) {
        return;
      }
      delayed_tasks_.emplace_back(when, std::move(task));
    }
    queue_cv_.notify_one();
  }

  void WorkerLoop() {
    winrt::init_apartment(winrt::apartment_type::multi_threaded);

    while (true) {
      std::function<void()> task;
      {
        std::unique_lock<std::mutex> lock(queue_mutex_);
        while (true) {
          if (stopping_ && tasks_.empty()) {
            delayed_tasks_.clear();
            break;
          }
          const auto now = std::chrono::steady_clock::now();
          for (auto it = delayed_tasks_.begin(); it != delayed_tasks_.end();) {
            if (it->first <= now) {
              tasks_.push(std::move(it->second));
              it = delayed_tasks_.erase(it);
            } else {
              ++it;
            }
          }
          if (!tasks_.empty()) {
            task = std::move(tasks_.front());
            tasks_.pop();
            break;
          }
          if (delayed_tasks_.empty()) {
            queue_cv_.wait(lock);
          } else {
            auto next_deadline = delayed_tasks_.front().first;
            for (const auto& entry : delayed_tasks_) {
              if (entry.first < next_deadline) {
                next_deadline = entry.first;
              }
            }
            queue_cv_.wait_until(lock, next_deadline);
          }
        }
        if (stopping_ && !task) {
          break;
        }
      }
      try {
        task();
      } catch (...) {
      }
    }

    ShutdownWinRtObjects();
    winrt::uninit_apartment();
  }

  void InitializeManager() {
    EnsureAudioEndpoint();
    try {
      manager_ = GlobalSystemMediaTransportControlsSessionManager::RequestAsync()
                     .get();
      if (!manager_) {
        return;
      }
      current_session_changed_token_ = manager_.CurrentSessionChanged(
          [this](const GlobalSystemMediaTransportControlsSessionManager&,
                 const winrt::Windows::Media::Control::
                     CurrentSessionChangedEventArgs&) {
            EnqueueTask([this]() { RefreshBoundSession(); });
          });
      sessions_changed_token_ = manager_.SessionsChanged(
          [this](
              const GlobalSystemMediaTransportControlsSessionManager&,
              const winrt::Windows::Media::Control::SessionsChangedEventArgs&) {
            EnqueueTask([this]() { RefreshBoundSession(); });
          });
      RefreshBoundSession();
    } catch (...) {
    }
  }

  GlobalSystemMediaTransportControlsSession ResolveTargetSession() {
    if (!manager_) {
      return nullptr;
    }
    auto current = manager_.GetCurrentSession();
    if (current && IsOwnZyncSession(current)) {
      current = nullptr;
    }
    if (current) {
      try {
        const auto info = current.GetPlaybackInfo();
        if (info &&
            info.PlaybackStatus() ==
                GlobalSystemMediaTransportControlsSessionPlaybackStatus::
                    Playing) {
          return current;
        }
      } catch (...) {
      }
    }

    GlobalSystemMediaTransportControlsSession first_non_zync{nullptr};
    try {
      const auto sessions = manager_.GetSessions();
      if (sessions) {
        for (uint32_t i = 0; i < sessions.Size(); ++i) {
          const auto candidate = sessions.GetAt(i);
          if (!candidate || IsOwnZyncSession(candidate)) {
            continue;
          }
          if (!first_non_zync) {
            first_non_zync = candidate;
          }
          try {
            const auto info = candidate.GetPlaybackInfo();
            if (info &&
                info.PlaybackStatus() ==
                    GlobalSystemMediaTransportControlsSessionPlaybackStatus::
                        Playing) {
              return candidate;
            }
          } catch (...) {
          }
        }
      }
    } catch (...) {
    }

    return current ? current : first_non_zync;
  }

  void RevokeSessionTokens() {
    if (!active_session_) {
      return;
    }
    try {
      if (playback_info_token_.value != 0) {
        active_session_.PlaybackInfoChanged(playback_info_token_);
      }
      if (media_props_token_.value != 0) {
        active_session_.MediaPropertiesChanged(media_props_token_);
      }
      if (timeline_token_.value != 0) {
        active_session_.TimelinePropertiesChanged(timeline_token_);
      }
    } catch (...) {
    }
    playback_info_token_ = {};
    media_props_token_ = {};
    timeline_token_ = {};
    active_session_ = nullptr;
  }

  void RefreshBoundSession() {
    auto next_session = ResolveTargetSession();
    const bool same_session = (active_session_ == next_session);

    if (!same_session) {
      RevokeSessionTokens();
      active_session_ = next_session;
      if (active_session_) {
        try {
          playback_info_token_ = active_session_.PlaybackInfoChanged(
              [this](const GlobalSystemMediaTransportControlsSession&,
                     const winrt::Windows::Media::Control::
                         PlaybackInfoChangedEventArgs&) {
                EnqueueTask([this]() { RefreshSnapshot(false); });
              });
          media_props_token_ = active_session_.MediaPropertiesChanged(
              [this](const GlobalSystemMediaTransportControlsSession&,
                     const winrt::Windows::Media::Control::
                         MediaPropertiesChangedEventArgs&) {
                EnqueueTask([this]() { RefreshSnapshot(true); });
              });
          timeline_token_ = active_session_.TimelinePropertiesChanged(
              [this](const GlobalSystemMediaTransportControlsSession&,
                     const winrt::Windows::Media::Control::
                         TimelinePropertiesChangedEventArgs&) {
                EnqueueTask([this]() { RefreshSnapshot(false); });
              });
        } catch (...) {
          RevokeSessionTokens();
        }
      }
    }
    RefreshSnapshot(true);
  }

  void RefreshSnapshot(bool refresh_artwork) {
    ZyncGsmtcSnapshot next{};
    next.status = kZyncPlaybackStopped;
    next.volume_percent = QueryVolumePercent();
    std::vector<uint8_t> next_artwork;
    bool track_changed = false;
    uint64_t pending_art_gen = 0;

    if (active_session_) {
      std::string app_id_utf8;
      try {
        char app_id_buf[256];
        CopyHStringToUtf8Buffer(active_session_.SourceAppUserModelId(),
                                app_id_buf, sizeof(app_id_buf));
        app_id_utf8 = app_id_buf;
      } catch (...) {
      }

      try {
        const auto playback_info = active_session_.GetPlaybackInfo();
        if (playback_info) {
          next.status = MapPlaybackStatus(playback_info.PlaybackStatus());
          const auto controls = playback_info.Controls();
          next.can_play =
              controls.IsPlayEnabled() || controls.IsPlayPauseToggleEnabled();
          next.can_pause =
              controls.IsPauseEnabled() || controls.IsPlayPauseToggleEnabled();
          next.can_next = controls.IsNextEnabled();
          next.can_previous = controls.IsPreviousEnabled();
          next.can_seek = controls.IsPlaybackPositionEnabled();
        }
      } catch (...) {
      }

      try {
        const auto media_props =
            active_session_.TryGetMediaPropertiesAsync().get();
        if (media_props) {
          CopyHStringToUtf8Buffer(media_props.Title(), next.title,
                                  sizeof(next.title));
          CopyHStringToUtf8Buffer(media_props.Artist(), next.artist,
                                  sizeof(next.artist));
          const std::string art_key = app_id_utf8 + "\n" + next.title + "\n" +
                                      next.artist;
          track_changed = (art_key != cached_artwork_key_);
          if (refresh_artwork || track_changed || cached_artwork_.empty()) {
            cached_artwork_key_ = art_key;
            cached_artwork_.clear();
            try {
              const auto thumb_ref = media_props.Thumbnail();
              if (thumb_ref) {
                const auto stream = thumb_ref.OpenReadAsync().get();
                if (stream) {
                  const uint64_t raw_size = stream.Size();
                  if (raw_size > 0 && raw_size <= kMaxArtworkBytes) {
                    const uint32_t byte_count = static_cast<uint32_t>(raw_size);
                    winrt::Windows::Storage::Streams::DataReader reader(stream);
                    const uint32_t loaded = reader.LoadAsync(byte_count).get();
                    if (loaded > 0) {
                      cached_artwork_.resize(loaded);
                      reader.ReadBytes(cached_artwork_);
                    }
                    reader.Close();
                  }
                  stream.Close();
                }
              }
            } catch (...) {
              cached_artwork_.clear();
            }
          }
          next_artwork = cached_artwork_;
          if (track_changed) {
            pending_art_gen = ++artwork_generation_;
          }
        }
      } catch (...) {
      }

      try {
        const auto timeline = active_session_.GetTimelineProperties();
        if (timeline) {
          const int64_t start_ms =
              std::chrono::duration_cast<std::chrono::milliseconds>(
                  timeline.StartTime())
                  .count();
          const int64_t end_ms =
              std::chrono::duration_cast<std::chrono::milliseconds>(
                  timeline.EndTime())
                  .count();
          const int64_t pos_ms =
              std::chrono::duration_cast<std::chrono::milliseconds>(
                  timeline.Position())
                  .count();

          const int64_t relative_pos = pos_ms - start_ms;
          next.position_ms = relative_pos < 0 ? 0 : relative_pos;
          if (end_ms > start_ms) {
            next.duration_ms = end_ms - start_ms;
          } else if (end_ms > 0) {
            next.duration_ms = end_ms;
          }

          const int64_t updated_ticks =
              timeline.LastUpdatedTime().time_since_epoch().count();
          if (updated_ticks > kWindowsToUnixEpochTicks) {
            next.updated_at_epoch_ms =
                (updated_ticks - kWindowsToUnixEpochTicks) /
                kTicksPerMillisecond;
          } else {
            next.updated_at_epoch_ms = CurrentUtcEpochMs();
          }
        }
      } catch (...) {
      }
    } else {
      ++artwork_generation_;
      cached_artwork_key_.clear();
      cached_artwork_.clear();
    }

    if (next.updated_at_epoch_ms == 0) {
      next.updated_at_epoch_ms = CurrentUtcEpochMs();
    }

    bool changed = false;
    {
      std::lock_guard<std::mutex> lock(snapshot_mutex_);
      if (!has_emitted_ || !SnapshotsEqual(latest_snapshot_, latest_artwork_,
                                           next, next_artwork)) {
        latest_snapshot_ = next;
        latest_artwork_ = std::move(next_artwork);
        has_emitted_ = true;
        changed = true;
      }
    }

    if (changed && callback_ != nullptr) {
      std::lock_guard<std::mutex> lock(snapshot_mutex_);
      const uint8_t* art_ptr =
          latest_artwork_.empty() ? nullptr : latest_artwork_.data();
      const uint32_t art_size = static_cast<uint32_t>(latest_artwork_.size());
      callback_(&latest_snapshot_, art_ptr, art_size, user_data_);
    }

    if (track_changed && pending_art_gen != 0 && active_session_) {
      EnqueueDelayedTask(std::chrono::milliseconds(400),
                         [this, pending_art_gen]() {
                           if (artwork_generation_ == pending_art_gen &&
                               active_session_) {
                             RefreshSnapshot(true);
                           }
                         });
      EnqueueDelayedTask(std::chrono::milliseconds(1500),
                         [this, pending_art_gen]() {
                           if (artwork_generation_ == pending_art_gen &&
                               active_session_) {
                             RefreshSnapshot(true);
                           }
                         });
    }
  }

  template <typename Fn>
  bool RunCommand(Fn&& fn) {
    bool result = false;
    std::mutex done_mutex;
    std::condition_variable done_cv;
    bool finished = false;

    EnqueueTask([this, &fn, &result, &done_mutex, &done_cv, &finished]() {
      try {
        if (!active_session_) {
          RefreshBoundSession();
        }
        auto session = active_session_;
        if (!session) {
          session = ResolveTargetSession();
        }
        if (session) {
          result = fn(session);
        }
      } catch (...) {
        result = false;
      }
      {
        std::lock_guard<std::mutex> lock(done_mutex);
        finished = true;
      }
      done_cv.notify_one();
      RefreshBoundSession();
      EnqueueDelayedTask(std::chrono::milliseconds(250),
                         [this]() { RefreshBoundSession(); });
      EnqueueDelayedTask(std::chrono::milliseconds(800),
                         [this]() { RefreshBoundSession(); });
    });

    std::unique_lock<std::mutex> lock(done_mutex);
    done_cv.wait(lock, [&finished]() { return finished; });
    return result;
  }

  bool EnsureAudioEndpoint() {
    if (endpoint_volume_ != nullptr) {
      return true;
    }
    if (device_enumerator_ == nullptr) {
      const HRESULT hr = ::CoCreateInstance(
          __uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
          __uuidof(IMMDeviceEnumerator),
          reinterpret_cast<void**>(&device_enumerator_));
      if (FAILED(hr) || device_enumerator_ == nullptr) {
        return false;
      }
    }
    if (audio_device_ == nullptr) {
      const HRESULT hr = device_enumerator_->GetDefaultAudioEndpoint(
          eRender, eMultimedia, &audio_device_);
      if (FAILED(hr) || audio_device_ == nullptr) {
        return false;
      }
    }
    const HRESULT hr = audio_device_->Activate(
        __uuidof(IAudioEndpointVolume), CLSCTX_ALL, nullptr,
        reinterpret_cast<void**>(&endpoint_volume_));
    if (FAILED(hr) || endpoint_volume_ == nullptr) {
      audio_device_->Release();
      audio_device_ = nullptr;
      return false;
    }
    volume_callback_ = new VolumeChangeCallback(
        [this]() { EnqueueTask([this]() { RefreshSnapshot(false); }); });
    endpoint_volume_->RegisterControlChangeNotify(volume_callback_);
    return true;
  }

  void ReleaseAudioEndpoint() {
    if (volume_callback_ != nullptr) {
      volume_callback_->Detach();
    }
    if (endpoint_volume_ != nullptr) {
      if (volume_callback_ != nullptr) {
        endpoint_volume_->UnregisterControlChangeNotify(volume_callback_);
      }
      endpoint_volume_->Release();
      endpoint_volume_ = nullptr;
    }
    if (volume_callback_ != nullptr) {
      volume_callback_->Release();
      volume_callback_ = nullptr;
    }
    if (audio_device_ != nullptr) {
      audio_device_->Release();
      audio_device_ = nullptr;
    }
    if (device_enumerator_ != nullptr) {
      device_enumerator_->Release();
      device_enumerator_ = nullptr;
    }
  }

  int32_t QueryVolumePercent() {
    if (!EnsureAudioEndpoint()) {
      return -1;
    }
    BOOL muted = FALSE;
    float scalar = 0.0f;
    HRESULT hr = endpoint_volume_->GetMute(&muted);
    if (SUCCEEDED(hr)) {
      hr = endpoint_volume_->GetMasterVolumeLevelScalar(&scalar);
    }
    if (FAILED(hr)) {
      ReleaseAudioEndpoint();
      if (!EnsureAudioEndpoint()) {
        return -1;
      }
      muted = FALSE;
      hr = endpoint_volume_->GetMute(&muted);
      if (SUCCEEDED(hr)) {
        hr = endpoint_volume_->GetMasterVolumeLevelScalar(&scalar);
      }
      if (FAILED(hr)) {
        return -1;
      }
    }
    if (muted) {
      return 0;
    }
    return std::clamp(static_cast<int32_t>(std::lround(scalar * 100.0f)), 0,
                      100);
  }

  void ShutdownWinRtObjects() {
    ReleaseAudioEndpoint();
    RevokeSessionTokens();
    if (manager_) {
      try {
        if (current_session_changed_token_.value != 0) {
          manager_.CurrentSessionChanged(current_session_changed_token_);
        }
        if (sessions_changed_token_.value != 0) {
          manager_.SessionsChanged(sessions_changed_token_);
        }
      } catch (...) {
      }
      current_session_changed_token_ = {};
      sessions_changed_token_ = {};
      manager_ = nullptr;
    }
  }

  ZyncGsmtcStateCallback callback_;
  void* user_data_;

  std::mutex queue_mutex_;
  std::condition_variable queue_cv_;
  std::queue<std::function<void()>> tasks_;
  std::vector<std::pair<std::chrono::steady_clock::time_point,
                        std::function<void()>>>
      delayed_tasks_;
  bool stopping_ = false;
  std::thread worker_;

  std::mutex snapshot_mutex_;
  ZyncGsmtcSnapshot latest_snapshot_{};
  std::vector<uint8_t> latest_artwork_;
  bool has_emitted_ = false;

  uint64_t artwork_generation_ = 0;
  std::string cached_artwork_key_;
  std::vector<uint8_t> cached_artwork_;

  GlobalSystemMediaTransportControlsSessionManager manager_{nullptr};
  GlobalSystemMediaTransportControlsSession active_session_{nullptr};
  winrt::event_token current_session_changed_token_{};
  winrt::event_token sessions_changed_token_{};
  winrt::event_token playback_info_token_{};
  winrt::event_token media_props_token_{};
  winrt::event_token timeline_token_{};

  IMMDeviceEnumerator* device_enumerator_ = nullptr;
  IMMDevice* audio_device_ = nullptr;
  IAudioEndpointVolume* endpoint_volume_ = nullptr;
  VolumeChangeCallback* volume_callback_ = nullptr;
};

}  // namespace

extern "C" {

void* ZyncGsmtcCreate(ZyncGsmtcStateCallback callback, void* user_data) {
  return new GsmtcBridgeImpl(callback, user_data);
}

void ZyncGsmtcDestroy(void* handle) {
  auto* impl = static_cast<GsmtcBridgeImpl*>(handle);
  delete impl;
}

bool ZyncGsmtcGetSnapshot(void* handle,
                          ZyncGsmtcSnapshot* out_snapshot,
                          uint8_t* out_artwork,
                          uint32_t artwork_capacity,
                          uint32_t* out_artwork_size) {
  if (handle == nullptr) {
    return false;
  }
  return static_cast<GsmtcBridgeImpl*>(handle)->GetSnapshot(
      out_snapshot, out_artwork, artwork_capacity, out_artwork_size);
}

bool ZyncGsmtcPlay(void* handle) {
  if (handle == nullptr) {
    return false;
  }
  return static_cast<GsmtcBridgeImpl*>(handle)->Play();
}

bool ZyncGsmtcPause(void* handle) {
  if (handle == nullptr) {
    return false;
  }
  return static_cast<GsmtcBridgeImpl*>(handle)->Pause();
}

bool ZyncGsmtcNext(void* handle) {
  if (handle == nullptr) {
    return false;
  }
  return static_cast<GsmtcBridgeImpl*>(handle)->Next();
}

bool ZyncGsmtcPrevious(void* handle) {
  if (handle == nullptr) {
    return false;
  }
  return static_cast<GsmtcBridgeImpl*>(handle)->Previous();
}

bool ZyncGsmtcSeek(void* handle, int64_t position_ms) {
  if (handle == nullptr) {
    return false;
  }
  return static_cast<GsmtcBridgeImpl*>(handle)->Seek(position_ms);
}

bool ZyncGsmtcVolumeUp(void* handle) {
  if (handle == nullptr) {
    return false;
  }
  return static_cast<GsmtcBridgeImpl*>(handle)->AdjustVolume(kVolumeStepScalar);
}

bool ZyncGsmtcVolumeDown(void* handle) {
  if (handle == nullptr) {
    return false;
  }
  return static_cast<GsmtcBridgeImpl*>(handle)->AdjustVolume(
      -kVolumeStepScalar);
}

}  // extern "C"
