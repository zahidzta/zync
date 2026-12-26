#include "windows_media_channel.h"

#include <flutter/event_stream_handler_functions.h>
#include <flutter/standard_method_codec.h>

#include <string>
#include <variant>

namespace {

constexpr char kMethodChannelName[] = "dev.zync.zync/windows_media";
constexpr char kEventChannelName[] = "dev.zync.zync/windows_media_events";
constexpr uint32_t kArtworkBufferCapacity = 524288;

}  // namespace

WindowsMediaChannel::WindowsMediaChannel(HWND hwnd,
                                         flutter::BinaryMessenger* messenger)
    : hwnd_(hwnd) {
  gsmtc_handle_ =
      ZyncGsmtcCreate(&WindowsMediaChannel::OnGsmtcStateChanged, this);

  method_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, kMethodChannelName,
          &flutter::StandardMethodCodec::GetInstance());

  method_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) { HandleMethodCall(call, std::move(result)); });

  event_channel_ =
      std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
          messenger, kEventChannelName,
          &flutter::StandardMethodCodec::GetInstance());

  auto stream_handler =
      std::make_unique<flutter::StreamHandlerFunctions<flutter::EncodableValue>>(
          [this](
              const flutter::EncodableValue*,
              std::unique_ptr<flutter::EventSink<flutter::EncodableValue>>&&
                  events) {
            event_sink_ = std::move(events);
            ZyncGsmtcSnapshot snapshot{};
            std::vector<uint8_t> artwork(kArtworkBufferCapacity);
            uint32_t artwork_size = 0;
            if (ZyncGsmtcGetSnapshot(gsmtc_handle_, &snapshot, artwork.data(),
                                     kArtworkBufferCapacity, &artwork_size)) {
              artwork.resize(artwork_size);
              event_sink_->Success(
                  flutter::EncodableValue(SnapshotToMap(snapshot, artwork)));
            }
            return nullptr;
          },
          [this](const flutter::EncodableValue*) {
            event_sink_.reset();
            return nullptr;
          });

  event_channel_->SetStreamHandler(std::move(stream_handler));
}

WindowsMediaChannel::~WindowsMediaChannel() {
  if (method_channel_) {
    method_channel_->SetMethodCallHandler(nullptr);
  }
  if (event_channel_) {
    event_channel_->SetStreamHandler(nullptr);
  }
  event_sink_.reset();

  if (gsmtc_handle_ != nullptr) {
    ZyncGsmtcDestroy(gsmtc_handle_);
    gsmtc_handle_ = nullptr;
  }
}

void WindowsMediaChannel::OnGsmtcStateChanged(const ZyncGsmtcSnapshot* snapshot,
                                              const uint8_t* artwork_data,
                                              uint32_t artwork_size,
                                              void* user_data) {
  if (snapshot == nullptr || user_data == nullptr) {
    return;
  }
  auto* self = static_cast<WindowsMediaChannel*>(user_data);
  {
    std::lock_guard<std::mutex> lock(self->pending_mutex_);
    self->pending_snapshot_ = *snapshot;
    if (artwork_data != nullptr && artwork_size > 0) {
      self->pending_artwork_.assign(artwork_data, artwork_data + artwork_size);
    } else {
      self->pending_artwork_.clear();
    }
    self->has_pending_update_ = true;
  }
  if (::IsWindow(self->hwnd_)) {
    ::PostMessage(self->hwnd_, kWmMediaUpdate, 0, 0);
  }
}

void WindowsMediaChannel::DrainPendingUpdates() {
  ZyncGsmtcSnapshot snapshot{};
  std::vector<uint8_t> artwork;
  {
    std::lock_guard<std::mutex> lock(pending_mutex_);
    if (!has_pending_update_) {
      return;
    }
    snapshot = pending_snapshot_;
    artwork = pending_artwork_;
    has_pending_update_ = false;
  }

  if (event_sink_) {
    event_sink_->Success(
        flutter::EncodableValue(SnapshotToMap(snapshot, artwork)));
  }
}

void WindowsMediaChannel::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = call.method_name();

  if (method == "getState") {
    ZyncGsmtcSnapshot snapshot{};
    std::vector<uint8_t> artwork(kArtworkBufferCapacity);
    uint32_t artwork_size = 0;
    if (!ZyncGsmtcGetSnapshot(gsmtc_handle_, &snapshot, artwork.data(),
                              kArtworkBufferCapacity, &artwork_size)) {
      result->Error("unavailable", "GSMTC handle unavailable.");
      return;
    }
    artwork.resize(artwork_size);
    result->Success(flutter::EncodableValue(SnapshotToMap(snapshot, artwork)));
    return;
  }

  if (method == "play") {
    result->Success(flutter::EncodableValue(ZyncGsmtcPlay(gsmtc_handle_)));
    return;
  }

  if (method == "pause") {
    result->Success(flutter::EncodableValue(ZyncGsmtcPause(gsmtc_handle_)));
    return;
  }

  if (method == "next") {
    result->Success(flutter::EncodableValue(ZyncGsmtcNext(gsmtc_handle_)));
    return;
  }

  if (method == "previous") {
    result->Success(flutter::EncodableValue(ZyncGsmtcPrevious(gsmtc_handle_)));
    return;
  }

  if (method == "seek") {
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
    if (args == nullptr) {
      result->Error("invalid_args", "Expected map with positionMs.");
      return;
    }
    const auto it = args->find(flutter::EncodableValue("positionMs"));
    if (it == args->end()) {
      result->Error("invalid_args", "Missing positionMs argument.");
      return;
    }
    int64_t position_ms = 0;
    if (const auto* val64 = std::get_if<int64_t>(&it->second)) {
      position_ms = *val64;
    } else if (const auto* val32 = std::get_if<int32_t>(&it->second)) {
      position_ms = *val32;
    } else {
      result->Error("invalid_args", "positionMs must be an integer.");
      return;
    }
    result->Success(
        flutter::EncodableValue(ZyncGsmtcSeek(gsmtc_handle_, position_ms)));
    return;
  }

  if (method == "volumeUp") {
    result->Success(flutter::EncodableValue(ZyncGsmtcVolumeUp(gsmtc_handle_)));
    return;
  }

  if (method == "volumeDown") {
    result->Success(
        flutter::EncodableValue(ZyncGsmtcVolumeDown(gsmtc_handle_)));
    return;
  }

  result->NotImplemented();
}

flutter::EncodableMap WindowsMediaChannel::SnapshotToMap(
    const ZyncGsmtcSnapshot& snapshot,
    const std::vector<uint8_t>& artwork) const {
  flutter::EncodableMap map;
  map[flutter::EncodableValue("title")] =
      snapshot.title[0] == '\0'
          ? flutter::EncodableValue()
          : flutter::EncodableValue(std::string(snapshot.title));
  map[flutter::EncodableValue("artist")] =
      snapshot.artist[0] == '\0'
          ? flutter::EncodableValue()
          : flutter::EncodableValue(std::string(snapshot.artist));
  map[flutter::EncodableValue("status")] =
      flutter::EncodableValue(static_cast<int32_t>(snapshot.status));
  map[flutter::EncodableValue("positionMs")] =
      flutter::EncodableValue(snapshot.position_ms);
  map[flutter::EncodableValue("durationMs")] =
      flutter::EncodableValue(snapshot.duration_ms);
  map[flutter::EncodableValue("updatedAtEpochMs")] =
      flutter::EncodableValue(snapshot.updated_at_epoch_ms);
  map[flutter::EncodableValue("canPlay")] =
      flutter::EncodableValue(snapshot.can_play);
  map[flutter::EncodableValue("canPause")] =
      flutter::EncodableValue(snapshot.can_pause);
  map[flutter::EncodableValue("canNext")] =
      flutter::EncodableValue(snapshot.can_next);
  map[flutter::EncodableValue("canPrevious")] =
      flutter::EncodableValue(snapshot.can_previous);
  map[flutter::EncodableValue("canSeek")] =
      flutter::EncodableValue(snapshot.can_seek);
  map[flutter::EncodableValue("volumePercent")] =
      snapshot.volume_percent >= 0
          ? flutter::EncodableValue(snapshot.volume_percent)
          : flutter::EncodableValue();
  if (!artwork.empty()) {
    map[flutter::EncodableValue("artworkBytes")] =
        flutter::EncodableValue(artwork);
  }
  return map;
}
