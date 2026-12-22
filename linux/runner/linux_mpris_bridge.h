#ifndef RUNNER_LINUX_MPRIS_BRIDGE_H_
#define RUNNER_LINUX_MPRIS_BRIDGE_H_

#include <gio/gio.h>

#include <cstdint>
#include <functional>
#include <string>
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
// Always runs on the GLib main loop thread.
class LinuxMprisBridge {
 public:
  using StateCallback = std::function<void(const LinuxMediaSnapshot&)>;

  LinuxMprisBridge();
  ~LinuxMprisBridge();

  LinuxMprisBridge(const LinuxMprisBridge&) = delete;
  LinuxMprisBridge& operator=(const LinuxMprisBridge&) = delete;

  void Start(StateCallback callback);
  void Stop();

  LinuxMediaSnapshot GetCurrentSnapshot();

  bool Play();
  bool Pause();
  bool Next();
  bool Previous();
  bool Seek(int64_t position_ms);
  bool VolumeUp();
  bool VolumeDown();

 private:
  struct PlayerInfo {
    std::string bus_name;
    std::string track_id;
    std::string art_url;
    LinuxMediaSnapshot snapshot;
  };

  static bool IsMprisBusName(const std::string& name);
  static bool IsOwnSessionBusName(const std::string& name);
  static int64_t CurrentEpochMs();

  void RefreshAllPlayers();
  bool QueryPlayerInfo(const std::string& bus_name, PlayerInfo* out_info);
  void SelectAndEmit(bool force_emit);
  bool CallPlayerMethod(const char* method_name, GVariant* parameters);
  bool AdjustVolume(int delta_percent);
  int32_t QuerySystemVolumePercent();
  std::vector<uint8_t> LoadArtworkForUrl(const std::string& art_url);

  static gboolean OnVolumePollTimer(gpointer user_data);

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
  guint volume_poll_timer_id_ = 0;

  StateCallback callback_;
  std::vector<PlayerInfo> players_;
  std::string active_bus_name_;
  std::string active_track_id_;
  LinuxMediaSnapshot last_snapshot_;
  bool has_emitted_ = false;

  std::string cached_art_url_;
  std::vector<uint8_t> cached_art_bytes_;
};

}  // namespace zync

#endif  // RUNNER_LINUX_MPRIS_BRIDGE_H_
