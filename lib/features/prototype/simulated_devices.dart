import 'dart:async';

import '../../core/media/media_models.dart';
import '../../core/protocol/zync_protocol.dart';

class _MockTrack {
  const _MockTrack({
    required this.title,
    required this.artist,
    required this.duration,
  });

  final String title;
  final String artist;
  final Duration duration;
}

class _SimulatedSlot {
  _SimulatedSlot({
    required this.deviceId,
    required this.deviceName,
    required this.tracks,
    required this.trackIndex,
    required this.status,
    required this.position,
    required this.updatedAtUtc,
  });

  final String deviceId;
  final String deviceName;
  final List<_MockTrack> tracks;
  int trackIndex;
  PlaybackStatus status;
  Duration position;
  DateTime updatedAtUtc;

  static const MediaCapabilities _capabilities = MediaCapabilities(
    canPlay: true,
    canPause: true,
    canSkipNext: true,
    canSkipPrevious: true,
    canSeek: true,
  );

  RemoteDeviceMedia toDeviceMedia() {
    final track = tracks[trackIndex];
    return RemoteDeviceMedia(
      deviceId: deviceId,
      deviceName: deviceName,
      isSimulated: true,
      state: MediaState(
        title: track.title,
        artist: track.artist,
        status: status,
        position: position,
        duration: track.duration,
        updatedAtUtc: updatedAtUtc,
        capabilities: _capabilities,
      ),
    );
  }
}

/// Manages simulated remote devices for evaluating notification variants A, B, and C.
class SimulatedDevicePool {
  /// Creates two simulated remote devices with independent playlists.
  SimulatedDevicePool({DateTime Function()? clock})
    : _clock = clock ?? (() => DateTime.now().toUtc()) {
    final now = _clock();
    _slots = <_SimulatedSlot>[
      _SimulatedSlot(
        deviceId: 'sim-studio',
        deviceName: 'Studio Desktop (Sim)',
        tracks: const <_MockTrack>[
          _MockTrack(
            title: 'Midnight Signal',
            artist: 'Analog Drift',
            duration: Duration(minutes: 3, seconds: 42),
          ),
          _MockTrack(
            title: 'Local Loopback',
            artist: 'Packet Echo',
            duration: Duration(minutes: 4, seconds: 15),
          ),
          _MockTrack(
            title: 'Glass Horizon',
            artist: 'MPRIS Quartet',
            duration: Duration(minutes: 2, seconds: 58),
          ),
        ],
        trackIndex: 0,
        status: PlaybackStatus.playing,
        position: const Duration(seconds: 44),
        updatedAtUtc: now,
      ),
      _SimulatedSlot(
        deviceId: 'sim-living-room',
        deviceName: 'Living Room Linux (Sim)',
        tracks: const <_MockTrack>[
          _MockTrack(
            title: 'Rain on Copper',
            artist: 'Klara Lind',
            duration: Duration(minutes: 5, seconds: 10),
          ),
          _MockTrack(
            title: 'Low Latency Waltz',
            artist: 'Pulse Audio',
            duration: Duration(minutes: 3, seconds: 24),
          ),
          _MockTrack(
            title: 'Quiet Subframe',
            artist: 'Nordic Synth',
            duration: Duration(minutes: 4, seconds: 48),
          ),
        ],
        trackIndex: 0,
        status: PlaybackStatus.paused,
        position: const Duration(minutes: 1, seconds: 18),
        updatedAtUtc: now,
      ),
    ];
  }

  final DateTime Function() _clock;
  final StreamController<List<RemoteDeviceMedia>> _controller =
      StreamController<List<RemoteDeviceMedia>>.broadcast();
  late final List<_SimulatedSlot> _slots;
  bool _disposed = false;

  /// Broadcast stream emitting updated simulated device snapshots on change.
  Stream<List<RemoteDeviceMedia>> get stream => _controller.stream;

  /// Current list of simulated device snapshots.
  List<RemoteDeviceMedia> get devices => List<RemoteDeviceMedia>.unmodifiable(
    _slots.map((slot) => slot.toDeviceMedia()),
  );

  /// Returns `true` if [deviceId] belongs to this simulated pool.
  bool contains(String deviceId) {
    return _slots.any((slot) => slot.deviceId == deviceId);
  }

  /// Applies [action] to the simulated device matching [deviceId].
  void performAction(
    String deviceId,
    RemoteMediaAction action, {
    Duration? seekPosition,
  }) {
    final slot = _findSlot(deviceId);
    if (slot == null) {
      return;
    }
    final now = _clock();
    final estimated = slot.toDeviceMedia().state.estimatedPositionAt(now);

    switch (action) {
      case RemoteMediaAction.play:
        slot.position = estimated;
        slot.status = PlaybackStatus.playing;
        slot.updatedAtUtc = now;
      case RemoteMediaAction.pause:
        slot.position = estimated;
        slot.status = PlaybackStatus.paused;
        slot.updatedAtUtc = now;
      case RemoteMediaAction.togglePlayPause:
        slot.position = estimated;
        slot.status = slot.status == PlaybackStatus.playing
            ? PlaybackStatus.paused
            : PlaybackStatus.playing;
        slot.updatedAtUtc = now;
      case RemoteMediaAction.next:
        slot.trackIndex = (slot.trackIndex + 1) % slot.tracks.length;
        slot.position = Duration.zero;
        slot.updatedAtUtc = now;
      case RemoteMediaAction.previous:
        slot.trackIndex =
            (slot.trackIndex - 1 + slot.tracks.length) % slot.tracks.length;
        slot.position = Duration.zero;
        slot.updatedAtUtc = now;
      case RemoteMediaAction.seek:
        if (seekPosition != null) {
          final trackDuration = slot.tracks[slot.trackIndex].duration;
          if (seekPosition <= Duration.zero) {
            slot.position = Duration.zero;
          } else if (seekPosition > trackDuration) {
            slot.position = trackDuration;
          } else {
            slot.position = seekPosition;
          }
          slot.updatedAtUtc = now;
        }
    }

    if (!_disposed) {
      _controller.add(devices);
    }
  }

  _SimulatedSlot? _findSlot(String deviceId) {
    for (final slot in _slots) {
      if (slot.deviceId == deviceId) {
        return slot;
      }
    }
    return null;
  }

  /// Releases stream resources.
  Future<void> dispose() async {
    if (_disposed) {
      return;
    }
    _disposed = true;
    await _controller.close();
  }
}
