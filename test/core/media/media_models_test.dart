import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zync/core/media/media_models.dart';

void main() {
  group('MediaCapabilities', () {
    test('none() disables all transport actions', () {
      const caps = MediaCapabilities.none();

      expect(caps.canPlay, isFalse);
      expect(caps.canPause, isFalse);
      expect(caps.canSkipNext, isFalse);
      expect(caps.canSkipPrevious, isFalse);
      expect(caps.canSeek, isFalse);
    });

    test('copyWith updates selected fields and preserves equality', () {
      const initial = MediaCapabilities.none();
      final updated = initial.copyWith(canPlay: true, canPause: true);

      expect(updated.canPlay, isTrue);
      expect(updated.canPause, isTrue);
      expect(updated.canSkipNext, isFalse);
      expect(
        updated,
        const MediaCapabilities(
          canPlay: true,
          canPause: true,
          canSkipNext: false,
          canSkipPrevious: false,
          canSeek: false,
        ),
      );
      expect(updated == initial, isFalse);
    });
  });

  group('MediaState', () {
    test('empty() initializes stopped state with zero durations', () {
      const state = MediaState.empty();

      expect(state.title, isNull);
      expect(state.artist, isNull);
      expect(state.status, PlaybackStatus.stopped);
      expect(state.position, Duration.zero);
      expect(state.duration, Duration.zero);
      expect(state.updatedAtUtc, isNull);
      expect(state.capabilities, const MediaCapabilities.none());
    });

    test('copyWith updates fields and supports value equality', () {
      final timestamp = DateTime.utc(2026, 1, 1, 12, 0, 0);
      final state = const MediaState.empty().copyWith(
        title: 'Track One',
        artist: 'Artist A',
        status: PlaybackStatus.playing,
        position: const Duration(seconds: 10),
        duration: const Duration(minutes: 3),
        updatedAtUtc: timestamp,
        capabilities: const MediaCapabilities.none().copyWith(canPause: true),
      );

      expect(
        state,
        MediaState(
          title: 'Track One',
          artist: 'Artist A',
          status: PlaybackStatus.playing,
          position: const Duration(seconds: 10),
          duration: const Duration(minutes: 3),
          updatedAtUtc: timestamp,
          capabilities: const MediaCapabilities(
            canPlay: false,
            canPause: true,
            canSkipNext: false,
            canSkipPrevious: false,
            canSeek: false,
          ),
        ),
      );
    });

    test('compares artworkBytes by content and supports clearArtwork', () {
      final a = const MediaState.empty().copyWith(
        artworkBytes: Uint8List.fromList(<int>[10, 20, 30]),
      );
      final b = const MediaState.empty().copyWith(
        artworkBytes: Uint8List.fromList(<int>[10, 20, 30]),
      );
      final c = const MediaState.empty().copyWith(
        artworkBytes: Uint8List.fromList(<int>[10, 20, 99]),
      );

      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a == c, isFalse);

      final cleared = a.copyWith(clearArtwork: true);
      expect(cleared.artworkBytes, isNull);
    });

    group('estimatedPositionAt', () {
      final anchor = DateTime.utc(2026, 1, 1, 12, 0, 0);

      test('returns position unchanged when paused or stopped', () {
        final paused = MediaState(
          title: 'Track',
          artist: 'Artist',
          status: PlaybackStatus.paused,
          position: const Duration(seconds: 45),
          duration: const Duration(minutes: 3),
          updatedAtUtc: anchor,
          capabilities: const MediaCapabilities.none(),
        );
        final stopped = paused.copyWith(status: PlaybackStatus.stopped);

        final later = anchor.add(const Duration(seconds: 30));
        expect(paused.estimatedPositionAt(later), const Duration(seconds: 45));
        expect(stopped.estimatedPositionAt(later), const Duration(seconds: 45));
      });

      test('advances by elapsed time when playing', () {
        final playing = MediaState(
          title: 'Track',
          artist: 'Artist',
          status: PlaybackStatus.playing,
          position: const Duration(seconds: 20),
          duration: const Duration(minutes: 2),
          updatedAtUtc: anchor,
          capabilities: const MediaCapabilities.none(),
        );

        final later = anchor.add(const Duration(seconds: 15));
        expect(playing.estimatedPositionAt(later), const Duration(seconds: 35));
      });

      test('clamps to duration when elapsed exceeds duration', () {
        final playing = MediaState(
          title: 'Track',
          artist: 'Artist',
          status: PlaybackStatus.playing,
          position: const Duration(seconds: 50),
          duration: const Duration(minutes: 1),
          updatedAtUtc: anchor,
          capabilities: const MediaCapabilities.none(),
        );

        final later = anchor.add(const Duration(minutes: 5));
        expect(playing.estimatedPositionAt(later), const Duration(minutes: 1));
      });

      test('does not go negative if nowUtc is before updatedAtUtc', () {
        final playing = MediaState(
          title: 'Track',
          artist: 'Artist',
          status: PlaybackStatus.playing,
          position: const Duration(seconds: 10),
          duration: const Duration(minutes: 2),
          updatedAtUtc: anchor,
          capabilities: const MediaCapabilities.none(),
        );

        final earlier = anchor.subtract(const Duration(seconds: 30));
        expect(
          playing.estimatedPositionAt(earlier),
          const Duration(seconds: 10),
        );
      });
    });
  });
}
