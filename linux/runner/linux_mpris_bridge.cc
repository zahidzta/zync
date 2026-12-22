#include "linux_mpris_bridge.h"

#include <sys/wait.h>

#include <algorithm>
#include <cctype>
#include <chrono>
#include <cmath>
#include <cstring>

namespace zync {

namespace {

constexpr const char* kMprisPrefix = "org.mpris.MediaPlayer2.";
constexpr const char* kMprisObjectPath = "/org/mpris/MediaPlayer2";
constexpr const char* kMprisPlayerInterface = "org.mpris.MediaPlayer2.Player";
constexpr const char* kDbusPropertiesInterface =
    "org.freedesktop.DBus.Properties";
constexpr int kDbusTimeoutMs = 400;
constexpr gsize kMaxArtworkBytes = 524288;
constexpr int kVolumeStepPercent = 5;

bool RunCommandCapture(const char* const* argv, std::string* out_stdout) {
  g_autofree gchar* std_out = nullptr;
  g_autofree gchar* std_err = nullptr;
  gint exit_status = 0;
  g_autoptr(GError) error = nullptr;
  const gboolean spawned = g_spawn_sync(
      nullptr, const_cast<gchar**>(argv), nullptr, G_SPAWN_SEARCH_PATH, nullptr,
      nullptr, &std_out, &std_err, &exit_status, &error);
  if (!spawned || error != nullptr || !WIFEXITED(exit_status) ||
      WEXITSTATUS(exit_status) != 0) {
    return false;
  }
  if (out_stdout != nullptr && std_out != nullptr) {
    *out_stdout = std_out;
  }
  return true;
}

std::string ToLowerAscii(const std::string& input) {
  std::string out = input;
  std::transform(out.begin(), out.end(), out.begin(), [](unsigned char c) {
    return static_cast<char>(std::tolower(c));
  });
  return out;
}

bool ReadBoolProperty(GVariant* dict, const char* key, bool fallback = false) {
  gboolean value = fallback ? TRUE : FALSE;
  if (g_variant_lookup(dict, key, "b", &value)) {
    return value != FALSE;
  }
  return fallback;
}

int64_t ReadInt64Variant(GVariant* variant) {
  if (variant == nullptr) {
    return 0;
  }
  if (g_variant_is_of_type(variant, G_VARIANT_TYPE_INT64)) {
    return g_variant_get_int64(variant);
  }
  if (g_variant_is_of_type(variant, G_VARIANT_TYPE_UINT64)) {
    return static_cast<int64_t>(g_variant_get_uint64(variant));
  }
  if (g_variant_is_of_type(variant, G_VARIANT_TYPE_INT32)) {
    return static_cast<int64_t>(g_variant_get_int32(variant));
  }
  if (g_variant_is_of_type(variant, G_VARIANT_TYPE_UINT32)) {
    return static_cast<int64_t>(g_variant_get_uint32(variant));
  }
  if (g_variant_is_of_type(variant, G_VARIANT_TYPE_DOUBLE)) {
    return static_cast<int64_t>(g_variant_get_double(variant));
  }
  return 0;
}

std::string ReadMetadataString(GVariant* metadata, const char* key) {
  g_autoptr(GVariant) val = g_variant_lookup_value(metadata, key, nullptr);
  if (val == nullptr) {
    return "";
  }
  if (g_variant_is_of_type(val, G_VARIANT_TYPE_STRING) ||
      g_variant_is_of_type(val, G_VARIANT_TYPE_OBJECT_PATH)) {
    const gchar* raw = g_variant_get_string(val, nullptr);
    return raw != nullptr ? std::string(raw) : "";
  }
  if (g_variant_is_of_type(val, G_VARIANT_TYPE_STRING_ARRAY)) {
    gsize len = 0;
    const gchar** items = g_variant_get_strv(val, &len);
    std::string joined;
    for (gsize i = 0; i < len; ++i) {
      if (items[i] == nullptr || items[i][0] == '\0') {
        continue;
      }
      if (!joined.empty()) {
        joined += ", ";
      }
      joined += items[i];
    }
    g_free(items);
    return joined;
  }
  return "";
}

}  // namespace

LinuxMprisBridge::LinuxMprisBridge() = default;

LinuxMprisBridge::~LinuxMprisBridge() { Stop(); }

bool LinuxMprisBridge::IsMprisBusName(const std::string& name) {
  return name.rfind(kMprisPrefix, 0) == 0;
}

bool LinuxMprisBridge::IsOwnSessionBusName(const std::string& name) {
  return ToLowerAscii(name).find("zync") != std::string::npos;
}

int64_t LinuxMprisBridge::CurrentEpochMs() {
  const auto now = std::chrono::system_clock::now().time_since_epoch();
  return std::chrono::duration_cast<std::chrono::milliseconds>(now).count();
}

void LinuxMprisBridge::Start(StateCallback callback) {
  Stop();
  callback_ = std::move(callback);

  g_autoptr(GError) error = nullptr;
  connection_ = g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, &error);
  if (connection_ == nullptr) {
    return;
  }

  name_owner_sub_id_ = g_dbus_connection_signal_subscribe(
      connection_, "org.freedesktop.DBus", "org.freedesktop.DBus",
      "NameOwnerChanged", "/org/freedesktop/DBus", nullptr,
      G_DBUS_SIGNAL_FLAGS_NONE, &LinuxMprisBridge::OnNameOwnerChanged, this,
      nullptr);

  props_changed_sub_id_ = g_dbus_connection_signal_subscribe(
      connection_, nullptr, kDbusPropertiesInterface, "PropertiesChanged",
      kMprisObjectPath, kMprisPlayerInterface, G_DBUS_SIGNAL_FLAGS_NONE,
      &LinuxMprisBridge::OnPropertiesChanged, this, nullptr);

  seeked_sub_id_ = g_dbus_connection_signal_subscribe(
      connection_, nullptr, kMprisPlayerInterface, "Seeked", kMprisObjectPath,
      nullptr, G_DBUS_SIGNAL_FLAGS_NONE, &LinuxMprisBridge::OnSeeked, this,
      nullptr);

  RefreshAllPlayers();
  SelectAndEmit(true);
  volume_poll_timer_id_ =
      g_timeout_add_seconds(2, &LinuxMprisBridge::OnVolumePollTimer, this);
}

void LinuxMprisBridge::Stop() {
  if (volume_poll_timer_id_ != 0) {
    g_source_remove(volume_poll_timer_id_);
    volume_poll_timer_id_ = 0;
  }
  if (connection_ != nullptr) {
    if (name_owner_sub_id_ != 0) {
      g_dbus_connection_signal_unsubscribe(connection_, name_owner_sub_id_);
      name_owner_sub_id_ = 0;
    }
    if (props_changed_sub_id_ != 0) {
      g_dbus_connection_signal_unsubscribe(connection_, props_changed_sub_id_);
      props_changed_sub_id_ = 0;
    }
    if (seeked_sub_id_ != 0) {
      g_dbus_connection_signal_unsubscribe(connection_, seeked_sub_id_);
      seeked_sub_id_ = 0;
    }
    g_object_unref(connection_);
    connection_ = nullptr;
  }
  players_.clear();
  active_bus_name_.clear();
  active_track_id_.clear();
  cached_art_url_.clear();
  cached_art_bytes_.clear();
  callback_ = nullptr;
  has_emitted_ = false;
}

LinuxMediaSnapshot LinuxMprisBridge::GetCurrentSnapshot() {
  if (connection_ != nullptr) {
    RefreshAllPlayers();
    SelectAndEmit(false);
  }
  return last_snapshot_;
}

bool LinuxMprisBridge::Play() { return CallPlayerMethod("Play", nullptr); }

bool LinuxMprisBridge::Pause() { return CallPlayerMethod("Pause", nullptr); }

bool LinuxMprisBridge::Next() { return CallPlayerMethod("Next", nullptr); }

bool LinuxMprisBridge::Previous() {
  return CallPlayerMethod("Previous", nullptr);
}

bool LinuxMprisBridge::Seek(int64_t position_ms) {
  if (connection_ == nullptr) {
    return false;
  }
  if (active_bus_name_.empty()) {
    RefreshAllPlayers();
    SelectAndEmit(false);
  }
  if (active_bus_name_.empty()) {
    return false;
  }

  const int64_t clamped_ms = position_ms < 0 ? 0 : position_ms;
  const int64_t position_us = clamped_ms * 1000;

  if (!active_track_id_.empty() &&
      g_variant_is_object_path(active_track_id_.c_str())) {
    GVariant* params =
        g_variant_new("(ox)", active_track_id_.c_str(), position_us);
    return CallPlayerMethod("SetPosition", params);
  }

  const int64_t delta_us = (clamped_ms - last_snapshot_.position_ms) * 1000;
  GVariant* params = g_variant_new("(x)", delta_us);
  return CallPlayerMethod("Seek", params);
}

bool LinuxMprisBridge::VolumeUp() { return AdjustVolume(kVolumeStepPercent); }

bool LinuxMprisBridge::VolumeDown() {
  return AdjustVolume(-kVolumeStepPercent);
}

int32_t LinuxMprisBridge::QuerySystemVolumePercent() {
  std::string output;
  const char* const pactl_mute_argv[] = {"pactl", "get-sink-mute",
                                         "@DEFAULT_SINK@", nullptr};
  if (RunCommandCapture(pactl_mute_argv, &output)) {
    if (ToLowerAscii(output).find("yes") != std::string::npos) {
      return 0;
    }
    output.clear();
    const char* const pactl_vol_argv[] = {"pactl", "get-sink-volume",
                                          "@DEFAULT_SINK@", nullptr};
    if (RunCommandCapture(pactl_vol_argv, &output)) {
      const auto pct_pos = output.find('%');
      if (pct_pos != std::string::npos) {
        size_t start = pct_pos;
        while (start > 0 &&
               std::isdigit(static_cast<unsigned char>(output[start - 1]))) {
          --start;
        }
        if (start < pct_pos) {
          const int val = std::atoi(output.substr(start, pct_pos - start).c_str());
          return std::clamp(val, 0, 100);
        }
      }
    }
  }

  output.clear();
  const char* const wpctl_vol_argv[] = {"wpctl", "get-volume",
                                        "@DEFAULT_AUDIO_SINK@", nullptr};
  if (RunCommandCapture(wpctl_vol_argv, &output)) {
    if (output.find("[MUTED]") != std::string::npos) {
      return 0;
    }
    const auto colon = output.find(':');
    if (colon != std::string::npos) {
      const double raw = std::atof(output.c_str() + colon + 1);
      return std::clamp(static_cast<int32_t>(std::lround(raw * 100.0)), 0, 100);
    }
  }

  return -1;
}

bool LinuxMprisBridge::AdjustVolume(int delta_percent) {
  bool adjusted = false;
  const int32_t current_sys = QuerySystemVolumePercent();

  if (current_sys >= 0) {
    const int target = std::clamp(current_sys + delta_percent, 0, 100);
    const std::string target_arg = std::to_string(target) + "%";
    if (delta_percent > 0) {
      const char* const unmute_argv[] = {"pactl", "set-sink-mute",
                                         "@DEFAULT_SINK@", "0", nullptr};
      RunCommandCapture(unmute_argv, nullptr);
    }
    const char* const pactl_set_argv[] = {"pactl", "set-sink-volume",
                                          "@DEFAULT_SINK@", target_arg.c_str(),
                                          nullptr};
    adjusted = RunCommandCapture(pactl_set_argv, nullptr);

    if (!adjusted) {
      if (delta_percent > 0) {
        const char* const wpctl_unmute[] = {"wpctl", "set-mute",
                                            "@DEFAULT_AUDIO_SINK@", "0",
                                            nullptr};
        RunCommandCapture(wpctl_unmute, nullptr);
      }
      const std::string step_arg =
          std::to_string(std::abs(delta_percent)) + (delta_percent >= 0 ? "%+" : "%-");
      const char* const wpctl_set[] = {"wpctl", "set-volume", "-l", "1.0",
                                       "@DEFAULT_AUDIO_SINK@", step_arg.c_str(),
                                       nullptr};
      adjusted = RunCommandCapture(wpctl_set, nullptr);
    }
  }

  if (!adjusted && connection_ != nullptr) {
    if (active_bus_name_.empty()) {
      RefreshAllPlayers();
      SelectAndEmit(false);
    }
    if (!active_bus_name_.empty()) {
      const int32_t base =
          last_snapshot_.volume_percent >= 0 ? last_snapshot_.volume_percent : 50;
      const double target =
          std::clamp((base + delta_percent) / 100.0, 0.0, 1.0);
      g_autoptr(GError) error = nullptr;
      g_autoptr(GVariant) reply = g_dbus_connection_call_sync(
          connection_, active_bus_name_.c_str(), kMprisObjectPath,
          kDbusPropertiesInterface, "Set",
          g_variant_new("(ssv)", kMprisPlayerInterface, "Volume",
                        g_variant_new_double(target)),
          nullptr, G_DBUS_CALL_FLAGS_NONE, kDbusTimeoutMs, nullptr, &error);
      adjusted = (reply != nullptr && error == nullptr);
    }
  }

  if (connection_ != nullptr) {
    RefreshAllPlayers();
  }
  SelectAndEmit(false);
  return adjusted;
}

gboolean LinuxMprisBridge::OnVolumePollTimer(gpointer user_data) {
  auto* self = static_cast<LinuxMprisBridge*>(user_data);
  if (self == nullptr) {
    return G_SOURCE_REMOVE;
  }
  const int32_t sys_vol = self->QuerySystemVolumePercent();
  if (sys_vol >= 0 && sys_vol != self->last_snapshot_.volume_percent) {
    self->SelectAndEmit(false);
  }
  return G_SOURCE_CONTINUE;
}

bool LinuxMprisBridge::CallPlayerMethod(const char* method_name,
                                        GVariant* parameters) {
  if (connection_ == nullptr) {
    if (parameters != nullptr) {
      g_variant_unref(g_variant_ref_sink(parameters));
    }
    return false;
  }
  if (active_bus_name_.empty()) {
    RefreshAllPlayers();
    SelectAndEmit(false);
  }
  if (active_bus_name_.empty()) {
    if (parameters != nullptr) {
      g_variant_unref(g_variant_ref_sink(parameters));
    }
    return false;
  }

  g_autoptr(GError) error = nullptr;
  g_autoptr(GVariant) reply = g_dbus_connection_call_sync(
      connection_, active_bus_name_.c_str(), kMprisObjectPath,
      kMprisPlayerInterface, method_name, parameters, nullptr,
      G_DBUS_CALL_FLAGS_NONE, kDbusTimeoutMs, nullptr, &error);
  return reply != nullptr && error == nullptr;
}

void LinuxMprisBridge::RefreshAllPlayers() {
  players_.clear();
  if (connection_ == nullptr) {
    return;
  }

  g_autoptr(GError) error = nullptr;
  g_autoptr(GVariant) reply = g_dbus_connection_call_sync(
      connection_, "org.freedesktop.DBus", "/org/freedesktop/DBus",
      "org.freedesktop.DBus", "ListNames", nullptr, G_VARIANT_TYPE("(as)"),
      G_DBUS_CALL_FLAGS_NONE, kDbusTimeoutMs, nullptr, &error);
  if (reply == nullptr || error != nullptr) {
    return;
  }

  g_autoptr(GVariantIter) iter = nullptr;
  g_variant_get(reply, "(as)", &iter);
  const gchar* raw_name = nullptr;
  while (g_variant_iter_loop(iter, "&s", &raw_name)) {
    if (raw_name == nullptr) {
      continue;
    }
    std::string bus_name(raw_name);
    if (!IsMprisBusName(bus_name) || IsOwnSessionBusName(bus_name)) {
      continue;
    }
    PlayerInfo info;
    if (QueryPlayerInfo(bus_name, &info)) {
      players_.push_back(std::move(info));
    }
  }
}

bool LinuxMprisBridge::QueryPlayerInfo(const std::string& bus_name,
                                       PlayerInfo* out_info) {
  if (connection_ == nullptr || out_info == nullptr) {
    return false;
  }

  g_autoptr(GError) error = nullptr;
  g_autoptr(GVariant) reply = g_dbus_connection_call_sync(
      connection_, bus_name.c_str(), kMprisObjectPath, kDbusPropertiesInterface,
      "GetAll", g_variant_new("(s)", kMprisPlayerInterface),
      G_VARIANT_TYPE("(a{sv})"), G_DBUS_CALL_FLAGS_NONE, kDbusTimeoutMs,
      nullptr, &error);
  if (reply == nullptr || error != nullptr) {
    return false;
  }

  g_autoptr(GVariant) props = g_variant_get_child_value(reply, 0);
  if (props == nullptr) {
    return false;
  }

  PlayerInfo info;
  info.bus_name = bus_name;

  const gchar* playback_status = nullptr;
  if (g_variant_lookup(props, "PlaybackStatus", "&s", &playback_status) &&
      playback_status != nullptr) {
    const std::string lower = ToLowerAscii(playback_status);
    if (lower == "playing") {
      info.snapshot.status = "playing";
    } else if (lower == "paused") {
      info.snapshot.status = "paused";
    } else {
      info.snapshot.status = "stopped";
    }
  }

  info.snapshot.can_play = ReadBoolProperty(props, "CanPlay", false);
  info.snapshot.can_pause = ReadBoolProperty(props, "CanPause", false);
  info.snapshot.can_next = ReadBoolProperty(props, "CanGoNext", false);
  info.snapshot.can_previous = ReadBoolProperty(props, "CanGoPrevious", false);
  info.snapshot.can_seek = ReadBoolProperty(props, "CanSeek", false);

  g_autoptr(GVariant) vol_var =
      g_variant_lookup_value(props, "Volume", G_VARIANT_TYPE_DOUBLE);
  if (vol_var != nullptr) {
    const double raw_vol = g_variant_get_double(vol_var);
    info.snapshot.volume_percent =
        std::clamp(static_cast<int32_t>(std::lround(raw_vol * 100.0)), 0, 100);
  }

  g_autoptr(GVariant) pos_var =
      g_variant_lookup_value(props, "Position", nullptr);
  if (pos_var != nullptr) {
    const int64_t pos_us = ReadInt64Variant(pos_var);
    info.snapshot.position_ms = pos_us > 0 ? pos_us / 1000 : 0;
  }

  g_autoptr(GVariant) metadata =
      g_variant_lookup_value(props, "Metadata", G_VARIANT_TYPE("a{sv}"));
  if (metadata != nullptr) {
    info.snapshot.title = ReadMetadataString(metadata, "xesam:title");
    info.snapshot.artist = ReadMetadataString(metadata, "xesam:artist");
    if (info.snapshot.artist.empty()) {
      info.snapshot.artist = ReadMetadataString(metadata, "xesam:albumArtist");
    }
    info.track_id = ReadMetadataString(metadata, "mpris:trackid");
    info.art_url = ReadMetadataString(metadata, "mpris:artUrl");

    g_autoptr(GVariant) len_var =
        g_variant_lookup_value(metadata, "mpris:length", nullptr);
    if (len_var != nullptr) {
      const int64_t len_us = ReadInt64Variant(len_var);
      info.snapshot.duration_ms = len_us > 0 ? len_us / 1000 : 0;
    }
  }

  if (info.snapshot.duration_ms > 0 &&
      info.snapshot.position_ms > info.snapshot.duration_ms) {
    info.snapshot.position_ms = info.snapshot.duration_ms;
  }
  info.snapshot.has_updated_at = true;
  info.snapshot.updated_at_epoch_ms = CurrentEpochMs();

  *out_info = std::move(info);
  return true;
}

std::vector<uint8_t> LinuxMprisBridge::LoadArtworkForUrl(
    const std::string& art_url) {
  if (art_url.empty()) {
    cached_art_url_.clear();
    cached_art_bytes_.clear();
    return {};
  }
  if (art_url == cached_art_url_) {
    return cached_art_bytes_;
  }
  cached_art_url_ = art_url;
  cached_art_bytes_.clear();

  // Only read local file:// artwork to avoid external network fetches.
  if (art_url.rfind("file://", 0) != 0) {
    return {};
  }
  g_autoptr(GError) error = nullptr;
  g_autofree gchar* local_path =
      g_filename_from_uri(art_url.c_str(), nullptr, &error);
  if (local_path == nullptr || error != nullptr) {
    return {};
  }

  gchar* contents = nullptr;
  gsize length = 0;
  if (g_file_get_contents(local_path, &contents, &length, nullptr) &&
      contents != nullptr) {
    if (length > 0 && length <= kMaxArtworkBytes) {
      cached_art_bytes_.assign(
          reinterpret_cast<const uint8_t*>(contents),
          reinterpret_cast<const uint8_t*>(contents) + length);
    }
    g_free(contents);
  }
  return cached_art_bytes_;
}

void LinuxMprisBridge::SelectAndEmit(bool force_emit) {
  const PlayerInfo* selected = nullptr;

  // 1. Prefer an actively playing MPRIS player.
  for (const auto& player : players_) {
    if (player.snapshot.status == "playing") {
      selected = &player;
      break;
    }
  }
  // 2. Otherwise prefer a paused player or one with track metadata.
  if (selected == nullptr) {
    for (const auto& player : players_) {
      if (player.snapshot.status == "paused" ||
          !player.snapshot.title.empty()) {
        selected = &player;
        break;
      }
    }
  }
  // 3. Fallback to the first available player.
  if (selected == nullptr && !players_.empty()) {
    selected = &players_.front();
  }

  LinuxMediaSnapshot next;
  if (selected != nullptr) {
    active_bus_name_ = selected->bus_name;
    active_track_id_ = selected->track_id;
    next = selected->snapshot;
    next.artwork_bytes = LoadArtworkForUrl(selected->art_url);
  } else {
    active_bus_name_.clear();
    active_track_id_.clear();
    cached_art_url_.clear();
    cached_art_bytes_.clear();
  }

  const int32_t sys_vol = QuerySystemVolumePercent();
  if (sys_vol >= 0) {
    next.volume_percent = sys_vol;
  }

  if (force_emit || !has_emitted_ || next != last_snapshot_) {
    last_snapshot_ = std::move(next);
    has_emitted_ = true;
    if (callback_) {
      callback_(last_snapshot_);
    }
  }
}

void LinuxMprisBridge::OnNameOwnerChanged(GDBusConnection* connection,
                                          const gchar* sender_name,
                                          const gchar* object_path,
                                          const gchar* interface_name,
                                          const gchar* signal_name,
                                          GVariant* parameters,
                                          gpointer user_data) {
  (void)connection;
  (void)sender_name;
  (void)object_path;
  (void)interface_name;
  (void)signal_name;

  auto* self = static_cast<LinuxMprisBridge*>(user_data);
  if (self == nullptr || parameters == nullptr) {
    return;
  }
  const gchar* name = nullptr;
  const gchar* old_owner = nullptr;
  const gchar* new_owner = nullptr;
  g_variant_get(parameters, "(&s&s&s)", &name, &old_owner, &new_owner);
  if (name == nullptr) {
    return;
  }
  const std::string bus_name(name);
  if (!IsMprisBusName(bus_name) || IsOwnSessionBusName(bus_name)) {
    return;
  }
  self->RefreshAllPlayers();
  self->SelectAndEmit(false);
}

void LinuxMprisBridge::OnPropertiesChanged(GDBusConnection* connection,
                                           const gchar* sender_name,
                                           const gchar* object_path,
                                           const gchar* interface_name,
                                           const gchar* signal_name,
                                           GVariant* parameters,
                                           gpointer user_data) {
  (void)connection;
  (void)sender_name;
  (void)object_path;
  (void)interface_name;
  (void)signal_name;
  (void)parameters;

  auto* self = static_cast<LinuxMprisBridge*>(user_data);
  if (self == nullptr) {
    return;
  }
  self->RefreshAllPlayers();
  self->SelectAndEmit(false);
}

void LinuxMprisBridge::OnSeeked(GDBusConnection* connection,
                                const gchar* sender_name,
                                const gchar* object_path,
                                const gchar* interface_name,
                                const gchar* signal_name,
                                GVariant* parameters,
                                gpointer user_data) {
  (void)connection;
  (void)sender_name;
  (void)object_path;
  (void)interface_name;
  (void)signal_name;
  (void)parameters;

  auto* self = static_cast<LinuxMprisBridge*>(user_data);
  if (self == nullptr) {
    return;
  }
  self->RefreshAllPlayers();
  self->SelectAndEmit(false);
}

}  // namespace zync
