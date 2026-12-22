#ifndef RUNNER_LINUX_MPRIS_BRIDGE_H_
#define RUNNER_LINUX_MPRIS_BRIDGE_H_

#include <gio/gio.h>

#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <deque>
#include <functional>
#include <mutex>
#include <string>
#include <thread>
#include <utility>
#include <vector>

namespace zync {

struct LinuxMediaSnapshot {
  std::string title;
  std::string artist;
  // "playing", "paused", "stopped"
  std::string status = "stopped";
  int64_t position_ms = 0;
  int64_t duration_ms = 0;
  int64_t updated_at_epoch_ms = 0;
  bool has_updated_at = false;
  bool can_play = false;
  bool can_pause = false;
  bool can_next = false;
  bool can_previous = false;
  bool can_seek = false;
  // -1 when unavailable, 0..100 when known.
  int32_t volume_percent = -1;
  std::vector<uint8_t> artwork_bytes;

  bool operator==(const LinuxMediaSnapshot& other) const {
    return title == other.title && artist == other.artist &&
           status == other.status && position_ms == other.position_ms &&
           duration_ms == other.duration_ms &&
           updated_at_epoch_ms == other.updated_at_epoch_ms &&
           has_updated_at == other.has_updated_at &&
           can_play == other.can_play && can_pause == other.can_pause &&
           can_next == other.can_next && can_previous == other.can_previous &&
           can_seek == other.can_seek &&
           volume_percent == other.volume_percent &&
           artwork_bytes == other.artwork_bytes;
  }

  bool operator!=(const LinuxMediaSnapshot& other) const {
    return !(*this == other);
  }
};

// Observes and controls external MPRIS2 players over the Linux session D-Bus.
// All blocking D-Bus and audio-volume subprocess calls run on a dedicated
// background worker thread so the GTK/GLib main loop never stalls.
class LinuxMprisBridge {
 public:
  using StateCallback = std::function<void(const LinuxMediaSnapshot&)>;
  using CommandCallback = std::function<void(bool)>;

  LinuxMprisBridge();
  ~LinuxMprisBridge();

  LinuxMprisBridge(const LinuxMprisBridge&) = delete;
  LinuxMprisBridge& operator=(const LinuxMprisBridge&) = delete;

  void Start(StateCallback callback);
  void Stop();

  // Returns the latest cached snapshot immediately without blocking.
  LinuxMediaSnapshot GetCurrentSnapshot();

  // Schedules a coalesced background MPRIS refresh.
  void RequestRefresh();

  void PlayAsync(CommandCallback done);
  void PauseAsync(CommandCallback done);
  void NextAsync(CommandCallback done);
  void PreviousAsync(CommandCallback done);
  void SeekAsync(int64_t position_ms, CommandCallback done);
  void VolumeUpAsync(CommandCallback done);
  void VolumeDownAsync(CommandCallback done);

 private:
  enum class VolumeBackend {
    kUnknown,
    kWpctl,
    kPactl,
    kNone,
  };

  struct PlayerInfo {
    std::string bus_name;
    std::string track_id;
    std::string art_url;
    LinuxMediaSnapshot snapshot;
  };

  static bool IsMprisBusName(const std::string& name);
  static bool IsOwnSessionBusName(const std::string& name);
  static int64_t CurrentEpochMs();

  void WorkerLoop();
  bool EnqueueTask(std::function<void()> task);
  void EnqueueDelayedTask(std::chrono::milliseconds delay,
                          std::function<void()> task);
  void ScheduleCoalescedRefresh(int delay_ms);
  void DispatchPlayerCommand(const char* method_name, CommandCallback done);

  // Worker-thread-only methods.
  void RefreshAllPlayers();
  bool QueryPlayerInfo(const std::string& bus_name, PlayerInfo* out_info);
  void SelectAndEmit(bool force_emit);
  bool CallPlayerMethod(const char* method_name, GVariant* parameters);
  bool SeekInternal(int64_t position_ms);
  bool AdjustVolume(int delta_percent);
  void PollSystemVolume();
  int32_t QuerySystemVolumePercent();
  bool TryQueryWpctlVolume(int32_t* out_percent);
  bool TryQueryPactlVolume(int32_t* out_percent);
  bool TrySetWpctlVolume(int target_percent, bool unmute);
  bool TrySetPactlVolume(int target_percent, bool unmute);
  std::vector<uint8_t> LoadArtworkForUrl(const std::string& art_url);

  // GLib main-loop D-Bus signal handlers (non-blocking).
  static void OnNameOwnerChanged(GDBusConnection* connection,
                                 const gchar* sender_name,
                                 const gchar* object_path,
                                 const gchar* interface_name,
                                 const gchar* signal_name,
                                 GVariant* parameters,
                                 gpointer user_data);

  static void OnPropertiesChanged(GDBusConnection* connection,
                                  const gchar* sender_name,
                                  const gchar* object_path,
                                  const gchar* interface_name,
                                  const gchar* signal_name,
                                  GVariant* parameters,
                                  gpointer user_data);

  static void OnSeeked(GDBusConnection* connection,
                       const gchar* sender_name,
                       const gchar* object_path,
                       const gchar* interface_name,
                       const gchar* signal_name,
                       GVariant* parameters,
                       gpointer user_data);

  GDBusConnection* connection_ = nullptr;
  guint name_owner_sub_id_ = 0;
  guint props_changed_sub_id_ = 0;
  guint seeked_sub_id_ = 0;

  StateCallback callback_;

  std::thread worker_;
  std::mutex queue_mutex_;
  std::condition_variable queue_cv_;
  std::deque<std::function<void()>> tasks_;
  std::vector<std::pair<std::chrono::steady_clock::time_point,
                        std::function<void()>>>
      delayed_tasks_;
  bool stopping_ = false;
  bool refresh_pending_ = false;
  std::chrono::steady_clock::time_point refresh_earliest_{};

  std::mutex snapshot_mutex_;
  LinuxMediaSnapshot last_snapshot_;
  bool has_emitted_ = false;

  // Worker-thread-only state.
  std::vector<PlayerInfo> players_;
  std::string active_bus_name_;
  std::string active_track_id_;
  std::string cached_art_url_;
  std::vector<uint8_t> cached_art_bytes_;
  VolumeBackend volume_backend_ = VolumeBackend::kUnknown;
  int32_t cached_system_volume_ = -1;
  std::chrono::steady_clock::time_point next_volume_poll_{};
};

}  // namespace zync

#endif  // RUNNER_LINUX_MPRIS_BRIDGE_H_
