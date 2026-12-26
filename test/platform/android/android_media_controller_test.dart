import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zync/core/media/media_models.dart';
import 'package:zync/platform/android/android_media_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AndroidMediaController decodes snapshot and dispatches commands',
    () async {
      final calls = <MethodCall>[];
      const methodChannel = MethodChannel('dev.zync.zync/android_media_test');
      const eventChannel = EventChannel(
        'dev.zync.zync/android_media_events_test',
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (call) async {
            calls.add(call);
            if (call.method == 'isNotificationAccessGranted') {
              return true;
            }
            if (call.method == 'getState') {
              return <String, Object?>{
                'title': 'Phone Track',
                'artist': 'Phone Artist',
                'status': 'playing',
                'positionMs': 12000,
                'durationMs': 240000,
                'updatedAtEpochMs': 1700000000000,
                'artworkBytes': Uint8List.fromList(<int>[1, 2, 3, 4]),
                'volumePercent': 72,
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

      final controller = AndroidMediaController(
        methodChannel: methodChannel,
        eventChannel: eventChannel,
      );
      addTearDown(controller.dispose);

      expect(await controller.isNotificationAccessGranted(), isTrue);
      await controller.refreshState();

      expect(controller.currentState.title, 'Phone Track');
      expect(controller.currentState.artist, 'Phone Artist');
      expect(controller.currentState.status, PlaybackStatus.playing);
      expect(controller.currentState.position, const Duration(seconds: 12));
      expect(controller.currentState.duration, const Duration(minutes: 4));
      expect(
        controller.currentState.artworkBytes,
        Uint8List.fromList(<int>[1, 2, 3, 4]),
      );
      expect(controller.currentState.capabilities.canSeek, isTrue);
      expect(controller.currentState.volumePercent, 72);

      await controller.play();
      await controller.pause();
      await controller.next();
      await controller.previous();
      await controller.seek(const Duration(seconds: 45));
      await controller.volumeUp();
      await controller.volumeDown();
      await controller.openNotificationAccessSettings();

      expect(
        calls.map((c) => c.method).toList(),
        containsAll(<String>[
          'isNotificationAccessGranted',
          'getState',
          'play',
          'pause',
          'next',
          'previous',
          'seek',
          'volumeUp',
          'volumeDown',
          'openNotificationAccessSettings',
        ]),
      );
      final seekCall = calls.firstWhere((c) => c.method == 'seek');
      expect(
        (seekCall.arguments as Map<Object?, Object?>)['positionMs'],
        45000,
      );
    },
  );
}
