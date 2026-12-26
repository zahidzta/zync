import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zync/core/media/media_models.dart';
import 'package:zync/platform/linux/linux_media_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'LinuxMediaController decodes MPRIS snapshot and sends commands',
    () async {
      final calls = <MethodCall>[];
      const methodChannel = MethodChannel('dev.zync.zync/linux_media_test');
      const eventChannel = EventChannel(
        'dev.zync.zync/linux_media_events_test',
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (call) async {
            calls.add(call);
            if (call.method == 'getState') {
              return <String, Object?>{
                'title': 'Linux Track',
                'artist': 'Linux Artist',
                'status': 'playing',
                'positionMs': 25000,
                'durationMs': 180000,
                'updatedAtEpochMs': 1700000000000,
                'artworkBytes': Uint8List.fromList(<int>[9, 8, 7]),
                'volumePercent': 40,
                'capabilities': <String, Object?>{
                  'canPlay': true,
                  'canPause': true,
                  'canSkipNext': true,
                  'canSkipPrevious': true,
                  'canSeek': true,
                },
              };
            }
            return true;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(methodChannel, null);
      });

      final controller = LinuxMediaController(
        methodChannel: methodChannel,
        eventChannel: eventChannel,
      );
      addTearDown(controller.dispose);

      await controller.refreshState();

      expect(controller.currentState.title, 'Linux Track');
      expect(controller.currentState.artist, 'Linux Artist');
      expect(controller.currentState.status, PlaybackStatus.playing);
      expect(controller.currentState.position, const Duration(seconds: 25));
      expect(controller.currentState.duration, const Duration(minutes: 3));
      expect(
        controller.currentState.artworkBytes,
        Uint8List.fromList(<int>[9, 8, 7]),
      );
      expect(controller.currentState.capabilities.canSeek, isTrue);
      expect(controller.currentState.volumePercent, 40);

      await controller.play();
      await controller.pause();
      await controller.next();
      await controller.previous();
      await controller.seek(const Duration(seconds: 60));
      await controller.volumeUp();
      await controller.volumeDown();

      expect(
        calls.map((c) => c.method).toList(),
        containsAll(<String>[
          'getState',
          'play',
          'pause',
          'next',
          'previous',
          'seek',
          'volumeUp',
          'volumeDown',
        ]),
      );
      final seekCall = calls.firstWhere((c) => c.method == 'seek');
      expect(
        (seekCall.arguments as Map<Object?, Object?>)['positionMs'],
        60000,
      );
    },
  );
}
