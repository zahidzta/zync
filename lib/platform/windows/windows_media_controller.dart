import 'dart:async';

import 'package:flutter/services.dart';

import '../../core/media/media_controller.dart';
import '../../core/media/media_models.dart';

/// [MediaController] backed by Windows GSMTC over Flutter platform channels.
class WindowsMediaController implements MediaController {
  /// Creates a Windows media controller whose channels attach on first listen.
  WindowsMediaController({
    this._methodChannel = const MethodChannel('dev.zync.zync/windows_media'),
    this._eventChannel = const EventChannel(
      'dev.zync.zync/windows_media_events',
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
    unawaited(_refreshInitialState());
  }

  Future<void> _refreshInitialState() async {
    try {
      final result = await _methodChannel.invokeMethod<Object?>('getState');
      if (result != null) {
        _handleEvent(result);
      }
    } catch (_) {}
  }

  void _handleEvent(dynamic payload) {
    if (_disposed || payload is! Map<Object?, Object?>) {
      return;
    }
    final nextState = _decodeSnapshot(payload);
    if (nextState == _currentState) {
      return;
    }
    _currentState = nextState;
    _stateController.add(nextState);
  }

  static MediaState _decodeSnapshot(Map<Object?, Object?> map) {
    final statusIndex = _readInt(map, 'status');
    final status =
        statusIndex >= 0 && statusIndex < PlaybackStatus.values.length
        ? PlaybackStatus.values[statusIndex]
        : PlaybackStatus.unknown;
    final positionMs = _readInt(map, 'positionMs');
    final durationMs = _readInt(map, 'durationMs');
    final updatedAtEpochMs = _readInt(map, 'updatedAtEpochMs');

    final rawArtwork = map['artworkBytes'];
    final Uint8List? artworkBytes =
        rawArtwork is Uint8List && rawArtwork.isNotEmpty ? rawArtwork : null;
    final rawVolume = map['volumePercent'];
    final int? volumePercent = rawVolume is int && rawVolume >= 0
        ? rawVolume.clamp(0, 100)
        : null;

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
        canPlay: _readBool(map, 'canPlay'),
        canPause: _readBool(map, 'canPause'),
        canSkipNext: _readBool(map, 'canNext'),
        canSkipPrevious: _readBool(map, 'canPrevious'),
        canSeek: _readBool(map, 'canSeek'),
      ),
    );
  }

  static int _readInt(Map<Object?, Object?> map, String key) {
    final value = map[key];
    return value is int ? value : 0;
  }

  static bool _readBool(Map<Object?, Object?> map, String key) {
    final value = map[key];
    return value is bool ? value : false;
  }

  @override
  Future<void> play() async {
    await _invokeTransport('play');
  }

  @override
  Future<void> pause() async {
    await _invokeTransport('pause');
  }

  @override
  Future<void> next() async {
    await _invokeTransport('next');
  }

  @override
  Future<void> previous() async {
    await _invokeTransport('previous');
  }

  @override
  Future<void> seek(Duration position) async {
    if (_disposed) {
      return;
    }
    try {
      await _methodChannel.invokeMethod<bool>('seek', <String, Object?>{
        'positionMs': position.inMilliseconds < 0 ? 0 : position.inMilliseconds,
      });
    } catch (_) {}
  }

  @override
  Future<void> volumeUp() async {
    await _invokeTransport('volumeUp');
  }

  @override
  Future<void> volumeDown() async {
    await _invokeTransport('volumeDown');
  }

  Future<void> _invokeTransport(String method) async {
    if (_disposed) {
      return;
    }
    try {
      await _methodChannel.invokeMethod<bool>(method);
    } catch (_) {}
  }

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
