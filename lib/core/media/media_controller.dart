import 'dart:async';

import 'media_models.dart';

/// Platform-agnostic interface for observing and controlling system media.
abstract interface class MediaController {
  /// Broadcast stream emitting snapshots whenever media state changes.
  Stream<MediaState> get stateStream;

  /// Latest known media state snapshot.
  MediaState get currentState;

  /// Starts or resumes playback.
  Future<void> play();

  /// Pauses playback.
  Future<void> pause();

  /// Skips to the next media item.
  Future<void> next();

  /// Returns to the previous media item.
  Future<void> previous();

  /// Seeks playback to [position].
  Future<void> seek(Duration position);

  /// Raises system/media volume by one step.
  Future<void> volumeUp();

  /// Lowers system/media volume by one step.
  Future<void> volumeDown();

  /// Releases underlying OS listeners and closes [stateStream].
  Future<void> dispose();
}

/// Placeholder [MediaController] used until platform adapters are wired.
class NoOpMediaController implements MediaController {
  final StreamController<MediaState> _stateController =
      StreamController<MediaState>.broadcast();
  bool _disposed = false;

  @override
  Stream<MediaState> get stateStream => _stateController.stream;

  @override
  MediaState get currentState => const MediaState.empty();

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> next() async {}

  @override
  Future<void> previous() async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> volumeUp() async {}

  @override
  Future<void> volumeDown() async {}

  @override
  Future<void> dispose() async {
    if (_disposed) {
      return;
    }
    _disposed = true;
    await _stateController.close();
  }
}
