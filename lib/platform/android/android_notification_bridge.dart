import 'dart:async';

import 'package:flutter/services.dart';

import '../../core/protocol/zync_protocol.dart';
import '../../features/prototype/carousel_state.dart';

/// Action kinds emitted back to Dart from Android notification controls.
enum AndroidNotificationActionKind {
  play('play'),
  pause('pause'),
  togglePlayPause('togglePlayPause'),
  next('next'),
  previous('previous'),
  seek('seek'),
  volumeUp('volumeUp'),
  volumeDown('volumeDown'),
  deviceNext('deviceNext'),
  devicePrev('devicePrev'),
  dismissAndRevoke('dismissAndRevoke');

  const AndroidNotificationActionKind(this.wireValue);

  /// Wire string sent from Kotlin.
  final String wireValue;

  /// Resolves an [AndroidNotificationActionKind] from [wireValue], or `null`.
  static AndroidNotificationActionKind? tryParse(String? wireValue) {
    for (final kind in AndroidNotificationActionKind.values) {
      if (kind.wireValue == wireValue) {
        return kind;
      }
    }
    return null;
  }
}

/// Event sent from the Android notification service when the user taps a control.
class AndroidNotificationAction {
  /// Creates a notification action event.
  const AndroidNotificationAction({
    required this.kind,
    this.deviceId,
    this.positionMs,
  });

  /// Action triggered by the user.
  final AndroidNotificationActionKind kind;

  /// Target device ID when the action applies to a specific device.
  final String? deviceId;

  /// Target seek position in milliseconds when [kind] is `seek`.
  final int? positionMs;
}

/// Permission and battery optimization diagnostics reported by Android.
class AndroidNotificationStatus {
  /// Creates a status snapshot.
  const AndroidNotificationStatus({
    required this.notificationsEnabled,
    required this.postNotificationsGranted,
    required this.ignoringBatteryOptimizations,
    required this.sdkInt,
  });

  /// Default fallback status when running outside Android or in widget tests.
  const AndroidNotificationStatus.unknown()
    : notificationsEnabled = true,
      postNotificationsGranted = true,
      ignoringBatteryOptimizations = true,
      sdkInt = 0;

  /// Whether notifications are enabled at the OS channel/app level.
  final bool notificationsEnabled;

  /// Whether `POST_NOTIFICATIONS` is granted (always `true` below API 33).
  final bool postNotificationsGranted;

  /// Whether the app is exempted from Doze battery optimizations.
  final bool ignoringBatteryOptimizations;

  /// Android `Build.VERSION.SDK_INT`.
  final int sdkInt;
}

/// Dart wrapper over the `dev.zync.zync/android_notification` MethodChannel.
class AndroidNotificationBridge {
  /// Creates a bridge bound to [channel].
  AndroidNotificationBridge({
    this._channel = const MethodChannel('dev.zync.zync/android_notification'),
  }) {
    _channel.setMethodCallHandler(_handleMethodCall);
  }

  final MethodChannel _channel;
  final StreamController<AndroidNotificationAction> _actionsController =
      StreamController<AndroidNotificationAction>.broadcast();
  bool _disposed = false;

  /// Stream of user interactions from the Android notification controls.
  Stream<AndroidNotificationAction> get actions => _actionsController.stream;

  Future<void> _handleMethodCall(MethodCall call) async {
    if (_disposed || call.method != 'onNotificationAction') {
      return;
    }
    final args = call.arguments;
    if (args is! Map<Object?, Object?>) {
      return;
    }
    final kind = AndroidNotificationActionKind.tryParse(
      args['action'] as String?,
    );
    if (kind == null) {
      return;
    }
    final rawPos = args['positionMs'];
    final int? positionMs = rawPos is int
        ? rawPos
        : (rawPos is num ? rawPos.toInt() : null);

    _actionsController.add(
      AndroidNotificationAction(
        kind: kind,
        deviceId: args['deviceId'] as String?,
        positionMs: positionMs,
      ),
    );
  }

  /// Starts or updates the foreground notification with [variant] and [devices].
  Future<void> startOrUpdate({
    required NotificationVariant variant,
    required int activeIndex,
    required List<RemoteDeviceMedia> devices,
  }) async {
    if (_disposed) {
      return;
    }
    final encodedDevices = devices
        .map(
          (device) => <String, Object?>{
            'deviceId': device.deviceId,
            'deviceName': device.deviceName,
            'title': device.state.title,
            'artist': device.state.artist,
            'status': device.state.status.name,
            'positionMs': device.state.position.inMilliseconds,
            'durationMs': device.state.duration.inMilliseconds,
            'updatedAtEpochMs':
                device.state.updatedAtUtc?.millisecondsSinceEpoch,
            'canPlay': device.state.capabilities.canPlay,
            'canPause': device.state.capabilities.canPause,
            'canSkipNext': device.state.capabilities.canSkipNext,
            'canSkipPrevious': device.state.capabilities.canSkipPrevious,
            'canSeek': device.state.capabilities.canSeek,
            'isSimulated': device.isSimulated,
            if (device.state.volumePercent != null)
              'volumePercent': device.state.volumePercent,
            if (device.state.artworkBytes != null &&
                device.state.artworkBytes!.isNotEmpty)
              'artworkBytes': device.state.artworkBytes,
          },
        )
        .toList(growable: false);

    try {
      await _channel.invokeMethod<bool>(
        'startOrUpdateNotification',
        <String, Object?>{
          'variant': variant.code,
          'activeIndex': activeIndex,
          'devices': encodedDevices,
        },
      );
    } on MissingPluginException {
      // Ignored in non-Android test environments.
    }
  }

  /// Stops the foreground notification service.
  Future<void> stop() async {
    if (_disposed) {
      return;
    }
    try {
      await _channel.invokeMethod<bool>('stopNotification');
    } on MissingPluginException {
      // Ignored in non-Android test environments.
    }
  }

  /// Queries notification permission and battery optimization status.
  Future<AndroidNotificationStatus> getStatus() async {
    if (_disposed) {
      return const AndroidNotificationStatus.unknown();
    }
    try {
      final result = await _channel.invokeMapMethod<String, Object?>(
        'getNotificationStatus',
      );
      if (result == null) {
        return const AndroidNotificationStatus.unknown();
      }
      return AndroidNotificationStatus(
        notificationsEnabled: result['notificationsEnabled'] as bool? ?? true,
        postNotificationsGranted:
            result['postNotificationsGranted'] as bool? ?? true,
        ignoringBatteryOptimizations:
            result['ignoringBatteryOptimizations'] as bool? ?? true,
        sdkInt: result['sdkInt'] as int? ?? 0,
      );
    } on MissingPluginException {
      return const AndroidNotificationStatus.unknown();
    }
  }

  /// Requests `POST_NOTIFICATIONS` permission on Android 13+.
  Future<bool> requestPermission() async {
    if (_disposed) {
      return false;
    }
    try {
      final granted = await _channel.invokeMethod<bool>(
        'requestNotificationPermission',
      );
      return granted ?? false;
    } on MissingPluginException {
      return true;
    }
  }

  /// Opens the Android battery optimization settings screen.
  Future<void> openBatterySettings() async {
    if (_disposed) {
      return;
    }
    try {
      await _channel.invokeMethod<bool>('openBatteryOptimizationSettings');
    } on MissingPluginException {
      // Ignored in non-Android test environments.
    }
  }

  /// Clears the MethodCallHandler and closes [actions].
  Future<void> dispose() async {
    if (_disposed) {
      return;
    }
    _disposed = true;
    _channel.setMethodCallHandler(null);
    await _actionsController.close();
  }
}
