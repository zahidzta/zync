import 'dart:typed_data';

/// Normalized playback status reported by a local or remote media session.
enum PlaybackStatus { stopped, playing, paused, buffering, unknown }

/// Supported transport actions for a media session.
class MediaCapabilities {
  /// Creates an immutable set of transport capabilities.
  const MediaCapabilities({
    required this.canPlay,
    required this.canPause,
    required this.canSkipNext,
    required this.canSkipPrevious,
    required this.canSeek,
  });

  /// Capability set with all transport actions disabled.
  const MediaCapabilities.none()
    : canPlay = false,
      canPause = false,
      canSkipNext = false,
      canSkipPrevious = false,
      canSeek = false;

  /// Whether playback can be started or resumed.
  final bool canPlay;

  /// Whether active playback can be paused.
  final bool canPause;

  /// Whether skipping to the next track is supported.
  final bool canSkipNext;

  /// Whether skipping to the previous track is supported.
  final bool canSkipPrevious;

  /// Whether seeking to an arbitrary position is supported.
  final bool canSeek;

  /// Returns a copy of this object with the given fields replaced.
  MediaCapabilities copyWith({
    bool? canPlay,
    bool? canPause,
    bool? canSkipNext,
    bool? canSkipPrevious,
    bool? canSeek,
  }) {
    return MediaCapabilities(
      canPlay: canPlay ?? this.canPlay,
      canPause: canPause ?? this.canPause,
      canSkipNext: canSkipNext ?? this.canSkipNext,
      canSkipPrevious: canSkipPrevious ?? this.canSkipPrevious,
      canSeek: canSeek ?? this.canSeek,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is MediaCapabilities &&
        other.canPlay == canPlay &&
        other.canPause == canPause &&
        other.canSkipNext == canSkipNext &&
        other.canSkipPrevious == canSkipPrevious &&
        other.canSeek == canSeek;
  }

  @override
  int get hashCode =>
      Object.hash(canPlay, canPause, canSkipNext, canSkipPrevious, canSeek);

  @override
  String toString() {
    return 'MediaCapabilities(canPlay: $canPlay, canPause: $canPause, '
        'canSkipNext: $canSkipNext, canSkipPrevious: $canSkipPrevious, '
        'canSeek: $canSeek)';
  }
}

/// Snapshot of a media session's metadata, progress, artwork, and capabilities.
class MediaState {
  /// Creates an immutable media state snapshot.
  const MediaState({
    required this.title,
    required this.artist,
    required this.status,
    required this.position,
    required this.duration,
    required this.updatedAtUtc,
    required this.capabilities,
    this.artworkBytes,
    this.volumePercent,
  });

  /// Empty state used when no active media session exists.
  const MediaState.empty()
    : title = null,
      artist = null,
      status = PlaybackStatus.stopped,
      position = Duration.zero,
      duration = Duration.zero,
      updatedAtUtc = null,
      capabilities = const MediaCapabilities.none(),
      artworkBytes = null,
      volumePercent = null;

  /// Current track or video title, if available.
  final String? title;

  /// Current artist or channel name, if available.
  final String? artist;

  /// Current playback state.
  final PlaybackStatus status;

  /// Reported playback position at [updatedAtUtc].
  final Duration position;

  /// Total media duration, or [Duration.zero] when unknown.
  final Duration duration;

  /// UTC timestamp when [position] was recorded.
  final DateTime? updatedAtUtc;

  /// Transport actions supported by the underlying player.
  final MediaCapabilities capabilities;

  /// Encoded album/video cover artwork bytes (PNG/JPEG), if provided by OS.
  final Uint8List? artworkBytes;

  /// Current system/media volume percentage (`0..100`), if available.
  final int? volumePercent;

  /// Estimates current playback position at [nowUtc] without polling.
  ///
  /// When [status] is [PlaybackStatus.playing] and [updatedAtUtc] is known,
  /// elapsed wall time is added and clamped to `[Duration.zero, duration]`
  /// when [duration] is positive.
  Duration estimatedPositionAt(DateTime nowUtc) {
    if (status != PlaybackStatus.playing || updatedAtUtc == null) {
      return position;
    }
    final elapsed = nowUtc.difference(updatedAtUtc!);
    final raw = elapsed > Duration.zero ? position + elapsed : position;
    if (raw <= Duration.zero) {
      return Duration.zero;
    }
    if (duration > Duration.zero && raw > duration) {
      return duration;
    }
    return raw;
  }

  /// Returns a copy of this object with the given fields replaced.
  MediaState copyWith({
    String? title,
    String? artist,
    PlaybackStatus? status,
    Duration? position,
    Duration? duration,
    DateTime? updatedAtUtc,
    MediaCapabilities? capabilities,
    Uint8List? artworkBytes,
    bool clearArtwork = false,
    int? volumePercent,
    bool clearVolume = false,
  }) {
    return MediaState(
      title: title ?? this.title,
      artist: artist ?? this.artist,
      status: status ?? this.status,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      updatedAtUtc: updatedAtUtc ?? this.updatedAtUtc,
      capabilities: capabilities ?? this.capabilities,
      artworkBytes: clearArtwork ? null : (artworkBytes ?? this.artworkBytes),
      volumePercent: clearVolume ? null : (volumePercent ?? this.volumePercent),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is MediaState &&
        other.title == title &&
        other.artist == artist &&
        other.status == status &&
        other.position == position &&
        other.duration == duration &&
        other.updatedAtUtc == updatedAtUtc &&
        other.capabilities == capabilities &&
        other.volumePercent == volumePercent &&
        _bytesEqual(other.artworkBytes, artworkBytes);
  }

  @override
  int get hashCode => Object.hash(
    title,
    artist,
    status,
    position,
    duration,
    updatedAtUtc,
    capabilities,
    volumePercent,
    artworkBytes == null ? null : Object.hashAll(artworkBytes!),
  );

  static bool _bytesEqual(Uint8List? a, Uint8List? b) {
    if (identical(a, b)) {
      return true;
    }
    if (a == null || b == null || a.length != b.length) {
      return false;
    }
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) {
        return false;
      }
    }
    return true;
  }

  @override
  String toString() {
    return 'MediaState(title: $title, artist: $artist, status: $status, '
        'position: $position, duration: $duration, '
        'updatedAtUtc: $updatedAtUtc, capabilities: $capabilities, '
        'volumePercent: $volumePercent, '
        'artworkBytes: ${artworkBytes?.length ?? 0}B)';
  }
}
