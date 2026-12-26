import 'package:flutter_test/flutter_test.dart';
import 'package:zync/core/media/media_models.dart';
import 'package:zync/core/protocol/zync_protocol.dart';
import 'package:zync/features/prototype/carousel_state.dart';

RemoteDeviceMedia _makeDevice(String id) {
  return RemoteDeviceMedia(
    deviceId: id,
    deviceName: 'Device $id',
    state: const MediaState.empty(),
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
}
