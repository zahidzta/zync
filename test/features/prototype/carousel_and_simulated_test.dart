import 'package:flutter_test/flutter_test.dart';
import 'package:zync/core/media/media_models.dart';
import 'package:zync/core/protocol/zync_protocol.dart';
import 'package:zync/features/prototype/carousel_state.dart';
import 'package:zync/features/prototype/simulated_devices.dart';

RemoteDeviceMedia _makeDevice(String id) {
  return RemoteDeviceMedia(
    deviceId: id,
    deviceName: 'Device $id',
    state: const MediaState.empty(),
    isSimulated: true,
  );
}

void main() {
  group('NotificationVariant', () {
    test('exposes only B and C and defaults unknown codes to B', () {
      expect(NotificationVariant.values, const <NotificationVariant>[
        NotificationVariant.variantB,
        NotificationVariant.variantC,
      ]);
      expect(NotificationVariant.fromCode('B'), NotificationVariant.variantB);
      expect(NotificationVariant.fromCode('C'), NotificationVariant.variantC);
      expect(NotificationVariant.fromCode('A'), NotificationVariant.variantB);
      expect(NotificationVariant.fromCode(null), NotificationVariant.variantB);
    });
  });

  group('DeviceCarouselState', () {
    test('hides arrows for 0 or 1 devices and wraps circularly for 2+', () {
      final single = DeviceCarouselState(devices: [_makeDevice('a')]);
      expect(single.showArrows, isFalse);
      expect(single.selectNext().activeIndex, 0);
      expect(single.selectPrevious().activeIndex, 0);

      var multi = DeviceCarouselState(
        devices: [_makeDevice('a'), _makeDevice('b'), _makeDevice('c')],
      );
      expect(multi.showArrows, isTrue);
      expect(multi.activeDevice?.deviceId, 'a');

      multi = multi.selectPrevious();
      expect(multi.activeDevice?.deviceId, 'c');

      multi = multi.selectNext();
      expect(multi.activeDevice?.deviceId, 'a');

      multi = multi.selectNext().selectNext();
      expect(multi.activeDevice?.deviceId, 'c');
    });

    test('preserves focused device ID when list updates', () {
      final initial = DeviceCarouselState(
        devices: [_makeDevice('a'), _makeDevice('b')],
        activeIndex: 1,
      );
      final updated = initial.withDevices([
        _makeDevice('host'),
        _makeDevice('a'),
        _makeDevice('b'),
      ]);

      expect(updated.activeDevice?.deviceId, 'b');
      expect(updated.activeIndex, 2);
    });
  });

  group('SimulatedDevicePool', () {
    test('updates playback state, tracks, and seek position', () async {
      var now = DateTime.utc(2026, 12, 17, 12, 0, 0);
      final pool = SimulatedDevicePool(clock: () => now);
      addTearDown(pool.dispose);

      expect(pool.devices, hasLength(2));
      final first = pool.devices.first;
      expect(first.state.status, PlaybackStatus.playing);

      now = now.add(const Duration(seconds: 10));
      pool.performAction(first.deviceId, RemoteMediaAction.togglePlayPause);
      final paused = pool.devices.first;
      expect(paused.state.status, PlaybackStatus.paused);
      expect(paused.state.position, const Duration(seconds: 54));

      final initialTitle = paused.state.title;
      pool.performAction(first.deviceId, RemoteMediaAction.next);
      final skipped = pool.devices.first;
      expect(skipped.state.title, isNot(initialTitle));
      expect(skipped.state.position, Duration.zero);

      pool.performAction(
        first.deviceId,
        RemoteMediaAction.seek,
        seekPosition: const Duration(minutes: 2),
      );
      expect(pool.devices.first.state.position, const Duration(minutes: 2));
    });
  });
}
