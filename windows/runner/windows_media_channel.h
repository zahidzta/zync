#ifndef RUNNER_WINDOWS_MEDIA_CHANNEL_H_
#define RUNNER_WINDOWS_MEDIA_CHANNEL_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/event_channel.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <mutex>
#include <vector>

#include "windows_gsmtc_bridge.h"

// Bridges native Windows GSMTC events and commands to Flutter platform channels.
class WindowsMediaChannel {
 public:
  static constexpr UINT kWmMediaUpdate = WM_APP + 101;

  WindowsMediaChannel(HWND hwnd, flutter::BinaryMessenger* messenger);
  ~WindowsMediaChannel();

  WindowsMediaChannel(const WindowsMediaChannel&) = delete;
  WindowsMediaChannel& operator=(const WindowsMediaChannel&) = delete;

  // Called on the Flutter UI thread when kWmMediaUpdate arrives.
  void DrainPendingUpdates();

 private:
  static void OnGsmtcStateChanged(const ZyncGsmtcSnapshot* snapshot,
                                  const uint8_t* artwork_data,
                                  uint32_t artwork_size,
                                  void* user_data);

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  flutter::EncodableMap SnapshotToMap(
      const ZyncGsmtcSnapshot& snapshot,
      const std::vector<uint8_t>& artwork) const;

  HWND hwnd_;
  void* gsmtc_handle_ = nullptr;

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      method_channel_;
  std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>>
      event_channel_;
  std::unique_ptr<flutter::EventSink<flutter::EncodableValue>> event_sink_;

  std::mutex pending_mutex_;
  ZyncGsmtcSnapshot pending_snapshot_{};
  std::vector<uint8_t> pending_artwork_;
  bool has_pending_update_ = false;
};

#endif  // RUNNER_WINDOWS_MEDIA_CHANNEL_H_
