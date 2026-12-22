#include "linux_media_channel.h"

#include <cstring>

namespace zync {

namespace {

constexpr const char* kMethodChannelName = "dev.zync.zync/linux_media";
constexpr const char* kEventChannelName = "dev.zync.zync/linux_media_events";

struct SnapshotIdleContext {
  std::shared_ptr<std::atomic<bool>> alive;
  LinuxMediaChannel* channel;
  LinuxMediaSnapshot snapshot;
  void (*emit)(LinuxMediaChannel*, const LinuxMediaSnapshot&);
};

struct MethodReplyContext {
  std::shared_ptr<std::atomic<bool>> alive;
  std::shared_ptr<FlMethodCall> method_call;
  bool ok;
};

gboolean OnSnapshotIdle(gpointer user_data) {
  auto* ctx = static_cast<SnapshotIdleContext*>(user_data);
  if (ctx->alive->load()) {
    ctx->emit(ctx->channel, ctx->snapshot);
  }
  delete ctx;
  return G_SOURCE_REMOVE;
}

gboolean OnMethodReplyIdle(gpointer user_data) {
  auto* ctx = static_cast<MethodReplyContext*>(user_data);
  if (ctx->alive->load()) {
    g_autoptr(FlValue) ok_value = fl_value_new_bool(ctx->ok);
    g_autoptr(FlMethodResponse) response =
        FL_METHOD_RESPONSE(fl_method_success_response_new(ok_value));
    fl_method_call_respond(ctx->method_call.get(), response, nullptr);
  }
  delete ctx;
  return G_SOURCE_REMOVE;
}

}  // namespace

LinuxMediaChannel::LinuxMediaChannel(FlBinaryMessenger* messenger)
    : bridge_(std::make_unique<LinuxMprisBridge>()) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();

  method_channel_ = fl_method_channel_new(messenger, kMethodChannelName,
                                          FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      method_channel_, &LinuxMediaChannel::OnMethodCall, this, nullptr);

  event_channel_ = fl_event_channel_new(messenger, kEventChannelName,
                                        FL_METHOD_CODEC(codec));
  fl_event_channel_set_stream_handlers(
      event_channel_, &LinuxMediaChannel::OnEventListen,
      &LinuxMediaChannel::OnEventCancel, this, nullptr);

  auto alive = alive_;
  bridge_->Start([this, alive](const LinuxMediaSnapshot& snapshot) {
    auto* ctx = new SnapshotIdleContext{
        alive, this, snapshot,
        [](LinuxMediaChannel* channel, const LinuxMediaSnapshot& snap) {
          channel->EmitSnapshot(snap);
        }};
    g_idle_add(&OnSnapshotIdle, ctx);
  });
}

LinuxMediaChannel::~LinuxMediaChannel() {
  alive_->store(false);
  event_listening_ = false;
  if (bridge_) {
    bridge_->Stop();
  }
  if (method_channel_ != nullptr) {
    fl_method_channel_set_method_call_handler(method_channel_, nullptr, nullptr,
                                              nullptr);
    g_object_unref(method_channel_);
    method_channel_ = nullptr;
  }
  if (event_channel_ != nullptr) {
    fl_event_channel_set_stream_handlers(event_channel_, nullptr, nullptr,
                                         nullptr, nullptr);
    g_object_unref(event_channel_);
    event_channel_ = nullptr;
  }
}

FlValue* LinuxMediaChannel::SnapshotToFlValue(
    const LinuxMediaSnapshot& snapshot) {
  FlValue* map = fl_value_new_map();
  fl_value_set_string_take(
      map, "title",
      snapshot.title.empty() ? fl_value_new_null()
                             : fl_value_new_string(snapshot.title.c_str()));
  fl_value_set_string_take(
      map, "artist",
      snapshot.artist.empty() ? fl_value_new_null()
                              : fl_value_new_string(snapshot.artist.c_str()));
  fl_value_set_string_take(map, "status",
                           fl_value_new_string(snapshot.status.c_str()));
  fl_value_set_string_take(map, "positionMs",
                           fl_value_new_int(snapshot.position_ms));
  fl_value_set_string_take(map, "durationMs",
                           fl_value_new_int(snapshot.duration_ms));
  fl_value_set_string_take(
      map, "volumePercent",
      snapshot.volume_percent >= 0 ? fl_value_new_int(snapshot.volume_percent)
                                   : fl_value_new_null());
  fl_value_set_string_take(
      map, "updatedAtEpochMs",
      snapshot.has_updated_at ? fl_value_new_int(snapshot.updated_at_epoch_ms)
                              : fl_value_new_null());

  if (snapshot.artwork_bytes.empty()) {
    fl_value_set_string_take(map, "artworkBytes", fl_value_new_null());
  } else {
    fl_value_set_string_take(
        map, "artworkBytes",
        fl_value_new_uint8_list(snapshot.artwork_bytes.data(),
                                snapshot.artwork_bytes.size()));
  }

  FlValue* caps = fl_value_new_map();
  fl_value_set_string_take(caps, "canPlay", fl_value_new_bool(snapshot.can_play));
  fl_value_set_string_take(caps, "canPause",
                           fl_value_new_bool(snapshot.can_pause));
  fl_value_set_string_take(caps, "canSkipNext",
                           fl_value_new_bool(snapshot.can_next));
  fl_value_set_string_take(caps, "canSkipPrevious",
                           fl_value_new_bool(snapshot.can_previous));
  fl_value_set_string_take(caps, "canSeek", fl_value_new_bool(snapshot.can_seek));
  fl_value_set_string_take(map, "capabilities", caps);

  return map;
}

LinuxMprisBridge::CommandCallback LinuxMediaChannel::MakeAsyncResponder(
    FlMethodCall* method_call) {
  auto alive = alive_;
  auto call_ref = std::shared_ptr<FlMethodCall>(
      FL_METHOD_CALL(g_object_ref(method_call)), g_object_unref);
  return [alive, call_ref](bool ok) {
    auto* ctx = new MethodReplyContext{alive, call_ref, ok};
    g_idle_add(&OnMethodReplyIdle, ctx);
  };
}

void LinuxMediaChannel::EmitSnapshot(const LinuxMediaSnapshot& snapshot) {
  if (!event_listening_ || event_channel_ == nullptr) {
    return;
  }
  g_autoptr(FlValue) payload = SnapshotToFlValue(snapshot);
  fl_event_channel_send(event_channel_, payload, nullptr, nullptr);
}

void LinuxMediaChannel::OnMethodCall(FlMethodChannel* channel,
                                     FlMethodCall* method_call,
                                     gpointer user_data) {
  (void)channel;
  auto* self = static_cast<LinuxMediaChannel*>(user_data);
  if (self == nullptr || !self->bridge_) {
    fl_method_call_respond_not_implemented(method_call, nullptr);
    return;
  }

  const gchar* method = fl_method_call_get_name(method_call);

  if (std::strcmp(method, "getState") == 0) {
    g_autoptr(FlValue) value =
        SnapshotToFlValue(self->bridge_->GetCurrentSnapshot());
    g_autoptr(FlMethodResponse) response =
        FL_METHOD_RESPONSE(fl_method_success_response_new(value));
    fl_method_call_respond(method_call, response, nullptr);
    self->bridge_->RequestRefresh();
  } else if (std::strcmp(method, "play") == 0) {
    self->bridge_->PlayAsync(self->MakeAsyncResponder(method_call));
  } else if (std::strcmp(method, "pause") == 0) {
    self->bridge_->PauseAsync(self->MakeAsyncResponder(method_call));
  } else if (std::strcmp(method, "next") == 0) {
    self->bridge_->NextAsync(self->MakeAsyncResponder(method_call));
  } else if (std::strcmp(method, "previous") == 0) {
    self->bridge_->PreviousAsync(self->MakeAsyncResponder(method_call));
  } else if (std::strcmp(method, "seek") == 0) {
    int64_t position_ms = 0;
    FlValue* args = fl_method_call_get_args(method_call);
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue* raw_pos = fl_value_lookup_string(args, "positionMs");
      if (raw_pos != nullptr &&
          fl_value_get_type(raw_pos) == FL_VALUE_TYPE_INT) {
        position_ms = fl_value_get_int(raw_pos);
      }
    }
    self->bridge_->SeekAsync(position_ms,
                             self->MakeAsyncResponder(method_call));
  } else if (std::strcmp(method, "volumeUp") == 0) {
    self->bridge_->VolumeUpAsync(self->MakeAsyncResponder(method_call));
  } else if (std::strcmp(method, "volumeDown") == 0) {
    self->bridge_->VolumeDownAsync(self->MakeAsyncResponder(method_call));
  } else {
    g_autoptr(FlMethodResponse) response =
        FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
    fl_method_call_respond(method_call, response, nullptr);
  }
}

FlMethodErrorResponse* LinuxMediaChannel::OnEventListen(FlEventChannel* channel,
                                                        FlValue* args,
                                                        gpointer user_data) {
  (void)channel;
  (void)args;
  auto* self = static_cast<LinuxMediaChannel*>(user_data);
  if (self != nullptr && self->bridge_) {
    self->event_listening_ = true;
    self->EmitSnapshot(self->bridge_->GetCurrentSnapshot());
    self->bridge_->RequestRefresh();
  }
  return nullptr;
}

FlMethodErrorResponse* LinuxMediaChannel::OnEventCancel(FlEventChannel* channel,
                                                        FlValue* args,
                                                        gpointer user_data) {
  (void)channel;
  (void)args;
  auto* self = static_cast<LinuxMediaChannel*>(user_data);
  if (self != nullptr) {
    self->event_listening_ = false;
  }
  return nullptr;
}

}  // namespace zync
