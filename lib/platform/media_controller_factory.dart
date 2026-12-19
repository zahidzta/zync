import 'dart:io';

import '../core/media/media_controller.dart';
import 'android/android_media_controller.dart';
import 'linux/linux_media_controller.dart';
import 'windows/windows_media_controller.dart';

/// Creates the platform-specific [MediaController] for the current OS.
MediaController createPlatformMediaController() {
  if (Platform.isWindows) {
    return WindowsMediaController();
  }
  if (Platform.isLinux) {
    return LinuxMediaController();
  }
  if (Platform.isAndroid) {
    return AndroidMediaController();
  }
  return NoOpMediaController();
}
