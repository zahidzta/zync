import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/discovery/mdns_service.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/media/media_controller.dart';
import '../../core/media/media_models.dart';
import '../../core/network/zync_mesh_node.dart';
import '../../core/protocol/zync_protocol.dart';
import '../../core/security/tls_identity.dart';
import '../../core/storage/zync_storage.dart';
import '../../platform/android/android_media_controller.dart';
import '../../platform/android/android_notification_bridge.dart';
import '../pairing/mesh_pairing_dialog.dart';
import '../prototype/carousel_state.dart';
import 'remote_device_card.dart';

/// Stage 4 Android remote-control screen: vertical list of devices,
/// full-mesh pairing, and persistent media notification (Variants B and C).
class AndroidRemoteScreen extends StatefulWidget {
  /// Creates the Android remote screen.
  const AndroidRemoteScreen({
    super.key,
    this.strings = AppStrings.current,
    this.mediaController,
    this.storage,
    this.mdnsService,
    this.notificationBridge,
    this.meshNode,
    this.autoStartServices = true,
  });

  /// Centralized UI copy.
  final AppStrings strings;

  /// Optional local [MediaController] (defaults to [NoOpMediaController]).
  final MediaController? mediaController;

  /// Optional storage override for tests.
  final ZyncStorage? storage;

  /// Optional mDNS service override for tests.
  final MdnsService? mdnsService;

  /// Optional notification bridge override for tests.
  final AndroidNotificationBridge? notificationBridge;

  /// Optional [ZyncMeshNode] override for tests.
  final ZyncMeshNode? meshNode;

  /// Whether mesh node, discovery, and foreground notification auto-start.
  final bool autoStartServices;

  @override
  State<AndroidRemoteScreen> createState() => _AndroidRemoteScreenState();
}

class _AndroidRemoteScreenState extends State<AndroidRemoteScreen>
    with WidgetsBindingObserver {
  late final ZyncStorage _storage;
  late final MdnsService _mdnsService;
  late final AndroidNotificationBridge _bridge;
  late final MediaController _localMediaController;
  late final bool _ownsMediaController;
  late final bool _ownsMdns;
  late final bool _ownsBridge;
  late final bool _ownsMeshNode;

  ZyncMeshNode? _meshNode;
  DeviceIdentity? _localIdentity;
  TlsIdentity? _tlsIdentity;

  StreamSubscription<List<MeshPeerState>>? _peersSub;
  StreamSubscription<List<DiscoveredHost>>? _mdnsSub;
  StreamSubscription<AndroidNotificationAction>? _actionSub;
  Timer? _progressTicker;

  List<MeshPeerState> _meshPeers = const <MeshPeerState>[];
  List<DiscoveredHost> _discoveredHosts = const <DiscoveredHost>[];
  NotificationVariant _selectedVariant = NotificationVariant.variantB;
  bool _notificationActive = false;
  bool _mediaAccessGranted = true;
  bool _initializing = true;
  bool _disposed = false;
  AndroidNotificationStatus _notificationStatus =
      const AndroidNotificationStatus.unknown();

  late DeviceCarouselState _carousel;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _storage = widget.storage ?? ZyncStorage();
    _ownsMdns = widget.mdnsService == null;
    _mdnsService = widget.mdnsService ?? BonsoirMdnsService();
    _ownsBridge = widget.notificationBridge == null;
    _bridge = widget.notificationBridge ?? AndroidNotificationBridge();
    _ownsMeshNode = widget.meshNode == null;
    _ownsMediaController = widget.mediaController == null;
    _localMediaController = widget.mediaController ?? NoOpMediaController();

    _carousel = DeviceCarouselState(devices: _buildNotificationDeviceList());

    _actionSub = _bridge.actions.listen((action) {
      unawaited(_handleNotificationAction(action));
    });

    _progressTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      final anyPlaying = _carousel.devices.any(
        (d) => d.state.status == PlaybackStatus.playing,
      );
      if (mounted && anyPlaying) {
        setState(() {});
      }
    });

    unawaited(_initialize());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshNotificationStatus());
      unawaited(_refreshMediaAccessStatus());
      final node = _meshNode;
      if (node != null && !node.isRunning && widget.autoStartServices) {
        unawaited(
          node.start(port: defaultZyncPort).catchError((Object _) => -1),
        );
      }
    }
  }

  Future<void> _openMediaAccessSettings() async {
    final controller = _localMediaController;
    if (controller is AndroidMediaController) {
      await controller.openNotificationAccessSettings();
    }
  }

  Future<void> _refreshMediaAccessStatus() async {
    final controller = _localMediaController;
    if (controller is! AndroidMediaController) {
      return;
    }
    final granted = await controller.isNotificationAccessGranted();
    if (granted) {
      await controller.refreshState();
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _mediaAccessGranted = granted;
    });
  }

  Future<void> _initialize() async {
    await _refreshNotificationStatus();
    await _refreshMediaAccessStatus();

    final injectedNode = widget.meshNode;
    final DeviceIdentity identity;
    final TlsIdentity tlsIdentity;
    if (injectedNode != null) {
      identity = injectedNode.localIdentity;
      tlsIdentity = injectedNode.tlsIdentity;
    } else {
      final dir = await _storage.resolveDirectory();
      identity = await _storage.loadOrCreateIdentity(
        defaultName: widget.strings.androidRemoteFallbackName,
      );
      tlsIdentity = await const TlsIdentityManager().loadOrCreate(
        dir,
        commonName: identity.deviceName,
      );
    }

    if (_disposed || !mounted) {
      return;
    }

    final node =
        injectedNode ??
        ZyncMeshNode(
          mediaController: _localMediaController,
          tlsIdentity: tlsIdentity,
          storage: _storage,
          localIdentity: identity,
          localPlatform: 'android',
          mdnsService: _mdnsService,
        );

    _peersSub = node.peersStream.listen(_handlePeersChanged);
    _mdnsSub = node.discoveredHostsStream.listen((hosts) {
      if (!mounted) {
        return;
      }
      setState(() {
        _discoveredHosts = hosts;
      });
    });

    final savedPeers = await _storage.loadPairedPeers();
    if (_disposed || !mounted) {
      if (_ownsMeshNode) {
        await node.dispose();
      }
      return;
    }

    final initialPeers = node.peers.isNotEmpty
        ? node.peers
        : savedPeers
              .map(
                (record) => MeshPeerState(
                  peer: record,
                  status: PeerConnectionStatus.offline,
                ),
              )
              .toList(growable: false);

    setState(() {
      _localIdentity = node.localIdentity;
      _tlsIdentity = node.tlsIdentity;
      _meshNode = node;
      _selectedVariant = identity.preferredNotificationVariant;
      _meshPeers = initialPeers;
      _discoveredHosts = node.discoveredHosts;
      _initializing = false;
      _rebuildCarousel();
    });

    if (widget.autoStartServices) {
      try {
        await node.start(port: defaultZyncPort);
      } catch (_) {}

      final hasNonRevokedPeer = _meshPeers.any(
        (p) => p.status != PeerConnectionStatus.revoked,
      );
      if (hasNonRevokedPeer && !_disposed) {
        await _startOrRefreshNotification();
      }
    }
  }

  void _handlePeersChanged(List<MeshPeerState> peers) {
    if (!mounted) {
      return;
    }
    final hadRevokedTransition = peers.any(
      (p) =>
          p.status == PeerConnectionStatus.revoked &&
          _meshPeers.any(
            (prev) =>
                prev.peer.deviceId == p.peer.deviceId &&
                prev.status != PeerConnectionStatus.revoked,
          ),
    );
    final hasActiveRemotePeers = peers.any(
      (p) => p.status != PeerConnectionStatus.revoked,
    );

    setState(() {
      _meshPeers = peers;
      _rebuildCarousel();
    });

    if (hadRevokedTransition && !hasActiveRemotePeers) {
      unawaited(_stopNotification());
      return;
    }
    if (hasActiveRemotePeers &&
        !_notificationActive &&
        widget.autoStartServices) {
      unawaited(_startOrRefreshNotification());
      return;
    }
    unawaited(_syncNotificationIfActive());
  }

  RemoteDeviceMedia _displayDeviceForPeer(MeshPeerState peerState) {
    final s = widget.strings;
    final peer = peerState.peer;
    if (peerState.status == PeerConnectionStatus.connected) {
      return peerState.media ??
          RemoteDeviceMedia(
            deviceId: peer.deviceId,
            deviceName: peer.deviceName,
            isSimulated: false,
            state: MediaState(
              title: s.waitingForHostState,
              artist: peer.deviceName,
              status: PlaybackStatus.stopped,
              position: Duration.zero,
              duration: Duration.zero,
              updatedAtUtc: null,
              capabilities: const MediaCapabilities.none(),
            ),
          );
    }

    final alertTitle =
        (peerState.status == PeerConnectionStatus.reconnecting ||
            peerState.status == PeerConnectionStatus.connecting)
        ? s.notificationReconnectingTitle
        : s.notificationDisconnectedTitle;
    final baseState = peerState.media?.state ?? const MediaState.empty();

    return RemoteDeviceMedia(
      deviceId: peer.deviceId,
      deviceName: peer.deviceName,
      isSimulated: false,
      state: baseState.copyWith(
        title: alertTitle,
        artist: '${peer.deviceName} · ${_statusText(peerState.status, s)}',
        status: PlaybackStatus.stopped,
      ),
    );
  }

  List<RemoteDeviceMedia> _buildNotificationDeviceList() {
    return _meshPeers
        .where((p) => p.status != PeerConnectionStatus.revoked)
        .map(_displayDeviceForPeer)
        .toList(growable: false);
  }

  void _rebuildCarousel() {
    _carousel = _carousel.withDevices(_buildNotificationDeviceList());
  }

  void _selectNotificationDevice(String deviceId) {
    final index = _carousel.devices.indexWhere((d) => d.deviceId == deviceId);
    if (index < 0 || index == _carousel.activeIndex) {
      return;
    }
    setState(() {
      _carousel = DeviceCarouselState(
        devices: _carousel.devices,
        activeIndex: index,
      );
    });
    unawaited(_syncNotificationIfActive());
  }

  Future<void> _refreshNotificationStatus() async {
    final status = await _bridge.getStatus();
    if (!mounted) {
      return;
    }
    setState(() {
      _notificationStatus = status;
    });
  }

  Future<void> _openMeshPairingDialog({int initialTabIndex = 1}) async {
    final node = _meshNode;
    if (node == null) {
      return;
    }
    if (!node.isRunning && widget.autoStartServices) {
      try {
        await node.start(port: defaultZyncPort);
      } catch (_) {}
    }
    final ips = await ZyncMeshNode.listLocalIpv4Addresses();
    if (!mounted) {
      return;
    }

    final paired = await showDialog<bool>(
      context: context,
      builder: (_) => MeshPairingDialog(
        meshNode: node,
        availableAddresses: ips,
        initialTabIndex: initialTabIndex,
        strings: widget.strings,
      ),
    );

    if (paired == true && mounted) {
      setState(() {
        _meshPeers = node.peers;
        _rebuildCarousel();
      });
      await _startOrRefreshNotification();
    }
  }

  Future<void> _handleVariantChanged(NotificationVariant variant) async {
    setState(() {
      _selectedVariant = variant;
    });
    final identity = _localIdentity;
    if (identity != null) {
      final updated = identity.copyWith(preferredNotificationVariant: variant);
      _localIdentity = updated;
      await _storage.saveIdentity(updated);
    }
    await _syncNotificationIfActive();
  }

  Future<void> _handleNotificationAction(
    AndroidNotificationAction event,
  ) async {
    switch (event.kind) {
      case AndroidNotificationActionKind.deviceNext:
        setState(() {
          _carousel = _carousel.selectNext();
        });
        await _syncNotificationIfActive();
      case AndroidNotificationActionKind.devicePrev:
        setState(() {
          _carousel = _carousel.selectPrevious();
        });
        await _syncNotificationIfActive();
      case AndroidNotificationActionKind.dismissAndRevoke:
        await _handleDismissAndRevoke();
      case AndroidNotificationActionKind.play:
      case AndroidNotificationActionKind.pause:
      case AndroidNotificationActionKind.togglePlayPause:
      case AndroidNotificationActionKind.next:
      case AndroidNotificationActionKind.previous:
      case AndroidNotificationActionKind.seek:
      case AndroidNotificationActionKind.volumeUp:
      case AndroidNotificationActionKind.volumeDown:
        final targetId = event.deviceId ?? _carousel.activeDevice?.deviceId;
        if (targetId == null) {
          return;
        }
        final remoteAction = _mapActionKind(event.kind);
        final seekPos = event.positionMs != null
            ? Duration(milliseconds: event.positionMs!)
            : null;

        await _dispatchDeviceCommand(targetId, remoteAction, position: seekPos);
    }
  }

  Future<void> _dispatchDeviceCommand(
    String targetId,
    RemoteMediaAction action, {
    Duration? position,
  }) async {
    await _meshNode?.sendCommand(targetId, action, position: position);
  }

  Future<void> _handleDismissAndRevoke() async {
    final node = _meshNode;
    final peersSnapshot = List<MeshPeerState>.from(_meshPeers);
    if (node != null) {
      for (final peerState in peersSnapshot) {
        if (peerState.status == PeerConnectionStatus.revoked) {
          await node.removePeer(peerState.peer.deviceId);
        } else {
          await node.revokePeer(peerState.peer.deviceId);
        }
      }
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _notificationActive = false;
      _rebuildCarousel();
    });
    await _bridge.stop();
  }

  RemoteMediaAction _mapActionKind(AndroidNotificationActionKind kind) {
    switch (kind) {
      case AndroidNotificationActionKind.play:
        return RemoteMediaAction.play;
      case AndroidNotificationActionKind.pause:
        return RemoteMediaAction.pause;
      case AndroidNotificationActionKind.togglePlayPause:
        return RemoteMediaAction.togglePlayPause;
      case AndroidNotificationActionKind.next:
        return RemoteMediaAction.next;
      case AndroidNotificationActionKind.previous:
        return RemoteMediaAction.previous;
      case AndroidNotificationActionKind.seek:
        return RemoteMediaAction.seek;
      case AndroidNotificationActionKind.volumeUp:
        return RemoteMediaAction.volumeUp;
      case AndroidNotificationActionKind.volumeDown:
        return RemoteMediaAction.volumeDown;
      case AndroidNotificationActionKind.deviceNext:
      case AndroidNotificationActionKind.devicePrev:
      case AndroidNotificationActionKind.dismissAndRevoke:
        return RemoteMediaAction.togglePlayPause;
    }
  }

  Future<void> _startOrRefreshNotification() async {
    if (!_notificationStatus.postNotificationsGranted) {
      await _bridge.requestPermission();
      await _refreshNotificationStatus();
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _notificationActive = true;
    });
    await _bridge.startOrUpdate(
      variant: _selectedVariant,
      activeIndex: _carousel.activeIndex,
      devices: _carousel.devices,
    );
  }

  Future<void> _stopNotification() async {
    setState(() {
      _notificationActive = false;
    });
    await _bridge.stop();
  }

  Future<void> _syncNotificationIfActive() async {
    if (!_notificationActive) {
      return;
    }
    if (_carousel.devices.isEmpty) {
      await _stopNotification();
      return;
    }
    await _bridge.startOrUpdate(
      variant: _selectedVariant,
      activeIndex: _carousel.activeIndex,
      devices: _carousel.devices,
    );
  }

  String _statusText(PeerConnectionStatus status, AppStrings s) {
    switch (status) {
      case PeerConnectionStatus.offline:
        return s.statusDisconnected;
      case PeerConnectionStatus.connecting:
        return s.statusConnecting;
      case PeerConnectionStatus.connected:
        return s.statusConnected;
      case PeerConnectionStatus.reconnecting:
        return s.statusReconnecting;
      case PeerConnectionStatus.revoked:
        return s.statusRevoked;
    }
  }

  Future<void> _confirmLeaveNetwork({bool popSheet = false}) async {
    final s = widget.strings;
    final theme = Theme.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s.leaveNetworkTitle),
        content: Text(s.leaveNetworkConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(s.cancelAction),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: theme.colorScheme.error,
              foregroundColor: theme.colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(s.leaveNetworkAction),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    if (popSheet) {
      Navigator.of(context).pop();
    }
    await _meshNode?.leaveMesh();
    await _stopNotification();
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(s.leftNetworkMessage)));
  }

  Future<void> _openSettingsSheet() async {
    final s = widget.strings;
    final theme = Theme.of(context);
    final node = _meshNode;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final isMeshRunning = node?.isRunning ?? false;
            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.settingsTitle, style: theme.textTheme.titleLarge),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Icon(
                          isMeshRunning ? Icons.lock : Icons.lock_open,
                          size: 18,
                          color: isMeshRunning
                              ? theme.colorScheme.primary
                              : theme.colorScheme.error,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            isMeshRunning
                                ? s.meshActiveLabel
                                : s.meshStoppedLabel,
                            style: theme.textTheme.titleSmall,
                          ),
                        ),
                      ],
                    ),
                    if (_tlsIdentity != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        '${s.listeningOnPort}: ${node?.boundPort ?? defaultZyncPort} · '
                        '${formatFingerprintShort(_tlsIdentity!.fingerprintSha256)}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                    const Divider(height: 24),
                    Text(
                      s.notificationSectionTitle,
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    RadioGroup<NotificationVariant>(
                      groupValue: _selectedVariant,
                      onChanged: (value) {
                        if (value != null) {
                          setSheetState(() {});
                          unawaited(_handleVariantChanged(value));
                        }
                      },
                      child: Column(
                        children: [
                          RadioListTile<NotificationVariant>(
                            contentPadding: EdgeInsets.zero,
                            value: NotificationVariant.variantB,
                            title: Text(s.variantBTitle),
                            subtitle: Text(s.variantBDescription),
                          ),
                          RadioListTile<NotificationVariant>(
                            contentPadding: EdgeInsets.zero,
                            value: NotificationVariant.variantC,
                            title: Text(s.variantCTitle),
                            subtitle: Text(s.variantCDescription),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _notificationActive
                          ? s.notificationActive
                          : s.notificationInactive,
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (_notificationActive)
                          OutlinedButton(
                            onPressed: () async {
                              await _stopNotification();
                              setSheetState(() {});
                            },
                            child: Text(s.stopNotification),
                          ),
                        FilledButton(
                          onPressed: _carousel.devices.isEmpty
                              ? null
                              : () async {
                                  await _startOrRefreshNotification();
                                  setSheetState(() {});
                                },
                          child: Text(
                            _notificationActive
                                ? s.updateNotification
                                : s.startNotification,
                          ),
                        ),
                      ],
                    ),
                    if (_localMediaController is AndroidMediaController) ...[
                      const Divider(height: 24),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  s.mediaAccessTitle,
                                  style: theme.textTheme.titleSmall,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  s.mediaAccessHint,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          TextButton(
                            onPressed: () =>
                                unawaited(_openMediaAccessSettings()),
                            child: Text(s.grantMediaAccessAction),
                          ),
                        ],
                      ),
                    ],
                    if (!_notificationStatus.ignoringBatteryOptimizations) ...[
                      const Divider(height: 24),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              s.batteryOptimizationWarning,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () =>
                                unawaited(_bridge.openBatterySettings()),
                            child: Text(s.openBatterySettings),
                          ),
                        ],
                      ),
                    ],
                    if (_meshPeers.isNotEmpty) ...[
                      const Divider(height: 24),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: theme.colorScheme.error,
                          ),
                          onPressed: () =>
                              unawaited(_confirmLeaveNetwork(popSheet: true)),
                          icon: const Icon(Icons.logout),
                          label: Text(s.leaveNetworkAction),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _progressTicker?.cancel();
    unawaited(_peersSub?.cancel());
    unawaited(_mdnsSub?.cancel());
    unawaited(_actionSub?.cancel());
    if (_ownsMediaController) {
      unawaited(_localMediaController.dispose());
    }
    if (_ownsMeshNode) {
      final node = _meshNode;
      if (node != null) {
        unawaited(node.dispose());
      }
    }
    if (_ownsMdns) {
      unawaited(_mdnsService.dispose());
    }
    if (_ownsBridge) {
      unawaited(_bridge.dispose());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final theme = Theme.of(context);
    final node = _meshNode;
    final activeNotificationId = _carousel.activeDevice?.deviceId;
    final showPin = _carousel.devices.length > 1;
    final hasAnyDevice = _meshPeers.isNotEmpty;
    final needsNotificationPermission =
        !_notificationStatus.postNotificationsGranted ||
        !_notificationStatus.notificationsEnabled;
    final needsMediaAccess =
        _localMediaController is AndroidMediaController && !_mediaAccessGranted;

    return Scaffold(
      appBar: AppBar(
        title: Text(s.remoteScreenTitle),
        actions: [
          if (_meshPeers.isNotEmpty)
            IconButton(
              tooltip: s.leaveNetworkAction,
              onPressed: _initializing
                  ? null
                  : () => unawaited(_confirmLeaveNetwork()),
              icon: const Icon(Icons.logout),
            ),
          IconButton(
            tooltip: s.shareThisDeviceTab,
            onPressed: _initializing
                ? null
                : () => unawaited(_openMeshPairingDialog(initialTabIndex: 0)),
            icon: const Icon(Icons.qr_code_2),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: IconButton(
              tooltip: s.settingsTitle,
              onPressed: _initializing
                  ? null
                  : () => unawaited(_openSettingsSheet()),
              icon: const Icon(Icons.settings_outlined),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _initializing
            ? null
            : () => unawaited(_openMeshPairingDialog(initialTabIndex: 1)),
        icon: const Icon(Icons.add),
        label: Text(s.addDeviceAction),
      ),
      body: !hasAnyDevice
          ? _buildEmptyState(
              theme,
              s,
              needsNotificationPermission,
              needsMediaAccess,
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
              children: [
                if (needsMediaAccess)
                  Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Icon(
                            Icons.music_note_outlined,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  s.mediaAccessTitle,
                                  style: theme.textTheme.titleSmall,
                                ),
                                Text(
                                  s.mediaAccessHint,
                                  style: theme.textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.tonal(
                            onPressed: () =>
                                unawaited(_openMediaAccessSettings()),
                            child: Text(s.grantMediaAccessAction),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (needsNotificationPermission)
                  Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Icon(
                            Icons.notifications_off_outlined,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              s.grantNotificationPermission,
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                          FilledButton.tonal(
                            onPressed: () {
                              unawaited(
                                _bridge.requestPermission().then(
                                  (_) => _refreshNotificationStatus(),
                                ),
                              );
                            },
                            child: Text(s.startNotification),
                          ),
                        ],
                      ),
                    ),
                  ),
                for (final peerState in _meshPeers)
                  RemoteDeviceCard(
                    key: ValueKey<String>(peerState.peer.deviceId),
                    device: _displayDeviceForPeer(peerState),
                    platform: peerState.peer.platform,
                    status: peerState.status,
                    hostLabel: peerState.peer.lastHost != null
                        ? '${peerState.peer.lastHost}:${peerState.peer.port}'
                        : null,
                    isActiveInNotification:
                        peerState.peer.deviceId == activeNotificationId,
                    showNotificationPin: showPin,
                    onPinToNotification: () =>
                        _selectNotificationDevice(peerState.peer.deviceId),
                    onCommand: (action, {Duration? position}) {
                      unawaited(
                        _dispatchDeviceCommand(
                          peerState.peer.deviceId,
                          action,
                          position: position,
                        ),
                      );
                    },
                    onReconnect: node == null
                        ? null
                        : () => unawaited(
                            node.reconnectPeer(peerState.peer.deviceId),
                          ),
                    onRevoke: node == null
                        ? null
                        : () => unawaited(
                            node.revokePeer(peerState.peer.deviceId),
                          ),
                    onRemove: node == null
                        ? null
                        : () => unawaited(
                            node.removePeer(peerState.peer.deviceId),
                          ),
                    strings: s,
                  ),
              ],
            ),
    );
  }

  Widget _buildEmptyState(
    ThemeData theme,
    AppStrings s,
    bool needsNotificationPermission,
    bool needsMediaAccess,
  ) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 96),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.devices_other,
              size: 56,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 12),
            Text(
              s.noDevicesConnected,
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              s.noPairedPeersMessage,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            if (_discoveredHosts.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                '${s.discoveredHostsTitle}: '
                '${_discoveredHosts.map((h) => h.serverName).join(', ')}',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.primary,
                ),
                textAlign: TextAlign.center,
              ),
            ],
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: _initializing
                      ? null
                      : () => unawaited(
                          _openMeshPairingDialog(initialTabIndex: 1),
                        ),
                  icon: const Icon(Icons.qr_code_scanner),
                  label: Text(s.addDeviceAction),
                ),
                OutlinedButton.icon(
                  onPressed: _initializing
                      ? null
                      : () => unawaited(
                          _openMeshPairingDialog(initialTabIndex: 0),
                        ),
                  icon: const Icon(Icons.qr_code_2),
                  label: Text(s.shareThisDeviceTab),
                ),
              ],
            ),
            if (needsMediaAccess) ...[
              const SizedBox(height: 16),
              TextButton.icon(
                onPressed: () => unawaited(_openMediaAccessSettings()),
                icon: const Icon(Icons.music_note_outlined),
                label: Text(
                  '${s.mediaAccessTitle} · ${s.grantMediaAccessAction}',
                ),
              ),
            ],
            if (needsNotificationPermission) ...[
              const SizedBox(height: 16),
              TextButton.icon(
                onPressed: () {
                  unawaited(
                    _bridge.requestPermission().then(
                      (_) => _refreshNotificationStatus(),
                    ),
                  );
                },
                icon: const Icon(Icons.notifications_active_outlined),
                label: Text(s.grantNotificationPermission),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
