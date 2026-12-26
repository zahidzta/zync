import 'dart:async';
import 'dart:io';
import 'dart:ui' show Size, VoidCallback;

import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/l10n/app_strings.dart';

/// Controls desktop window compactness, hide-to-tray close behavior, and startup.
abstract interface class DesktopShellController {
  /// Initializes tray icon, window close interception, and startup integration.
  Future<void> initialize({
    required VoidCallback onAddDeviceRequested,
    required Future<void> Function() onQuitRequested,
  });

  /// Resizes the compact desktop window.
  Future<void> setCompactSize({required double width, required double height});

  /// Shows and focuses the desktop window.
  Future<void> showAndFocus();

  /// Hides the desktop window to the system tray.
  Future<void> hideToTray();

  /// Whether auto-launch at login is currently enabled.
  Future<bool> isLaunchAtStartupEnabled();

  /// Enables or disables auto-launch at login.
  Future<bool> setLaunchAtStartup(bool enabled);

  /// Releases native window, tray, and startup handles.
  Future<void> dispose();
}

/// No-op [DesktopShellController] used in widget tests and mobile targets.
class NoOpDesktopShellController implements DesktopShellController {
  @override
  Future<void> initialize({
    required VoidCallback onAddDeviceRequested,
    required Future<void> Function() onQuitRequested,
  }) async {}

  @override
  Future<void> setCompactSize({
    required double width,
    required double height,
  }) async {}

  @override
  Future<void> showAndFocus() async {}

  @override
  Future<void> hideToTray() async {}

  @override
  Future<bool> isLaunchAtStartupEnabled() async => false;

  @override
  Future<bool> setLaunchAtStartup(bool enabled) async => false;

  @override
  Future<void> dispose() async {}
}

/// Native desktop shell controller using `nativeapi` via tray/window/startup plugins.
class DesktopTrayWindowController implements DesktopShellController {
  /// Creates a controller with centralized [strings].
  DesktopTrayWindowController({this.strings = AppStrings.current});

  /// Centralized UI copy for tray menu items.
  final AppStrings strings;

  Window? _window;
  ListenerId? _windowListenerId;
  TrayIcon? _trayIcon;
  ListenerId? _trayListenerId;
  Menu? _trayMenu;
  final List<MenuItem> _menuItems = <MenuItem>[];
  final List<ListenerId> _menuItemListeners = <ListenerId>[];
  LaunchAtLogin? _launchAtLogin;

  VoidCallback? _onAddDeviceRequested;
  Future<void> Function()? _onQuitRequested;
  bool _isQuitting = false;
  bool _disposed = false;

  @override
  Future<void> initialize({
    required VoidCallback onAddDeviceRequested,
    required Future<void> Function() onQuitRequested,
  }) async {
    if (_disposed) {
      return;
    }
    _onAddDeviceRequested = onAddDeviceRequested;
    _onQuitRequested = onQuitRequested;

    _attachWindow();
    _setupTrayIcon();
    _setupLaunchAtLogin();
  }

  Window? _resolveWindow() {
    if (_window != null) {
      return _window;
    }
    try {
      final current = WindowManager.instance.getCurrent();
      if (current != null) {
        _window = current;
      }
    } catch (_) {}
    return _window;
  }

  void _attachWindow() {
    final window = _resolveWindow();
    if (window == null) {
      return;
    }
    try {
      window.title = strings.appTitle;
      window.minimumSize = const Size(340, 240).toNative();
      window.setSize(const Size(390, 285).toNative(), false);
      _windowListenerId = window.addListener(_handleWindowEvent);
    } catch (_) {}
  }

  void _handleWindowEvent(WindowEvent event) {
    if (_disposed) {
      return;
    }
    switch (event) {
      case WindowCloseRequestedEvent(:final request):
        if (_isQuitting) {
          return;
        }
        request.cancel();
        unawaited(hideToTray());
      default:
        break;
    }
  }

  void _setupTrayIcon() {
    if (_trayIcon != null) {
      return;
    }
    try {
      final tray = TrayIcon.create();
      if (tray == null) {
        return;
      }
      _trayIcon = tray;
      final iconAssetPath = Platform.isWindows
          ? 'assets/tray_icon.ico'
          : (Platform.isLinux ? 'assets/tray_icon.png' : null);
      if (iconAssetPath != null) {
        final icon = ImageAsset.fromAsset(iconAssetPath);
        if (icon != null) {
          tray.icon = icon;
        }
      }
      tray.setTooltip(strings.appTitle);

      final menu = Menu.create();
      if (menu != null) {
        final showHideItem = MenuItem.createWithLabelAndType(
          strings.trayShowHideLabel,
          MenuItemType.normal,
        );
        if (showHideItem != null) {
          _menuItems.add(showHideItem);
          _menuItemListeners.add(
            showHideItem.addListener((MenuEvent event) {
              if (event is MenuItemClickedEvent) {
                unawaited(_toggleWindowVisibility());
              }
            }),
          );
          menu.addItem(showHideItem);
        }

        final addDeviceItem = MenuItem.createWithLabelAndType(
          strings.addDeviceAction,
          MenuItemType.normal,
        );
        if (addDeviceItem != null) {
          _menuItems.add(addDeviceItem);
          _menuItemListeners.add(
            addDeviceItem.addListener((MenuEvent event) {
              if (event is MenuItemClickedEvent) {
                unawaited(showAndFocus());
                _onAddDeviceRequested?.call();
              }
            }),
          );
          menu.addItem(addDeviceItem);
        }

        menu.addSeparator();

        final quitItem = MenuItem.createWithLabelAndType(
          strings.trayQuitLabel,
          MenuItemType.normal,
        );
        if (quitItem != null) {
          _menuItems.add(quitItem);
          _menuItemListeners.add(
            quitItem.addListener((MenuEvent event) {
              if (event is MenuItemClickedEvent) {
                unawaited(_quitApplication());
              }
            }),
          );
          menu.addItem(quitItem);
        }

        _trayMenu = menu;
        tray.setContextMenu(menu);
      }

      tray.setContextMenuTrigger(ContextMenuTrigger.rightClicked);
      _trayListenerId = tray.addListener(_handleTrayEvent);
      tray.setVisible(true);
    } catch (_) {}
  }

  void _handleTrayEvent(TrayIconEvent event) {
    if (_disposed) {
      return;
    }
    switch (event) {
      case TrayIconClickedEvent():
        unawaited(_toggleWindowVisibility());
      case TrayIconDoubleClickedEvent():
        unawaited(showAndFocus());
      case TrayIconRightClickedEvent():
        _trayIcon?.openContextMenu();
    }
  }

  void _setupLaunchAtLogin() {
    try {
      final instance = LaunchAtLogin.createWithIdAndDisplayName(
        'dev.zync.zync',
        strings.appTitle,
      );
      if (instance != null) {
        instance.setProgram(Platform.resolvedExecutable, const <String>[]);
        _launchAtLogin = instance;
      }
    } catch (_) {}
  }

  Future<void> _toggleWindowVisibility() async {
    final window = _resolveWindow();
    if (window == null) {
      return;
    }
    if (window.isVisible) {
      await hideToTray();
    } else {
      await showAndFocus();
    }
  }

  Future<void> _quitApplication() async {
    if (_isQuitting) {
      return;
    }
    _isQuitting = true;
    try {
      await _onQuitRequested?.call();
    } catch (_) {}
    final window = _resolveWindow();
    await dispose();
    if (window != null) {
      try {
        window.close();
        return;
      } catch (_) {}
    }
    exit(0);
  }

  @override
  Future<void> setCompactSize({
    required double width,
    required double height,
  }) async {
    final window = _resolveWindow();
    if (window == null) {
      return;
    }
    try {
      window.setSize(Size(width, height).toNative(), false);
    } catch (_) {}
  }

  @override
  Future<void> showAndFocus() async {
    final window = _resolveWindow();
    if (window == null) {
      return;
    }
    try {
      window.show();
      window.focus();
    } catch (_) {}
  }

  @override
  Future<void> hideToTray() async {
    final window = _resolveWindow();
    if (window == null) {
      return;
    }
    try {
      window.hide();
    } catch (_) {}
  }

  @override
  Future<bool> isLaunchAtStartupEnabled() async {
    try {
      return _launchAtLogin?.isEnabled ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> setLaunchAtStartup(bool enabled) async {
    final startup = _launchAtLogin;
    if (startup == null) {
      return false;
    }
    try {
      return enabled ? startup.enable() : startup.disable();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) {
      return;
    }
    _disposed = true;

    final windowId = _windowListenerId;
    _windowListenerId = null;
    if (windowId != null) {
      try {
        _window?.removeListener(windowId);
      } catch (_) {}
    }

    final trayId = _trayListenerId;
    _trayListenerId = null;
    if (trayId != null) {
      try {
        _trayIcon?.removeListener(trayId);
      } catch (_) {}
    }

    for (
      var i = 0;
      i < _menuItems.length && i < _menuItemListeners.length;
      i++
    ) {
      try {
        _menuItems[i].removeListener(_menuItemListeners[i]);
      } catch (_) {}
    }
    _menuItemListeners.clear();
    for (final item in _menuItems) {
      try {
        item.dispose();
      } catch (_) {}
    }
    _menuItems.clear();

    try {
      _trayMenu?.dispose();
    } catch (_) {}
    _trayMenu = null;

    try {
      _trayIcon?.setVisible(false);
      _trayIcon?.dispose();
    } catch (_) {}
    _trayIcon = null;

    try {
      _launchAtLogin?.dispose();
    } catch (_) {}
    _launchAtLogin = null;
  }
}
