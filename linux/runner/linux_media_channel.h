#ifndef RUNNER_LINUX_MEDIA_CHANNEL_H_
#define RUNNER_LINUX_MEDIA_CHANNEL_H_

#include <flutter_linux/flutter_linux.h>

#include <atomic>
#include <memory>

#include "linux_mpris_bridge.h"

namespace zync {

// Registers Flutter method and event channels for Linux MPRIS media control.
class LinuxMediaChannel {
 public:
  explicit LinuxMediaChannel(FlBinaryMessenger* messenger);
  ~LinuxMediaChannel();

  LinuxMediaChannel(const LinuxMediaChannel&) = delete;
  LinuxMediaChannel& operator=(const LinuxMediaChannel&) = delete;

 private:
  static FlValue* SnapshotToFlValue(const LinuxMediaSnapshot& snapshot);

  static void OnMethodCall(FlMethodChannel* channel,
                           FlMethodCall* method_call,
                           gpointer user_data);

  static FlMethodErrorResponse* OnEventListen(FlEventChannel* channel,
                                              FlValue* args,
                                              gpointer user_data);

  static FlMethodErrorResponse* OnEventCancel(FlEventChannel* channel,
                                              FlValue* args,
                                              gpointer user_data);

  LinuxMprisBridge::CommandCallback MakeAsyncResponder(
      FlMethodCall* method_call);
  void EmitSnapshot(const LinuxMediaSnapshot& snapshot);

  std::shared_ptr<std::atomic<bool>> alive_ =
      std::make_shared<std::atomic<bool>>(true);
  FlMethodChannel* method_channel_ = nullptr;
  FlEventChannel* event_channel_ = nullptr;
  bool event_listening_ = false;
  std::unique_ptr<LinuxMprisBridge> bridge_;
};

}  // namespace zync

#endif  // RUNNER_LINUX_MEDIA_CHANNEL_H_
