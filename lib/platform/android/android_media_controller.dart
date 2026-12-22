import 'dart:async';

import 'package:flutter/services.dart';

import '../../core/media/media_controller.dart';
import '../../core/media/media_models.dart';

/// [MediaController] backed by Android `NotificationListenerService` and
/// `MediaSessionManager` over Flutter platform channels.
class AndroidMediaController implements MediaController {
  /// Creates an Android media controller whose channels attach on first listen.
  AndroidMediaController({
    this._methodChannel = const MethodChannel('dev.zync.zync/android_media'),
    this._eventChannel = const EventChannel(
      'dev.zync.zync/android_media_events',
    ),
  }) {
    _stateController = StreamController<MediaState>.broadcast(
      onListen: _ensureAttached,
    );
  }

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  late final StreamController<MediaState> _stateController;

  StreamSubscription<dynamic>? _eventSubscription;
  MediaState _currentState = const MediaState.empty();
  bool _attached = false;
  bool _disposed = false;

  @override
  Stream<MediaState> get stateStream => _stateController.stream;

  @override
  MediaState get currentState => _currentState;

  void _ensureAttached() {
    if (_disposed || _attached) {
      return;
    }
    _attached = true;
    _eventSubscription = _eventChannel.receiveBroadcastStream().listen(
      _handleEvent,
      onError: (Object _) {},
    );
    unawaited(refreshState());
  }

  /// Queries the native Android bridge for the latest external media snapshot.
  Future<void> refreshState() async {
    if (_disposed) {
      return;
    }
    try {
      final result = await _methodChannel.invokeMethod<Object?>('getState');
      if (result != null) {
        _handleEvent(result);
      }
    } on MissingPluginException {
      // Ignored in non-Android test environments.
    } catch (_) {}
  }

  /// Returns `true` if Android Notification Access is enabled for Zync.
  Future<bool> isNotificationAccessGranted() async {
    if (_disposed) {
      return false;
    }
    try {
      final granted = await _methodChannel.invokeMethod<bool>(
        'isNotificationAccessGranted',
      );
      return granted ?? false;
    } on MissingPluginException {
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Opens Android's Notification Access settings screen.
  Future<void> openNotificationAccessSettings() async {
    if (_disposed) {
      return;
    }
    try {
      await _methodChannel.invokeMethod<bool>('openNotificationAccessSettings');
    } on MissingPluginException {
      // Ignored in non-Android test environments.
    } catch (_) {}
  }

  void _handleEvent(dynamic payload) {
    if (_disposed || payload is! Map<Object?, Object?>) {
      return;
    }
    final nextState = decodeSnapshot(payload);
    if (nextState == _currentState) {
      return;
    }
    _currentState = nextState;
    _stateController.add(nextState);
  }

  /// Decodes a native Android media map into a [MediaState].
  static MediaState decodeSnapshot(Map<Object?, Object?> map) {
    final statusName = map['status'] as String?;
    final status = switch (statusName) {
      'playing' => PlaybackStatus.playing,
      'paused' => PlaybackStatus.paused,
      'buffering' => PlaybackStatus.buffering,
      'stopped' => PlaybackStatus.stopped,
      _ => PlaybackStatus.unknown,
    };

    final positionMs = _readInt(map, 'positionMs');
    final durationMs = _readInt(map, 'durationMs');
    final updatedAtEpochMs = _readInt(map, 'updatedAtEpochMs');

    final rawArtwork = map['artworkBytes'];
    final Uint8List? artworkBytes =
        rawArtwork is Uint8List && rawArtwork.isNotEmpty ? rawArtwork : null;
    final rawVolume = map['volumePercent'];
    final int? volumePercent = rawVolume is int
        ? rawVolume.clamp(0, 100)
        : (rawVolume is num ? rawVolume.toInt().clamp(0, 100) : null);

    final rawCaps = map['capabilities'];
    final capsMap = rawCaps is Map<Object?, Object?>
        ? rawCaps
        : const <Object?, Object?>{};

    return MediaState(
      title: map['title'] as String?,
      artist: map['artist'] as String?,
      status: status,
      position: Duration(milliseconds: positionMs < 0 ? 0 : positionMs),
      duration: Duration(milliseconds: durationMs < 0 ? 0 : durationMs),
      updatedAtUtc: updatedAtEpochMs > 0
          ? DateTime.fromMillisecondsSinceEpoch(updatedAtEpochMs, isUtc: true)
          : null,
      artworkBytes: artworkBytes,
      volumePercent: volumePercent,
      capabilities: MediaCapabilities(
        canPlay: _readBool(capsMap, 'canPlay'),
        canPause: _readBool(capsMap, 'canPause'),
        canSkipNext: _readBool(capsMap, 'canSkipNext'),
        canSkipPrevious: _readBool(capsMap, 'canSkipPrevious'),
        canSeek: _readBool(capsMap, 'canSeek'),
      ),
    );
  }

  static int _readInt(Map<Object?, Object?> map, String key) {
    final raw = map[key];
    if (raw is int) {
      return raw;
    }
    if (raw is num) {
      return raw.toInt();
    }
    return 0;
  }

  static bool _readBool(Map<Object?, Object?> map, String key) {
    return map[key] == true;
  }

  Future<void> _invoke(String method, [Map<String, Object?>? args]) async {
    if (_disposed) {
      return;
    }
    try {
      await _methodChannel.invokeMethod<Object?>(method, args);
    } on MissingPluginException {
      // Ignored in non-Android test environments.
    } catch (_) {}
  }

  @override
  Future<void> play() => _invoke('play');

  @override
  Future<void> pause() => _invoke('pause');

  @override
  Future<void> next() => _invoke('next');

  @override
  Future<void> previous() => _invoke('previous');

  @override
  Future<void> seek(Duration position) {
    final ms = position.inMilliseconds < 0 ? 0 : position.inMilliseconds;
    return _invoke('seek', <String, Object?>{'positionMs': ms});
  }

  @override
  Future<void> volumeUp() => _invoke('volumeUp');

  @override
  Future<void> volumeDown() => _invoke('volumeDown');

  @override
  Future<void> dispose() async {
    if (_disposed) {
      return;
    }
    _disposed = true;
    await _eventSubscription?.cancel();
    _eventSubscription = null;
    await _stateController.close();
  }
}
