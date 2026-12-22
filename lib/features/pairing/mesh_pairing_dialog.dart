import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/discovery/mdns_service.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/network/zync_mesh_node.dart';
import '../../core/protocol/zync_protocol.dart';
import '../../core/security/pairing_payload.dart';
import '../../core/security/tls_identity.dart';
import 'qr_scanner_screen.dart';

/// Reusable two-tab mesh pairing view shared by Desktop and Android.
///
/// Tab 0 shows this device's QR code and 6-digit pairing code.
/// Tab 1 pairs outbound via QR camera scan (Android), mDNS discovery, or manual IP.
class MeshPairingView extends StatefulWidget {
  /// Creates a mesh pairing view bound to [meshNode].
  const MeshPairingView({
    super.key,
    required this.meshNode,
    required this.availableAddresses,
    required this.onPaired,
    this.initialTabIndex = 0,
    this.strings = AppStrings.current,
    this.onBusyChanged,
  });

  /// Running mesh node handling both inbound and outbound pairing.
  final ZyncMeshNode meshNode;

  /// Local IPv4 addresses available for the outbound QR payload.
  final List<String> availableAddresses;

  /// Called once pairing succeeds (either inbound or outbound).
  final VoidCallback onPaired;

  /// Optional callback notifying parent containers when an async pairing op runs.
  final ValueChanged<bool>? onBusyChanged;

  /// Initial tab (`0` = Show my QR, `1` = Pair with device).
  final int initialTabIndex;

  /// Centralized UI copy.
  final AppStrings strings;

  @override
  State<MeshPairingView> createState() => _MeshPairingViewState();
}

class _MeshPairingViewState extends State<MeshPairingView> {
  final TextEditingController _hostController = TextEditingController(
    text: '127.0.0.1',
  );
  final TextEditingController _portController = TextEditingController(
    text: '$defaultZyncPort',
  );
  final TextEditingController _codeController = TextEditingController();

  late final List<String> _addressOptions;
  late String _selectedHost;
  late PairingSession _session;
  late int _initialPeerCount;

  StreamSubscription<List<MeshPeerState>>? _peersSub;
  StreamSubscription<List<DiscoveredHost>>? _hostsSub;
  Timer? _countdownTimer;

  List<DiscoveredHost> _discoveredHosts = const <DiscoveredHost>[];
  String? _probedFingerprint;
  String? _selectedFingerprintPrefix;
  String? _errorText;
  bool _busy = false;
  bool _scanningQr = false;
  bool _completedPairing = false;

  void _setBusy(bool value) {
    _busy = value;
    widget.onBusyChanged?.call(value);
  }

  void _completePairing() {
    if (_completedPairing || !mounted) {
      return;
    }
    _completedPairing = true;
    widget.onPaired();
  }

  @override
  void initState() {
    super.initState();
    _addressOptions = <String>[
      ...widget.availableAddresses,
      if (!widget.availableAddresses.contains('127.0.0.1')) '127.0.0.1',
    ];
    _selectedHost = _addressOptions.first;
    _initialPeerCount = widget.meshNode.peers.length;
    _session = widget.meshNode.startPairingSession();

    _discoveredHosts = _filterUnpairedHosts(widget.meshNode.discoveredHosts);
    if (_discoveredHosts.isNotEmpty) {
      _applyDiscoveredHost(_discoveredHosts.first);
    }

    _peersSub = widget.meshNode.peersStream.listen((peers) {
      if (!mounted) {
        return;
      }
      final filtered = _filterUnpairedHosts(widget.meshNode.discoveredHosts);
      if (filtered.length != _discoveredHosts.length) {
        setState(() {
          _discoveredHosts = filtered;
        });
      }
      if (_completedPairing || _busy || _scanningQr) {
        return;
      }
      if (peers.length > _initialPeerCount &&
          widget.meshNode.activePairingSession == null) {
        _completePairing();
      }
    });

    _hostsSub = widget.meshNode.discoveredHostsStream.listen((hosts) {
      if (!mounted) {
        return;
      }
      setState(() {
        _discoveredHosts = _filterUnpairedHosts(hosts);
      });
    });

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) {
        return;
      }
      if (_session.isExpiredAt(DateTime.now().toUtc())) {
        setState(() {
          _session = widget.meshNode.startPairingSession();
        });
      } else {
        setState(() {});
      }
    });
  }

  PairingPayload _buildLocalPayload() {
    final alternateHosts = _addressOptions
        .where((ip) => ip != _selectedHost && ip != '127.0.0.1')
        .toList(growable: false);
    return PairingPayload(
      host: _selectedHost,
      port: widget.meshNode.boundPort ?? defaultZyncPort,
      code: _session.code,
      fingerprintSha256: widget.meshNode.tlsIdentity.fingerprintSha256,
      serverId: widget.meshNode.localIdentity.deviceId,
      serverName: widget.meshNode.localIdentity.deviceName,
      alternateHosts: alternateHosts,
    );
  }

  List<DiscoveredHost> _filterUnpairedHosts(List<DiscoveredHost> hosts) {
    final pairedIds = widget.meshNode.peers
        .where((p) => p.status != PeerConnectionStatus.revoked)
        .map((p) => p.peer.deviceId)
        .toSet();
    return hosts
        .where((h) => !pairedIds.contains(h.serverId))
        .toList(growable: false);
  }

  void _applyDiscoveredHost(DiscoveredHost host) {
    _hostController.text = host.host;
    _portController.text = '${host.port}';
    _selectedFingerprintPrefix = host.fingerprintPrefix;
    _probedFingerprint = null;
  }

  Future<void> _scanQrCode() async {
    _scanningQr = true;
    final String? raw;
    try {
      raw = await Navigator.of(context).push<String>(
        MaterialPageRoute<String>(
          builder: (_) => QrScannerScreen(strings: widget.strings),
        ),
      );
    } finally {
      _scanningQr = false;
    }
    if (raw == null || !mounted) {
      return;
    }
    await _pairFromUri(raw);
  }

  Future<void> _pairFromUri(String rawUri) async {
    setState(() {
      _setBusy(true);
      _errorText = null;
    });
    try {
      final payload = PairingPayload.parse(rawUri);
      await widget.meshNode.pairWithPeer(
        host: payload.host,
        port: payload.port,
        pairingCode: payload.code,
        expectedFingerprintSha256: payload.fingerprintSha256,
        fallbackHosts: payload.alternateHosts,
        expectedServerId: payload.serverId,
      );
      _completePairing();
    } catch (error) {
      if (mounted) {
        setState(() {
          _errorText = '$error';
          _setBusy(false);
        });
      }
    }
  }

  Future<void> _probeManualEndpoint() async {
    final host = _hostController.text.trim();
    final port = int.tryParse(_portController.text.trim()) ?? defaultZyncPort;
    final code = _codeController.text.replaceAll(RegExp(r'\s+'), '');

    if (host.isEmpty || !RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() {
        _errorText = 'Enter a valid host and 6-digit pairing code.';
      });
      return;
    }

    setState(() {
      _setBusy(true);
      _errorText = null;
      _probedFingerprint = null;
    });

    try {
      final fp = await ZyncMeshNode.probePeerFingerprint(host, port);
      if (!mounted) {
        return;
      }
      if (_selectedFingerprintPrefix != null &&
          _selectedFingerprintPrefix!.isNotEmpty &&
          !fp.startsWith(_selectedFingerprintPrefix!.toLowerCase())) {
        setState(() {
          _errorText = 'Certificate fingerprint does not match mDNS record.';
          _setBusy(false);
        });
        return;
      }
      setState(() {
        _probedFingerprint = fp;
        _setBusy(false);
      });
    } catch (error) {
      if (mounted) {
        final hint = error is SocketException
            ? '\nCheck the IP/port, firewall on port $port, or scan this device\'s QR from the other side.'
            : '';
        setState(() {
          _errorText = 'Probe failed: $error$hint';
          _setBusy(false);
        });
      }
    }
  }

  Future<void> _confirmManualPair() async {
    final fingerprint = _probedFingerprint;
    if (fingerprint == null) {
      return;
    }
    final host = _hostController.text.trim();
    final port = int.tryParse(_portController.text.trim()) ?? defaultZyncPort;
    final code = _codeController.text.replaceAll(RegExp(r'\s+'), '');

    setState(() {
      _setBusy(true);
      _errorText = null;
    });

    try {
      await widget.meshNode.pairWithPeer(
        host: host,
        port: port,
        pairingCode: code,
        expectedFingerprintSha256: fingerprint,
      );
      _completePairing();
    } catch (error) {
      if (mounted) {
        setState(() {
          _errorText = '$error';
          _setBusy(false);
        });
      }
    }
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    unawaited(_peersSub?.cancel());
    unawaited(_hostsSub?.cancel());
    _hostController.dispose();
    _portController.dispose();
    _codeController.dispose();
    if (!_completedPairing) {
      widget.meshNode.cancelPairingSession();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final theme = Theme.of(context);

    return DefaultTabController(
      length: 2,
      initialIndex: widget.initialTabIndex.clamp(0, 1),
      child: Column(
        children: [
          TabBar(
            tabs: [
              Tab(text: s.shareThisDeviceTab),
              Tab(text: s.pairWithDeviceTab),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: TabBarView(
              children: [_buildShareTab(s, theme), _buildPairTab(s, theme)],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildShareTab(AppStrings s, ThemeData theme) {
    final remaining = _session.expiresAtUtc.difference(DateTime.now().toUtc());
    final remainingSeconds = remaining.inSeconds < 0 ? 0 : remaining.inSeconds;
    final formattedCode =
        '${_session.code.substring(0, 3)} ${_session.code.substring(3)}';
    final shortFp = formatFingerprintShort(
      widget.meshNode.tlsIdentity.fingerprintSha256,
    );

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            s.shareDeviceInstruction,
            style: theme.textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 10),
          if (_addressOptions.length > 1) ...[
            DropdownButtonFormField<String>(
              initialValue: _selectedHost,
              decoration: InputDecoration(
                labelText: s.pairHostAddressLabel,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              items: _addressOptions
                  .map(
                    (ip) =>
                        DropdownMenuItem<String>(value: ip, child: Text(ip)),
                  )
                  .toList(growable: false),
              onChanged: (value) {
                if (value != null) {
                  setState(() {
                    _selectedHost = value;
                  });
                }
              },
            ),
            const SizedBox(height: 10),
          ],
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
            ),
            child: QrImageView(
              data: _buildLocalPayload().toQrString(),
              version: QrVersions.auto,
              size: 170,
            ),
          ),
          const SizedBox(height: 8),
          Text(s.pairingCodeLabel, style: theme.textTheme.labelMedium),
          SelectableText(
            formattedCode,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
              letterSpacing: 3,
            ),
          ),
          Text(
            '${s.pairingExpiresIn} ${remainingSeconds ~/ 60}:'
            '${(remainingSeconds % 60).toString().padLeft(2, '0')}',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 2),
          Text(
            '$_selectedHost:${widget.meshNode.boundPort ?? defaultZyncPort}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${s.certFingerprintLabel}: $shortFp',
            style: theme.textTheme.labelSmall,
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () {
              setState(() {
                _session = widget.meshNode.startPairingSession();
              });
            },
            child: Text(s.regenerateCodeAction),
          ),
        ],
      ),
    );
  }

  Widget _buildPairTab(AppStrings s, ThemeData theme) {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (Platform.isAndroid) ...[
            FilledButton.icon(
              onPressed: _busy ? null : () => unawaited(_scanQrCode()),
              icon: const Icon(Icons.qr_code_scanner),
              label: Text(s.scanQrAction),
            ),
            const SizedBox(height: 12),
          ],
          Text(s.discoveredHostsTitle, style: theme.textTheme.labelLarge),
          const SizedBox(height: 6),
          if (_discoveredHosts.isEmpty)
            Text(s.noHostsDiscovered, style: theme.textTheme.bodySmall)
          else
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: _discoveredHosts
                  .map(
                    (host) => ActionChip(
                      avatar: const Icon(Icons.devices, size: 16),
                      label: Text('${host.serverName} (${host.host})'),
                      onPressed: _busy
                          ? null
                          : () {
                              setState(() {
                                _applyDiscoveredHost(host);
                              });
                            },
                    ),
                  )
                  .toList(growable: false),
            ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _hostController,
                  enabled: !_busy,
                  onChanged: (_) {
                    _probedFingerprint = null;
                    _selectedFingerprintPrefix = null;
                  },
                  decoration: InputDecoration(
                    labelText: s.hostIpLabel,
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 1,
                child: TextField(
                  controller: _portController,
                  enabled: !_busy,
                  onChanged: (_) {
                    _probedFingerprint = null;
                    _selectedFingerprintPrefix = null;
                  },
                  decoration: InputDecoration(
                    labelText: s.portLabel,
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  keyboardType: TextInputType.number,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _codeController,
            enabled: !_busy,
            decoration: InputDecoration(
              labelText: s.enterPairingCodeLabel,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 8),
          if (_probedFingerprint != null)
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.confirmFingerprintTitle,
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    s.confirmFingerprintBody,
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    formatFingerprintShort(_probedFingerprint!),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: _busy
                        ? null
                        : () => unawaited(_confirmManualPair()),
                    child: Text(s.trustAndPairAction),
                  ),
                ],
              ),
            )
          else
            FilledButton.tonal(
              onPressed: _busy ? null : () => unawaited(_probeManualEndpoint()),
              child: Text(s.verifyAndPairAction),
            ),
          if (_errorText != null) ...[
            const SizedBox(height: 8),
            Text(
              _errorText!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Modal dialog wrapper around [MeshPairingView] used on Android.
class MeshPairingDialog extends StatefulWidget {
  /// Creates the mesh pairing dialog bound to [meshNode].
  const MeshPairingDialog({
    super.key,
    required this.meshNode,
    required this.availableAddresses,
    this.initialTabIndex = 0,
    this.strings = AppStrings.current,
  });

  /// Running mesh node handling both inbound and outbound pairing.
  final ZyncMeshNode meshNode;

  /// Local IPv4 addresses available for the outbound QR payload.
  final List<String> availableAddresses;

  /// Initial tab (`0` = Show my QR, `1` = Pair with device).
  final int initialTabIndex;

  /// Centralized UI copy.
  final AppStrings strings;

  @override
  State<MeshPairingDialog> createState() => _MeshPairingDialogState();
}

class _MeshPairingDialogState extends State<MeshPairingDialog> {
  bool _busy = false;
  bool _popped = false;

  void _closeDialog(bool paired) {
    if (_popped || !mounted) {
      return;
    }
    _popped = true;
    Navigator.of(context).pop(paired);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    return AlertDialog(
      title: Text(s.addDeviceAction),
      content: SizedBox(
        width: 360,
        height: 430,
        child: MeshPairingView(
          meshNode: widget.meshNode,
          availableAddresses: widget.availableAddresses,
          initialTabIndex: widget.initialTabIndex,
          strings: s,
          onBusyChanged: (busy) {
            if (mounted) {
              setState(() {
                _busy = busy;
              });
            }
          },
          onPaired: () => _closeDialog(true),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => _closeDialog(false),
          child: Text(s.closeAction),
        ),
      ],
    );
  }
}
