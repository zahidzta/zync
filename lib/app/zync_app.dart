import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../core/discovery/mdns_service.dart';
import '../core/l10n/app_strings.dart';
import '../core/media/media_controller.dart';
import '../core/network/zync_mesh_node.dart';
import '../core/storage/zync_storage.dart';
import '../features/home/home_screen.dart';
import '../features/host/windows_host_screen.dart';
import '../features/remote/android_remote_screen.dart';
import '../platform/android/android_notification_bridge.dart';
import '../platform/desktop/desktop_shell_controller.dart';
import '../platform/media_controller_factory.dart';

/// Platform target selector used to route Zync platform screens.
enum PrototypePlatformTarget { windows, linux, android, other }

/// Root Flutter widget for the Zync application.
class ZyncApp extends StatefulWidget {
  /// Creates the root app widget.
  const ZyncApp({
    super.key,
    this.strings = AppStrings.current,
    this.mediaController,
    this.storage,
    this.mdnsService,
    this.desktopShell,
    this.meshNode,
    this.notificationBridge,
    this.platformTargetOverride,
    this.autoStartHostServices = true,
  });

  /// Centralized UI copy passed down to screens.
  final AppStrings strings;

  /// Optional [MediaController] injected for testing or platform wiring.
  final MediaController? mediaController;

  /// Optional [ZyncStorage] injected for widget tests.
  final ZyncStorage? storage;

  /// Optional [MdnsService] injected for widget tests.
  final MdnsService? mdnsService;

  /// Optional [DesktopShellController] injected for widget tests.
  final DesktopShellController? desktopShell;

  /// Optional [ZyncMeshNode] injected for widget tests.
  final ZyncMeshNode? meshNode;

  /// Optional [AndroidNotificationBridge] injected for widget tests.
  final AndroidNotificationBridge? notificationBridge;

  /// Optional platform override used by widget tests.
  final PrototypePlatformTarget? platformTargetOverride;

  /// Whether platform services auto-start on mount.
  final bool autoStartHostServices;

  @override
  State<ZyncApp> createState() => _ZyncAppState();
}

class _ZyncAppState extends State<ZyncApp> {
  MediaController? _ownedController;

  PrototypePlatformTarget get _target {
    if (widget.platformTargetOverride != null) {
      return widget.platformTargetOverride!;
    }
    if (Platform.isWindows) {
      return PrototypePlatformTarget.windows;
    }
    if (Platform.isLinux) {
      return PrototypePlatformTarget.linux;
    }
    if (Platform.isAndroid) {
      return PrototypePlatformTarget.android;
    }
    return PrototypePlatformTarget.other;
  }

  MediaController _resolveController() {
    if (widget.mediaController != null) {
      return widget.mediaController!;
    }
    return _ownedController ??= createPlatformMediaController();
  }

  @override
  void dispose() {
    final owned = _ownedController;
    _ownedController = null;
    if (owned != null) {
      unawaited(owned.dispose());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const seedColor = Color(0xFF00668B);

    final Widget home;
    switch (_target) {
      case PrototypePlatformTarget.windows:
      case PrototypePlatformTarget.linux:
        home = WindowsHostScreen(
          mediaController: _resolveController(),
          strings: widget.strings,
          storage: widget.storage,
          mdnsService: widget.mdnsService,
          desktopShell: widget.desktopShell,
          meshNode: widget.meshNode,
          autoStartServices: widget.autoStartHostServices,
        );
      case PrototypePlatformTarget.android:
        home = AndroidRemoteScreen(
          strings: widget.strings,
          mediaController: widget.mediaController ?? _resolveController(),
          storage: widget.storage,
          mdnsService: widget.mdnsService,
          meshNode: widget.meshNode,
          notificationBridge: widget.notificationBridge,
          autoStartServices: widget.autoStartHostServices,
        );
      case PrototypePlatformTarget.other:
        home = HomeScreen(strings: widget.strings);
    }

    return MaterialApp(
      title: widget.strings.appTitle,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: seedColor),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: seedColor,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: home,
    );
  }
}
