import '../../core/protocol/zync_protocol.dart';

/// Supported Android notification variants after Stage 1 evaluation.
enum NotificationVariant {
  /// MediaStyle + MediaSessionCompat with custom arrow actions and seek bar.
  variantB('B'),

  /// One MediaSessionCompat + MediaStyle notification per connected device.
  variantC('C');

  const NotificationVariant(this.code);

  /// Short wire code passed to the Android native bridge and stored on disk.
  final String code;

  /// Resolves a [NotificationVariant] from [code], defaulting to [variantB].
  static NotificationVariant fromCode(String? code) {
    for (final variant in NotificationVariant.values) {
      if (variant.code == code) {
        return variant;
      }
    }
    return NotificationVariant.variantB;
  }
}

/// Immutable state for the circular infinite device carousel.
class DeviceCarouselState {
  /// Creates a carousel state with [devices] and a clamped [activeIndex].
  DeviceCarouselState({
    required List<RemoteDeviceMedia> devices,
    int activeIndex = 0,
  }) : devices = List<RemoteDeviceMedia>.unmodifiable(devices),
       activeIndex = devices.isEmpty
           ? 0
           : ((activeIndex % devices.length) + devices.length) % devices.length;

  /// Ordered devices currently available in the carousel.
  final List<RemoteDeviceMedia> devices;

  /// Index of the currently focused device within [devices].
  final int activeIndex;

  /// Side navigation arrows are shown only when more than one device exists.
  bool get showArrows => devices.length > 1;

  /// Currently selected device, or `null` if [devices] is empty.
  RemoteDeviceMedia? get activeDevice =>
      devices.isEmpty ? null : devices[activeIndex];

  /// Advances to the next device, wrapping around from the end to index 0.
  DeviceCarouselState selectNext() {
    if (devices.length <= 1) {
      return this;
    }
    return DeviceCarouselState(
      devices: devices,
      activeIndex: (activeIndex + 1) % devices.length,
    );
  }

  /// Moves to the previous device, wrapping around from index 0 to the end.
  DeviceCarouselState selectPrevious() {
    if (devices.length <= 1) {
      return this;
    }
    return DeviceCarouselState(
      devices: devices,
      activeIndex: (activeIndex - 1 + devices.length) % devices.length,
    );
  }

  /// Focuses the device matching [deviceId] if present.
  DeviceCarouselState selectById(String deviceId) {
    final index = devices.indexWhere((device) => device.deviceId == deviceId);
    if (index < 0) {
      return this;
    }
    return DeviceCarouselState(devices: devices, activeIndex: index);
  }

  /// Replaces the device list while preserving focus on the current device ID.
  DeviceCarouselState withDevices(List<RemoteDeviceMedia> updatedDevices) {
    if (updatedDevices.isEmpty) {
      return DeviceCarouselState(devices: const <RemoteDeviceMedia>[]);
    }
    final currentId = activeDevice?.deviceId;
    if (currentId != null) {
      final preservedIndex = updatedDevices.indexWhere(
        (device) => device.deviceId == currentId,
      );
      if (preservedIndex >= 0) {
        return DeviceCarouselState(
          devices: updatedDevices,
          activeIndex: preservedIndex,
        );
      }
    }
    return DeviceCarouselState(
      devices: updatedDevices,
      activeIndex: activeIndex,
    );
  }
}
