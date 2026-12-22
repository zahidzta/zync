import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/discovery/mdns_service.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/media/media_controller.dart';
import '../../core/media/media_models.dart';
import '../../core/network/zync_mesh_node.dart';
import '../../core/protocol/zync_protocol.dart';
import '../../core/security/tls_identity.dart';
import '../../core/storage/zync_storage.dart';
import '../../platform/desktop/desktop_shell_controller.dart';
import '../desktop/desktop_media_card.dart';
import '../pairing/mesh_pairing_dialog.dart';
import '../prototype/carousel_state.dart';

enum _DesktopPanel { media, pairing, settings }

/// Stage 3 compact desktop window wired to full-mesh [ZyncMeshNode].
class WindowsHostScreen extends StatefulWidget {
  /// Creates the Windows host screen backed by [mediaController].
  const WindowsHostScreen({
    super.key,
    required this.mediaController,
    this.strings = AppStrings.current,
    this.storage,
    this.mdnsService,
    this.desktopShell,
    this.meshNode,
    this.autoStartServices = true,
  });

  /// Platform or test [MediaController] providing local Windows media state.
  final MediaController mediaController;

  /// Centralized UI copy.
  final AppStrings strings;

  /// Optional storage override for tests.
  final ZyncStorage? storage;

  /// Optional mDNS service override for tests.
  final MdnsService? mdnsService;

  /// Optional desktop shell override for tests.
  final DesktopShellController? desktopShell;

  /// Optional [ZyncMeshNode] override for tests.
  final ZyncMeshNode? meshNode;

  /// Whether `wss://`, mDNS, and tray services auto-start on mount.
  final bool autoStartServices;

  @override
  State<WindowsHostScreen> createState() => _WindowsHostScreenState();
}

class _WindowsHostScreenState extends State<WindowsHostScreen> {
  late final ZyncStorage _storage;
  late final MdnsService _mdnsService;
  late final DesktopShellController _desktopShell;
  late final bool _ownsMdns;
  late final bool _ownsDesktopShell;
  late final bool _ownsMeshNode;

  ZyncMeshNode? _meshNode;
  TlsIdentity? _tlsIdentity;
  DeviceIdentity? _localIdentity;

  StreamSubscription<MediaState>? _mediaSub;
  StreamSubscription<List<MeshPeerState>>? _peersSub;
  StreamSubscription<String>? _logSub;
  Timer? _progressTicker;

  MediaState _mediaState = const MediaState.empty();
  List<String> _localIps = const <String>[];
  List<MeshPeerState> _meshPeers = const <MeshPeerState>[];
  final List<String> _logs = <String>[];

  DesktopViewMode _viewMode = DesktopViewMode.carousel;
  _DesktopPanel _activePanel = _DesktopPanel.media;
  bool _launchAtStartupEnabled = false;
  bool _initializing = true;
  bool _disposed = false;
  late DeviceCarouselState _carousel;

  @override
  void initState() {
    super.initState();
    _storage = widget.storage ?? ZyncStorage();
    _ownsMdns = widget.mdnsService == null;
    _mdnsService = widget.mdnsService ?? BonsoirMdnsService();
    _ownsDesktopShell = widget.desktopShell == null;
    _desktopShell =
        widget.desktopShell ??
        (widget.autoStartServices
            ? DesktopTrayWindowController(strings: widget.strings)
            : NoOpDesktopShellController());
    _ownsMeshNode = widget.meshNode == null;

    _mediaState = widget.mediaController.currentState;
    _carousel = DeviceCarouselState(devices: _buildDevices());

    _mediaSub = widget.mediaController.stateStream.listen((state) {
      if (!mounted) {
        return;
      }
      setState(() {
        _mediaState = state;
        _rebuildCarousel();
      });
    });

    _progressTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _activePanel != _DesktopPanel.media) {
        return;
      }
      final anyPlaying = _carousel.devices.any(
        (d) => d.state.status == PlaybackStatus.playing,
      );
      if (anyPlaying) {
        setState(() {});
      }
    });

    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    try {
      await _desktopShell.initialize(
        onAddDeviceRequested: () {
          if (mounted) {
            unawaited(_openPanel(_DesktopPanel.pairing));
          }
        },
        onQuitRequested: _shutdownMeshServices,
      );

      final fallbackName = Platform.isLinux
          ? widget.strings.linuxHostFallbackName
          : widget.strings.windowsHostFallbackName;
      final hostName = Platform.localHostname.isNotEmpty
          ? Platform.localHostname
          : fallbackName;
      final dir = await _storage.resolveDirectory();
      final identity = await _storage.loadOrCreateIdentity(
        defaultName: hostName,
      );
      final tlsIdentity = await const TlsIdentityManager().loadOrCreate(
        dir,
        commonName: identity.deviceName,
      );
      final ips = await ZyncMeshNode.listLocalIpv4Addresses();
      final startupEnabled = await _desktopShell.isLaunchAtStartupEnabled();

      if (_disposed) {
        return;
      }

      final node =
          widget.meshNode ??
          ZyncMeshNode(
            mediaController: widget.mediaController,
            tlsIdentity: tlsIdentity,
            storage: _storage,
            localIdentity: identity,
            localPlatform: Platform.operatingSystem,
            mdnsService: _mdnsService,
          );

      _peersSub = node.peersStream.listen((peers) {
        if (!mounted) {
          return;
        }
        setState(() {
          _meshPeers = peers;
          _rebuildCarousel();
        });
      });
      _logSub = node.logStream.listen(_appendLog);

      final savedPeers = await _storage.loadPairedPeers();
      if (_disposed) {
        if (_ownsMeshNode) {
          await node.dispose();
        }
        return;
      }

      setState(() {
        _localIdentity = node.localIdentity;
        _tlsIdentity = node.tlsIdentity;
        _meshNode = node;
        _localIps = ips;
        _meshPeers = node.peers.isNotEmpty
            ? node.peers
            : savedPeers
                  .map(
                    (record) => MeshPeerState(
                      peer: record,
                      status: PeerConnectionStatus.offline,
                    ),
                  )
                  .toList(growable: false);
        _viewMode = identity.preferredDesktopView;
        _launchAtStartupEnabled = startupEnabled;
        _initializing = false;
        _rebuildCarousel();
      });

      await _syncCompactWindowSize();

      if (widget.autoStartServices) {
        await _startMeshNode();
      }
    } catch (error) {
      _appendLog('Initialization failed: $error');
      if (mounted) {
        setState(() {
          _initializing = false;
        });
      }
    }
  }

  List<RemoteDeviceMedia> _buildDevices() {
    final localId = _localIdentity?.deviceId ?? 'local-windows';
    final localName =
        _localIdentity?.deviceName ?? widget.strings.windowsHostFallbackName;
    final localDevice = RemoteDeviceMedia(
      deviceId: localId,
      deviceName: localName,
      state: _mediaState,
    );

    final remotePeers = <RemoteDeviceMedia>[];
    for (final peerState in _meshPeers) {
      if (peerState.status == PeerConnectionStatus.connected &&
          peerState.media != null) {
        remotePeers.add(peerState.media!);
      }
    }

    return <RemoteDeviceMedia>[localDevice, ...remotePeers];
  }

  void _rebuildCarousel() {
    _carousel = _carousel.withDevices(_buildDevices());
  }

  Future<void> _startMeshNode() async {
    final node = _meshNode;
    if (node == null) {
      return;
    }
    try {
      await node.start(port: defaultZyncPort);
      if (mounted) {
        setState(() {});
      }
    } catch (error) {
      _appendLog('Failed to start mesh node: $error');
    }
  }

  Future<void> _shutdownMeshServices() async {
    await _meshNode?.stop();
  }

  Future<void> _toggleMeshNode() async {
    final node = _meshNode;
    if (node == null) {
      return;
    }
    if (node.isRunning) {
      await node.stop();
    } else {
      await _startMeshNode();
    }
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _toggleViewMode() async {
    final nextMode = _viewMode == DesktopViewMode.carousel
        ? DesktopViewMode.list
        : DesktopViewMode.carousel;
    setState(() {
      _viewMode = nextMode;
      _activePanel = _DesktopPanel.media;
    });
    final identity = _localIdentity;
    if (identity != null) {
      final updated = identity.copyWith(preferredDesktopView: nextMode);
      _localIdentity = updated;
      await _storage.saveIdentity(updated);
    }
    await _syncCompactWindowSize();
  }

  Future<void> _openPanel(_DesktopPanel panel) async {
    final node = _meshNode;
    if (panel == _DesktopPanel.pairing && node != null) {
      if (!node.isRunning && widget.autoStartServices) {
        await _startMeshNode();
      }
      final ips = await ZyncMeshNode.listLocalIpv4Addresses();
      if (mounted) {
        _localIps = ips;
      }
    }

    if (!mounted) {
      return;
    }
    setState(() {
      _activePanel = panel;
    });
    await _syncCompactWindowSize();
  }

  Future<void> _syncCompactWindowSize() async {
    switch (_activePanel) {
      case _DesktopPanel.media:
        if (_viewMode == DesktopViewMode.carousel) {
          await _desktopShell.setCompactSize(width: 390, height: 285);
        } else {
          await _desktopShell.setCompactSize(width: 390, height: 390);
        }
      case _DesktopPanel.pairing:
        await _desktopShell.setCompactSize(width: 410, height: 520);
      case _DesktopPanel.settings:
        await _desktopShell.setCompactSize(width: 410, height: 490);
    }
  }

  Future<void> _dispatchDeviceAction(
    RemoteDeviceMedia device,
    RemoteMediaAction action, {
    Duration? seekPosition,
  }) async {
    final node = _meshNode;
    if (node != null) {
      await node.sendCommand(device.deviceId, action, position: seekPosition);
      return;
    }

    switch (action) {
      case RemoteMediaAction.play:
        await widget.mediaController.play();
      case RemoteMediaAction.pause:
        await widget.mediaController.pause();
      case RemoteMediaAction.togglePlayPause:
        if (_mediaState.status == PlaybackStatus.playing) {
          await widget.mediaController.pause();
        } else {
          await widget.mediaController.play();
        }
      case RemoteMediaAction.next:
        await widget.mediaController.next();
      case RemoteMediaAction.previous:
        await widget.mediaController.previous();
      case RemoteMediaAction.seek:
        if (seekPosition != null) {
          await widget.mediaController.seek(seekPosition);
        }
      case RemoteMediaAction.volumeUp:
        await widget.mediaController.volumeUp();
      case RemoteMediaAction.volumeDown:
        await widget.mediaController.volumeDown();
    }
  }

  void _appendLog(String entry) {
    if (!mounted) {
      return;
    }
    setState(() {
      _logs.insert(0, entry);
      if (_logs.length > 8) {
        _logs.removeRange(8, _logs.length);
      }
    });
  }

  Future<void> _confirmLeaveNetwork() async {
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
    await _meshNode?.leaveMesh();
    if (!mounted) {
      return;
    }
    if (_activePanel == _DesktopPanel.settings) {
      unawaited(_openPanel(_DesktopPanel.media));
    }
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(s.leftNetworkMessage)));
  }

  String _peerStatusLabel(PeerConnectionStatus status, AppStrings s) {
    switch (status) {
      case PeerConnectionStatus.connected:
        return s.onlineBadge;
      case PeerConnectionStatus.connecting:
        return s.statusConnecting;
      case PeerConnectionStatus.reconnecting:
        return s.statusReconnecting;
      case PeerConnectionStatus.offline:
        return s.offlineBadge;
      case PeerConnectionStatus.revoked:
        return s.statusRevoked;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _progressTicker?.cancel();
    unawaited(_mediaSub?.cancel());
    unawaited(_peersSub?.cancel());
    unawaited(_logSub?.cancel());
    if (_ownsMeshNode) {
      final node = _meshNode;
      if (node != null) {
        unawaited(node.dispose());
      }
    }
    if (_ownsMdns) {
      unawaited(_mdnsService.dispose());
    }
    if (_ownsDesktopShell) {
      unawaited(_desktopShell.dispose());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final theme = Theme.of(context);
    final isRunning = _meshNode?.isRunning ?? false;
    final onlineCount = _meshPeers
        .where((p) => p.status == PeerConnectionStatus.connected)
        .length;

    return Scaffold(
      body: Column(
        children: [
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              border: Border(
                bottom: BorderSide(color: theme.colorScheme.outlineVariant),
              ),
            ),
            child: Row(
              children: [
                if (_activePanel != _DesktopPanel.media)
                  IconButton(
                    tooltip: s.backTooltip,
                    visualDensity: VisualDensity.compact,
                    onPressed: () => unawaited(_openPanel(_DesktopPanel.media)),
                    icon: const Icon(Icons.arrow_back, size: 18),
                  )
                else
                  Icon(
                    isRunning ? Icons.lock : Icons.lock_open,
                    size: 16,
                    color: isRunning
                        ? theme.colorScheme.primary
                        : theme.colorScheme.error,
                  ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _activePanel == _DesktopPanel.settings
                        ? s.settingsTitle
                        : _activePanel == _DesktopPanel.pairing
                        ? s.addDeviceAction
                        : '${s.appTitle} · $onlineCount ${s.clientsConnectedSuffix}',
                    style: theme.textTheme.labelLarge,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  tooltip: _viewMode == DesktopViewMode.carousel
                      ? s.listViewTooltip
                      : s.carouselViewTooltip,
                  visualDensity: VisualDensity.compact,
                  onPressed: () => unawaited(_toggleViewMode()),
                  icon: Icon(
                    _viewMode == DesktopViewMode.carousel
                        ? Icons.view_agenda_outlined
                        : Icons.view_carousel_outlined,
                    size: 18,
                  ),
                ),
                if (_meshPeers.isNotEmpty)
                  IconButton(
                    tooltip: s.leaveNetworkAction,
                    visualDensity: VisualDensity.compact,
                    onPressed: _initializing
                        ? null
                        : () => unawaited(_confirmLeaveNetwork()),
                    icon: Icon(
                      Icons.logout,
                      size: 18,
                      color: theme.colorScheme.error,
                    ),
                  ),
                IconButton(
                  tooltip: s.addDeviceAction,
                  visualDensity: VisualDensity.compact,
                  onPressed: _initializing
                      ? null
                      : () => unawaited(_openPanel(_DesktopPanel.pairing)),
                  icon: const Icon(Icons.qr_code_2, size: 18),
                ),
                IconButton(
                  tooltip: s.settingsTitle,
                  visualDensity: VisualDensity.compact,
                  onPressed: _initializing
                      ? null
                      : () => unawaited(_openPanel(_DesktopPanel.settings)),
                  icon: const Icon(Icons.settings_outlined, size: 18),
                ),
                if (_activePanel == _DesktopPanel.media)
                  IconButton(
                    tooltip: s.hideToTrayTooltip,
                    visualDensity: VisualDensity.compact,
                    onPressed: () => unawaited(_desktopShell.hideToTray()),
                    icon: const Icon(Icons.minimize, size: 18),
                  ),
              ],
            ),
          ),
          Expanded(
            child: switch (_activePanel) {
              _DesktopPanel.media => _buildMediaBody(s),
              _DesktopPanel.pairing => _buildPairingPanel(s, theme),
              _DesktopPanel.settings => _buildSettingsPanel(s, theme),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildMediaBody(AppStrings s) {
    if (_viewMode == DesktopViewMode.carousel) {
      final active = _carousel.activeDevice;
      if (active == null) {
        return Center(child: Text(s.noDevicesConnected));
      }
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: DesktopMediaCard(
            device: active,
            strings: s,
            showDeviceArrows: _carousel.showArrows,
            onPreviousDevice: () {
              setState(() {
                _carousel = _carousel.selectPrevious();
              });
            },
            onNextDevice: () {
              setState(() {
                _carousel = _carousel.selectNext();
              });
            },
            onPreviousTrack: () => unawaited(
              _dispatchDeviceAction(active, RemoteMediaAction.previous),
            ),
            onTogglePlayPause: () => unawaited(
              _dispatchDeviceAction(active, RemoteMediaAction.togglePlayPause),
            ),
            onNextTrack: () => unawaited(
              _dispatchDeviceAction(active, RemoteMediaAction.next),
            ),
            onSeek: (pos) => unawaited(
              _dispatchDeviceAction(
                active,
                RemoteMediaAction.seek,
                seekPosition: pos,
              ),
            ),
            onVolumeDown: () => unawaited(
              _dispatchDeviceAction(active, RemoteMediaAction.volumeDown),
            ),
            onVolumeUp: () => unawaited(
              _dispatchDeviceAction(active, RemoteMediaAction.volumeUp),
            ),
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(10),
      itemCount: _carousel.devices.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final device = _carousel.devices[index];
        return DesktopMediaCard(
          device: device,
          strings: s,
          onPreviousTrack: () => unawaited(
            _dispatchDeviceAction(device, RemoteMediaAction.previous),
          ),
          onTogglePlayPause: () => unawaited(
            _dispatchDeviceAction(device, RemoteMediaAction.togglePlayPause),
          ),
          onNextTrack: () =>
              unawaited(_dispatchDeviceAction(device, RemoteMediaAction.next)),
          onSeek: (pos) => unawaited(
            _dispatchDeviceAction(
              device,
              RemoteMediaAction.seek,
              seekPosition: pos,
            ),
          ),
          onVolumeDown: () => unawaited(
            _dispatchDeviceAction(device, RemoteMediaAction.volumeDown),
          ),
          onVolumeUp: () => unawaited(
            _dispatchDeviceAction(device, RemoteMediaAction.volumeUp),
          ),
        );
      },
    );
  }

  Widget _buildPairingPanel(AppStrings s, ThemeData theme) {
    final node = _meshNode;
    if (node == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
      child: MeshPairingView(
        meshNode: node,
        availableAddresses: _localIps,
        initialTabIndex: 0,
        strings: s,
        onPaired: () {
          if (!mounted) {
            return;
          }
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(s.pairSuccessMessage)));
          unawaited(_openPanel(_DesktopPanel.media));
        },
      ),
    );
  }

  Widget _buildSettingsPanel(AppStrings s, ThemeData theme) {
    final node = _meshNode;
    final isRunning = node?.isRunning ?? false;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(s.launchAtStartupLabel),
          subtitle: Text(s.launchAtStartupHint),
          value: _launchAtStartupEnabled,
          onChanged: (value) async {
            final ok = await _desktopShell.setLaunchAtStartup(value);
            if (!mounted) {
              return;
            }
            setState(() {
              _launchAtStartupEnabled = ok ? value : _launchAtStartupEnabled;
            });
          },
        ),
        const Divider(),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isRunning ? s.meshActiveLabel : s.meshStoppedLabel,
                    style: theme.textTheme.titleSmall,
                  ),
                  Text(
                    '${s.listeningOnPort}: ${node?.boundPort ?? defaultZyncPort}',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            FilledButton.tonal(
              onPressed: () => unawaited(_toggleMeshNode()),
              child: Text(isRunning ? s.stopServer : s.startServer),
            ),
          ],
        ),
        if (_tlsIdentity != null) ...[
          const SizedBox(height: 6),
          Text(
            '${s.certFingerprintLabel}: '
            '${formatFingerprintShort(_tlsIdentity!.fingerprintSha256)}',
            style: theme.textTheme.bodySmall,
          ),
        ],
        const SizedBox(height: 4),
        Text(
          '${s.localIpAddressesLabel}: '
          '${_localIps.isEmpty ? s.noLocalIpFound : _localIps.join(', ')}',
          style: theme.textTheme.bodySmall,
        ),
        const Divider(height: 24),
        Text(s.pairedDevicesTitle, style: theme.textTheme.titleSmall),
        const SizedBox(height: 6),
        if (_meshPeers.isEmpty)
          Text(s.noPairedPeersMessage, style: theme.textTheme.bodySmall)
        else
          for (final peerState in _meshPeers)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(
                peerState.peer.platform == 'android'
                    ? Icons.smartphone
                    : Icons.computer,
              ),
              title: Text(peerState.peer.deviceName),
              subtitle: Text(
                '${peerState.peer.platform} · '
                '${_peerStatusLabel(peerState.status, s)}',
              ),
              trailing: OutlinedButton(
                onPressed: node == null
                    ? null
                    : () => unawaited(
                        peerState.status == PeerConnectionStatus.revoked
                            ? node.removePeer(peerState.peer.deviceId)
                            : node.revokePeer(peerState.peer.deviceId),
                      ),
                child: Text(
                  peerState.status == PeerConnectionStatus.revoked
                      ? s.removeAction
                      : s.revokeAction,
                ),
              ),
            ),
        if (_meshPeers.isNotEmpty) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: theme.colorScheme.error,
            ),
            onPressed: () => unawaited(_confirmLeaveNetwork()),
            icon: const Icon(Icons.logout, size: 18),
            label: Text(s.leaveNetworkAction),
          ),
        ],
        const Divider(height: 24),
        Text(s.activityLogTitle, style: theme.textTheme.titleSmall),
        const SizedBox(height: 6),
        if (_logs.isEmpty)
          Text(s.noEventsYet, style: theme.textTheme.bodySmall)
        else
          for (final entry in _logs)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(entry, style: theme.textTheme.bodySmall),
            ),
      ],
    );
  }
}
