import 'dart:async';
import 'dart:io';

import '../discovery/mdns_service.dart';
import '../media/media_controller.dart';
import '../media/media_models.dart';
import '../protocol/zync_protocol.dart';
import '../security/tls_identity.dart';
import '../storage/zync_storage.dart';

/// Connection status for a paired mesh peer.
enum PeerConnectionStatus {
  offline,
  connecting,
  connected,
  reconnecting,
  revoked,
}

/// Active time-limited one-time pairing session on this node.
class PairingSession {
  /// Creates a pairing session with [code] expiring at [expiresAtUtc].
  PairingSession({required this.code, required this.expiresAtUtc});

  /// Six-digit numeric pairing code.
  final String code;

  /// Expiration time in UTC.
  final DateTime expiresAtUtc;

  /// Count of failed pairing attempts recorded during this session.
  int failedAttempts = 0;

  /// Whether this session has expired at [nowUtc].
  bool isExpiredAt(DateTime nowUtc) => !nowUtc.isBefore(expiresAtUtc);
}

/// Live UI view of a paired mesh peer, combining metadata, link state, and media.
class MeshPeerState {
  /// Creates a mesh peer state snapshot.
  const MeshPeerState({required this.peer, required this.status, this.media});

  /// Persistent peer metadata and pinned certificate fingerprint.
  final PairedPeerRecord peer;

  /// Current `wss://` link status with this peer.
  final PeerConnectionStatus status;

  /// Latest media snapshot reported by this peer, if any.
  final RemoteDeviceMedia? media;
}

class _MeshConnection {
  _MeshConnection({
    required this.socket,
    required this.isOutbound,
    required this.generation,
    this.httpClient,
  });

  final WebSocket socket;
  final HttpClient? httpClient;
  final bool isOutbound;
  final int generation;

  StreamSubscription<dynamic>? subscription;
  bool authenticated = false;
  bool authenticatingOutbound = false;
  String? peerId;
  bool closedByDeduplication = false;
  Completer<PairResponseMessage>? pendingPairResponse;
  Completer<AuthResponseMessage>? pendingAuthResponse;
  final List<String> deferredPayloads = <String>[];
}

class _PendingIntroduction {
  _PendingIntroduction({
    required this.introId,
    required this.pairKey,
    required this.dialerId,
    required this.listenerId,
    required this.sharedSecret,
    required this.timeoutTimer,
  });

  final String introId;
  final String pairKey;
  final String dialerId;
  final String listenerId;
  final String sharedSecret;
  final Timer timeoutTimer;
}

class _PeerRuntime {
  _PeerRuntime({required this.record}) : status = PeerConnectionStatus.offline;

  PairedPeerRecord record;
  PeerConnectionStatus status;
  RemoteDeviceMedia? media;
  _MeshConnection? activeConnection;
  Timer? reconnectTimer;
  int backoffAttempt = 0;
  int introAuthGraceRetries = 0;
  List<String> alternateHosts = <String>[];
  Completer<bool>? inFlightDial;
}

/// Full-mesh TLS WebSocket (`wss://`) node acting as both server and client.
class ZyncMeshNode {
  /// Creates a mesh node backed by [this._mediaController], [tlsIdentity], and [storage].
  ZyncMeshNode({
    required this._mediaController,
    required this.tlsIdentity,
    required this.storage,
    required this.localIdentity,
    required this.localPlatform,
    MdnsService? mdnsService,
    this.connectTimeout = const Duration(seconds: 10),
    this.largerIdDialDelay = const Duration(milliseconds: 1200),
    this._backoffSchedule = const <Duration>[
      Duration(seconds: 1),
      Duration(seconds: 2),
      Duration(seconds: 4),
      Duration(seconds: 8),
      Duration(seconds: 10),
    ],
  }) : _ownsMdns = mdnsService == null,
       _mdnsService = mdnsService ?? NoOpMdnsService();

  final MediaController _mediaController;

  /// Persistent X.509 certificate identity for this node.
  final TlsIdentity tlsIdentity;

  /// Persistent JSON storage for paired peer records.
  final ZyncStorage storage;

  /// Local device identity (ID, display name, UI preferences).
  final DeviceIdentity localIdentity;

  /// Local OS tag (`android`, `windows`, `linux`).
  final String localPlatform;

  final bool _ownsMdns;
  final MdnsService _mdnsService;

  /// Timeout applied to TLS handshakes and pairing/auth responses.
  final Duration connectTimeout;

  /// Stagger delay applied when `localDeviceId > peerDeviceId` on startup.
  final Duration largerIdDialDelay;

  final List<Duration> _backoffSchedule;

  HttpServer? _httpServer;
  StreamSubscription<HttpRequest>? _requestSub;
  StreamSubscription<MediaState>? _localMediaSub;
  StreamSubscription<List<DiscoveredHost>>? _mdnsSub;

  final Set<_MeshConnection> _allConnections = <_MeshConnection>{};
  final Map<String, _PeerRuntime> _peerRuntimes = <String, _PeerRuntime>{};
  final Set<String> _revokedPeerIds = <String>{};
  final Set<String> _leftPeerIds = <String>{};
  final Map<String, _PendingIntroduction> _pendingIntroductions =
      <String, _PendingIntroduction>{};
  final Set<String> _inFlightIntroPairs = <String>{};

  PairingSession? _activePairingSession;
  MediaState? _lastBroadcastState;
  int _nodeGeneration = 0;
  bool _disposed = false;

  final StreamController<List<MeshPeerState>> _peersController =
      StreamController<List<MeshPeerState>>.broadcast();
  final StreamController<List<DiscoveredHost>> _discoveredController =
      StreamController<List<DiscoveredHost>>.broadcast();
  final StreamController<PairingSession?> _pairingSessionController =
      StreamController<PairingSession?>.broadcast();
  final StreamController<String> _logController =
      StreamController<String>.broadcast();

  /// Whether the node's `wss://` server is currently running.
  bool get isRunning => _httpServer != null;

  /// Actual bound TCP port of this node's server, or `null` when stopped.
  int? get boundPort => _httpServer?.port;

  /// Snapshot of all paired mesh peers and their link states.
  List<MeshPeerState> get peers => List<MeshPeerState>.unmodifiable(
    _peerRuntimes.values.map(
      (runtime) => MeshPeerState(
        peer: runtime.record,
        status: runtime.status,
        media: runtime.media,
      ),
    ),
  );

  /// Discovered LAN Zync hosts excluding this node.
  List<DiscoveredHost> get discoveredHosts => List<DiscoveredHost>.unmodifiable(
    _mdnsService.discoveredHosts.where(
      (host) => host.serverId != localIdentity.deviceId,
    ),
  );

  /// Active pairing session if present and unexpired.
  PairingSession? get activePairingSession {
    final session = _activePairingSession;
    if (session != null && session.isExpiredAt(DateTime.now().toUtc())) {
      _activePairingSession = null;
      return null;
    }
    return session;
  }

  /// Broadcast stream of mesh peer snapshots.
  Stream<List<MeshPeerState>> get peersStream => _peersController.stream;

  /// Broadcast stream of discovered LAN peers excluding self.
  Stream<List<DiscoveredHost>> get discoveredHostsStream =>
      _discoveredController.stream;

  /// Broadcast stream of active pairing session updates.
  Stream<PairingSession?> get pairingSessionStream =>
      _pairingSessionController.stream;

  /// Broadcast stream of diagnostic mesh logs.
  Stream<String> get logStream => _logController.stream;

  /// Ranks local IPv4 candidates so physical Wi-Fi/LAN RFC1918 addresses come first.
  static List<String> rankLocalIpv4Candidates(
    List<({String interfaceName, String address})> candidates,
  ) {
    final scored = <({int tier, int index, String address})>[];
    for (var i = 0; i < candidates.length; i++) {
      final entry = candidates[i];
      final ip = entry.address.trim();
      if (ip.isEmpty || ip.startsWith('127.') || ip.startsWith('169.254.')) {
        continue;
      }
      final tier = _classifyIpv4Interface(entry.interfaceName, ip);
      scored.add((tier: tier, index: i, address: ip));
    }
    scored.sort((a, b) {
      final byTier = a.tier.compareTo(b.tier);
      return byTier != 0 ? byTier : a.index.compareTo(b.index);
    });
    final seen = <String>{};
    final result = <String>[];
    for (final item in scored) {
      if (seen.add(item.address)) {
        result.add(item.address);
      }
    }
    return result;
  }

  static int _classifyIpv4Interface(String interfaceName, String ip) {
    final name = interfaceName.toLowerCase();
    const deprioritizedPrefixes = <String>[
      'rmnet',
      'ccmni',
      'pdp',
      'wwan',
      'clat',
      'v4-rmnet',
      'tun',
      'tap',
      'ppp',
      'wg',
      'tailscale',
      'utun',
      'docker',
      'veth',
      'br-',
      'virbr',
      'vbox',
      'virtualbox',
      'host-only',
      'vmnet',
      'vethernet',
      'wsl',
      'hyper-v',
      'zerotier',
      'openvpn',
      'radmin',
      'bluetooth',
      'nordlynx',
      'proton',
      'hamachi',
      'wireguard',
      'dummy',
      'p2p',
    ];
    for (final prefix in deprioritizedPrefixes) {
      if (name.contains(prefix)) {
        return 3;
      }
    }

    final isPrivate = _isRfc1918Ipv4(ip);
    const physicalPrefixes = <String>[
      'wlan',
      'wi-fi',
      'wifi',
      'eth',
      'en',
      'ethernet',
      'lan',
      'swlan',
      'ap',
    ];
    final isPhysical = physicalPrefixes.any(
      (prefix) => name == prefix || name.startsWith(prefix),
    );
    if (isPhysical && isPrivate) {
      return 0;
    }
    if (isPrivate) {
      return 1;
    }
    return 2;
  }

  static bool _isRfc1918Ipv4(String ip) {
    final parts = ip.split('.');
    if (parts.length != 4) {
      return false;
    }
    final a = int.tryParse(parts[0]);
    final b = int.tryParse(parts[1]);
    if (a == null || b == null) {
      return false;
    }
    if (a == 10) {
      return true;
    }
    if (a == 192 && b == 168) {
      return true;
    }
    if (a == 172 && b >= 16 && b <= 31) {
      return true;
    }
    return false;
  }

  static String? _normalizeRemoteIp(String? raw) {
    if (raw == null) {
      return null;
    }
    var trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    if (trimmed.toLowerCase().startsWith('::ffff:')) {
      trimmed = trimmed.substring(7);
    }
    return trimmed.isEmpty ? null : trimmed;
  }

  static bool _isRoutableIpv4(String? ip) {
    if (ip == null || ip.isEmpty) {
      return false;
    }
    final parsed = InternetAddress.tryParse(ip);
    return parsed != null &&
        parsed.type == InternetAddressType.IPv4 &&
        !parsed.isLoopback &&
        !parsed.isLinkLocal;
  }

  static bool _isLoopbackHost(String host) {
    final normalized = host.trim().toLowerCase();
    if (normalized == 'localhost' ||
        normalized == '127.0.0.1' ||
        normalized == '::1' ||
        normalized == '[::1]') {
      return true;
    }
    final parsed = InternetAddress.tryParse(normalized);
    return parsed != null && parsed.isLoopback;
  }

  /// Lists non-loopback, non-link-local IPv4 addresses ranked for LAN pairing.
  static Future<List<String>> listLocalIpv4Addresses() async {
    final candidates = <({String interfaceName, String address})>[];
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLinkLocal: false,
      includeLoopback: false,
    );
    for (final iface in interfaces) {
      for (final addr in iface.addresses) {
        candidates.add((interfaceName: iface.name, address: addr.address));
      }
    }
    return rankLocalIpv4Candidates(candidates);
  }

  /// Inspects a peer's TLS certificate SHA-256 fingerprint without trusting it.
  static Future<String> probePeerFingerprint(
    String host,
    int port, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final socket = await SecureSocket.connect(
      host.trim(),
      port,
      timeout: timeout,
      onBadCertificate: (_) => true,
    );
    try {
      final cert = socket.peerCertificate;
      if (cert == null) {
        throw const HandshakeException(
          'Peer did not present a TLS certificate.',
        );
      }
      return sha256FingerprintFromDer(cert.der);
    } finally {
      socket.destroy();
    }
  }

  /// Starts the node's `wss://` server, mDNS services, and outbound peer links.
  Future<int> start({
    int port = defaultZyncPort,
    bool enableMdns = true,
  }) async {
    if (_disposed) {
      throw StateError('ZyncMeshNode has been disposed.');
    }
    if (_httpServer != null) {
      return _httpServer!.port;
    }

    _nodeGeneration++;
    final generation = _nodeGeneration;

    await _loadSavedPeersIntoRuntimes();

    final server = await _bindSecureWithRetry(port);
    _httpServer = server;
    _lastBroadcastState = _mediaController.currentState;

    _localMediaSub = _mediaController.stateStream.listen(_handleLocalMedia);
    _requestSub = server.listen(
      (request) => unawaited(_handleHttpRequest(request, generation)),
      onError: (Object error) => _emitLog('HTTPS server error: $error'),
    );

    _mdnsSub = _mdnsService.discoveredHostsStream.listen((hosts) {
      final filtered = hosts
          .where((host) => host.serverId != localIdentity.deviceId)
          .toList(growable: false);
      if (!_disposed) {
        _discoveredController.add(filtered);
      }
      unawaited(_handleDiscoveredHosts(filtered));
    });

    _emitLog('Mesh node listening on wss://:${server.port}.');

    if (enableMdns) {
      unawaited(
        _mdnsService.startBroadcast(
          serverId: localIdentity.deviceId,
          serverName: localIdentity.deviceName,
          port: server.port,
          fingerprintPrefix: tlsIdentity.fingerprintSha256.substring(0, 12),
        ),
      );
      unawaited(_mdnsService.startDiscovery());
    }

    _scheduleInitialOutboundDials(generation);
    return server.port;
  }

  Future<void> _loadSavedPeersIntoRuntimes() async {
    final saved = await storage.loadPairedPeers();
    final revoked = await storage.loadRevokedPeerIds();
    _revokedPeerIds
      ..clear()
      ..addAll(revoked);

    final savedById = <String, PairedPeerRecord>{
      for (final record in saved) record.deviceId: record,
    };

    for (final existingId in _peerRuntimes.keys.toList()) {
      if (!savedById.containsKey(existingId)) {
        final removed = _peerRuntimes.remove(existingId);
        removed?.reconnectTimer?.cancel();
      }
    }

    for (final record in saved) {
      final existing = _peerRuntimes[record.deviceId];
      if (existing != null) {
        existing.record = record;
      } else {
        _peerRuntimes[record.deviceId] = _PeerRuntime(record: record);
      }
    }
    _emitPeers();
  }

  Future<HttpServer> _bindSecureOnce(int port) async {
    try {
      return await HttpServer.bindSecure(
        InternetAddress.anyIPv6,
        port,
        tlsIdentity.toServerSecurityContext(),
        v6Only: false,
      );
    } on SocketException {
      return HttpServer.bindSecure(
        InternetAddress.anyIPv4,
        port,
        tlsIdentity.toServerSecurityContext(),
      );
    } on OSError {
      return HttpServer.bindSecure(
        InternetAddress.anyIPv4,
        port,
        tlsIdentity.toServerSecurityContext(),
      );
    }
  }

  Future<HttpServer> _bindSecureWithRetry(int port) async {
    const maxAttempts = 4;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        return await _bindSecureOnce(port);
      } on SocketException {
        if (port == 0) {
          rethrow;
        }
        if (attempt == maxAttempts) {
          _emitLog('Port $port unavailable; falling back to OS-assigned port.');
          return _bindSecureOnce(0);
        }
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
    }
    throw StateError('Unreachable bind retry state.');
  }

  void _scheduleInitialOutboundDials(int generation) {
    for (final runtime in _peerRuntimes.values) {
      if (runtime.record.lastHost == null ||
          runtime.status == PeerConnectionStatus.revoked ||
          runtime.activeConnection != null) {
        continue;
      }
      final peerId = runtime.record.deviceId;
      final localPreferred = localIdentity.deviceId.compareTo(peerId) < 0;
      if (localPreferred) {
        unawaited(_dialPeer(peerId));
      } else {
        runtime.reconnectTimer?.cancel();
        runtime.reconnectTimer = Timer(largerIdDialDelay, () {
          runtime.reconnectTimer = null;
          if (_disposed ||
              generation != _nodeGeneration ||
              runtime.activeConnection != null ||
              runtime.status == PeerConnectionStatus.revoked) {
            return;
          }
          unawaited(_dialPeer(peerId));
        });
      }
    }
  }

  /// Starts or replaces a 6-digit pairing session valid for [ttl].
  PairingSession startPairingSession({
    Duration ttl = const Duration(minutes: 3),
  }) {
    final session = PairingSession(
      code: generatePairingCode(),
      expiresAtUtc: DateTime.now().toUtc().add(ttl),
    );
    _activePairingSession = session;
    if (!_disposed) {
      _pairingSessionController.add(session);
    }
    _emitLog('Started mesh pairing session.');
    return session;
  }

  /// Cancels any active pairing session.
  void cancelPairingSession() {
    if (_activePairingSession == null) {
      return;
    }
    _activePairingSession = null;
    if (!_disposed) {
      _pairingSessionController.add(null);
    }
  }

  /// Pairs outbound with a peer at `wss://[host]:[port]` pinning [expectedFingerprintSha256].
  Future<PairedPeerRecord> pairWithPeer({
    required String host,
    required int port,
    required String pairingCode,
    required String expectedFingerprintSha256,
    List<String> fallbackHosts = const <String>[],
    String? expectedServerId,
  }) async {
    if (_disposed) {
      throw StateError('ZyncMeshNode has been disposed.');
    }

    final normalizedHost = host.trim();
    final normalizedFp = normalizeFingerprint(expectedFingerprintSha256);
    if (normalizedHost.isEmpty) {
      throw ArgumentError('Host cannot be empty.');
    }

    final endpoints = <({String host, int port})>[];
    final seenEndpoints = <String>{};
    void addEndpoint(String candidateHost, int candidatePort) {
      final trimmed = candidateHost.trim();
      if (trimmed.isEmpty || candidatePort <= 0 || candidatePort > 65535) {
        return;
      }
      final key = '$trimmed:$candidatePort';
      if (seenEndpoints.add(key)) {
        endpoints.add((host: trimmed, port: candidatePort));
      }
    }

    addEndpoint(normalizedHost, port);
    for (final fallback in fallbackHosts) {
      addEndpoint(fallback, port);
    }
    if (expectedServerId != null && expectedServerId.isNotEmpty) {
      for (final discovered in discoveredHosts) {
        if (discovered.serverId == expectedServerId) {
          addEndpoint(discovered.host, discovered.port);
        }
      }
    }

    final generation = _nodeGeneration;
    final opened = await _openFirstReachablePinnedSocket(
      endpoints: endpoints,
      expectedFingerprintSha256: normalizedFp,
    );

    final conn = _MeshConnection(
      socket: opened.socket,
      httpClient: opened.httpClient,
      isOutbound: true,
      generation: generation,
    );
    _allConnections.add(conn);

    conn.authenticatingOutbound = true;
    final responseCompleter = Completer<PairResponseMessage>();
    conn.pendingPairResponse = responseCompleter;

    conn.subscription = opened.socket.listen(
      (dynamic payload) => _handleIncomingPayload(conn, payload),
      onDone: () {
        if (!responseCompleter.isCompleted) {
          responseCompleter.completeError(
            StateError('Connection closed during pairing.'),
          );
        }
        _handleConnectionClosed(conn);
      },
      onError: (Object error) {
        if (!responseCompleter.isCompleted) {
          responseCompleter.completeError(error);
        }
        _handleConnectionClosed(conn);
      },
      cancelOnError: true,
    );

    try {
      final localIps = await listLocalIpv4Addresses();
      final localHostHint = _isLoopbackHost(opened.host)
          ? '127.0.0.1'
          : (localIps.isNotEmpty ? localIps.first : null);

      conn.socket.add(
        PairRequestMessage(
          pairingCode: pairingCode.trim(),
          deviceId: localIdentity.deviceId,
          deviceName: localIdentity.deviceName,
          platform: localPlatform,
          certFingerprintSha256: tlsIdentity.fingerprintSha256,
          listenPort: boundPort ?? defaultZyncPort,
          host: localHostHint,
        ).encode(),
      );

      final response = await responseCompleter.future.timeout(connectTimeout);
      if (!response.accepted ||
          response.serverId == null ||
          response.authToken == null) {
        throw StateError(response.reason ?? 'Pairing rejected by peer.');
      }
      final peerId = response.serverId!;
      if (peerId == localIdentity.deviceId) {
        throw StateError('Cannot pair a device with itself.');
      }

      final peerFp = normalizeFingerprint(
        response.certFingerprintSha256 ?? normalizedFp,
      );
      if (!constantTimeEquals(peerFp, normalizedFp)) {
        throw const HandshakeException(
          'Peer certificate fingerprint mismatch during pairing.',
        );
      }

      final record = PairedPeerRecord(
        deviceId: peerId,
        deviceName: response.serverName ?? opened.host,
        platform: response.platform ?? 'unknown',
        certFingerprintSha256: peerFp,
        sharedSecret: response.authToken!,
        lastHost: opened.host,
        port: response.listenPort ?? opened.port,
        pairedAtUtc: DateTime.now().toUtc(),
      );

      _leftPeerIds.remove(peerId);
      if (_revokedPeerIds.remove(peerId)) {
        await storage.saveRevokedPeerIds(_revokedPeerIds);
      }
      await _upsertPeerRecord(record);
      final kept = await _registerAuthenticatedConnection(peerId, conn);
      conn.authenticatingOutbound = false;
      if (kept) {
        _drainDeferredPayloads(conn);
        _sendLocalMediaState(conn);
        _introducePeerToMesh(peerId);
      } else {
        conn.deferredPayloads.clear();
      }
      _emitLog('Paired with ${record.deviceName} (${record.platform}).');
      return record;
    } catch (_) {
      conn.authenticatingOutbound = false;
      conn.deferredPayloads.clear();
      conn.pendingPairResponse = null;
      await _disposeConnection(conn);
      rethrow;
    } finally {
      conn.authenticatingOutbound = false;
      conn.pendingPairResponse = null;
    }
  }

  /// Sends a transport [action] to [targetDeviceId] (local or remote mesh peer).
  Future<bool> sendCommand(
    String targetDeviceId,
    RemoteMediaAction action, {
    Duration? position,
  }) async {
    if (_disposed) {
      return false;
    }
    if (targetDeviceId == localIdentity.deviceId) {
      await _dispatchLocalCommand(
        MediaCommandMessage(
          action: action,
          targetDeviceId: targetDeviceId,
          positionMs: position?.inMilliseconds,
        ),
      );
      return true;
    }

    final runtime = _peerRuntimes[targetDeviceId];
    if (runtime == null || runtime.status == PeerConnectionStatus.revoked) {
      return false;
    }

    final payload = MediaCommandMessage(
      action: action,
      targetDeviceId: targetDeviceId,
      positionMs: position?.inMilliseconds,
    ).encode();

    final conn = runtime.activeConnection;
    if (conn != null &&
        conn.authenticated &&
        conn.socket.readyState == WebSocket.open) {
      if (_sendRaw(conn, payload)) {
        return true;
      }
    }

    if (runtime.record.lastHost == null) {
      return false;
    }

    runtime.reconnectTimer?.cancel();
    runtime.reconnectTimer = null;
    final dialed = await _dialPeer(targetDeviceId);
    if (!dialed) {
      return false;
    }
    final active = runtime.activeConnection;
    if (active == null) {
      return false;
    }
    return _sendRaw(active, payload);
  }

  /// Triggers an immediate reconnect attempt for a paired [peerId].
  Future<bool> reconnectPeer(String peerId) async {
    final runtime = _peerRuntimes[peerId];
    if (runtime == null) {
      return false;
    }
    if (runtime.status == PeerConnectionStatus.revoked) {
      runtime.status = PeerConnectionStatus.offline;
    }
    runtime.reconnectTimer?.cancel();
    runtime.reconnectTimer = null;
    runtime.backoffAttempt = 0;
    return _dialPeer(peerId);
  }

  /// Revokes [peerId], sends [RevokedMessage], closes socket (`4001`), and removes it.
  Future<void> revokePeer(String peerId) async {
    _leftPeerIds.remove(peerId);
    _revokedPeerIds.add(peerId);
    final runtime = _peerRuntimes.remove(peerId);
    if (runtime != null) {
      runtime.reconnectTimer?.cancel();
      runtime.reconnectTimer = null;
      final conn = runtime.activeConnection;
      runtime.activeConnection = null;
      if (conn != null) {
        _sendMessage(
          conn,
          const RevokedMessage(reason: 'Device access was revoked by peer.'),
        );
        conn.peerId = null;
        await _disposeConnection(
          conn,
          closeCode: wsCloseCodeRevoked,
          reason: 'Revoked',
          graceful: true,
        );
      }
    }
    await storage.saveRevokedPeerIds(_revokedPeerIds);
    await _persistAllPeers();
    _emitPeers();
    _emitLog('Revoked peer $peerId.');
  }

  /// Removes a locally stored peer (e.g. after it revoked this device).
  Future<void> removePeer(String peerId) async {
    final runtime = _peerRuntimes.remove(peerId);
    var revokedChanged = false;
    if (runtime != null) {
      if (runtime.status == PeerConnectionStatus.revoked) {
        revokedChanged = _revokedPeerIds.add(peerId);
      }
      runtime.reconnectTimer?.cancel();
      runtime.reconnectTimer = null;
      final conn = runtime.activeConnection;
      runtime.activeConnection = null;
      if (conn != null) {
        await _disposeConnection(conn);
      }
    }
    if (revokedChanged) {
      await storage.saveRevokedPeerIds(_revokedPeerIds);
    }
    await _persistAllPeers();
    _emitPeers();
  }

  /// Voluntarily disconnects and clears all paired peers without revoking them,
  /// keeping the `wss://` server running so this device can rejoin later.
  Future<void> leaveMesh() async {
    cancelPairingSession();

    for (final pending in _pendingIntroductions.values) {
      pending.timeoutTimer.cancel();
    }
    _pendingIntroductions.clear();
    _inFlightIntroPairs.clear();

    final runtimes = _peerRuntimes.values.toList(growable: false);
    _peerRuntimes.clear();

    for (final runtime in runtimes) {
      if (runtime.status != PeerConnectionStatus.revoked) {
        _leftPeerIds.add(runtime.record.deviceId);
      }
      runtime.reconnectTimer?.cancel();
      runtime.reconnectTimer = null;
      final conn = runtime.activeConnection;
      runtime.activeConnection = null;
      if (conn != null) {
        if (runtime.status != PeerConnectionStatus.revoked &&
            conn.authenticated) {
          _sendMessage(
            conn,
            PeerLeftMessage(
              deviceId: localIdentity.deviceId,
              reason: 'Peer left the network.',
            ),
          );
        }
        conn.peerId = null;
        await _disposeConnection(
          conn,
          closeCode: wsCloseCodeLeft,
          reason: 'Left network',
          graceful: true,
        );
      }
    }

    for (final conn in List<_MeshConnection>.from(_allConnections)) {
      if (conn.authenticated) {
        _sendMessage(
          conn,
          PeerLeftMessage(
            deviceId: localIdentity.deviceId,
            reason: 'Peer left the network.',
          ),
        );
      }
      conn.peerId = null;
      await _disposeConnection(
        conn,
        closeCode: wsCloseCodeLeft,
        reason: 'Left network',
        graceful: true,
      );
    }

    await _persistAllPeers();
    _emitPeers();
    _emitLog('Left the mesh network.');
  }

  Future<void> _handleHttpRequest(HttpRequest request, int generation) async {
    final path = request.uri.path;
    if (path != '/ws' &&
        path != '/' &&
        !WebSocketTransformer.isUpgradeRequest(request)) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }
    if (!WebSocketTransformer.isUpgradeRequest(request)) {
      request.response.statusCode = HttpStatus.upgradeRequired;
      await request.response.close();
      return;
    }

    try {
      final remoteIp = request.connectionInfo?.remoteAddress.address;
      final socket = await WebSocketTransformer.upgrade(request);
      socket.pingInterval = const Duration(seconds: 20);
      final conn = _MeshConnection(
        socket: socket,
        isOutbound: false,
        generation: generation,
      );
      _allConnections.add(conn);

      conn.subscription = socket.listen(
        (dynamic payload) =>
            _handleIncomingPayload(conn, payload, remoteIp: remoteIp),
        onDone: () => _handleConnectionClosed(conn),
        onError: (Object error) {
          _emitLog('Inbound socket error: $error');
          _handleConnectionClosed(conn);
        },
        cancelOnError: true,
      );
    } catch (error) {
      _emitLog('TLS WebSocket upgrade failed: $error');
    }
  }

  void _handleIncomingPayload(
    _MeshConnection conn,
    dynamic payload, {
    String? remoteIp,
  }) {
    if (_disposed || payload is! String) {
      return;
    }
    final ZyncMessage message;
    try {
      message = decodeZyncMessage(payload);
    } catch (error) {
      _sendMessage(
        conn,
        ErrorMessage(code: 'invalid_message', message: '$error'),
      );
      return;
    }

    switch (message) {
      case PairRequestMessage():
        unawaited(_handleInboundPairRequest(conn, message, remoteIp: remoteIp));
      case PairResponseMessage():
        if (conn.pendingPairResponse != null &&
            !conn.pendingPairResponse!.isCompleted) {
          conn.pendingPairResponse!.complete(message);
        }
      case AuthMessage():
        unawaited(_handleInboundAuth(conn, message, remoteIp: remoteIp));
      case AuthResponseMessage():
        if (conn.pendingAuthResponse != null &&
            !conn.pendingAuthResponse!.isCompleted) {
          conn.pendingAuthResponse!.complete(message);
        }
      case MediaStateMessage():
        if (!conn.authenticated || conn.peerId == null) {
          if (conn.authenticatingOutbound) {
            conn.deferredPayloads.add(payload);
            return;
          }
          _sendMessage(
            conn,
            const ErrorMessage(
              code: 'unauthorized',
              message: 'Authenticate before sending state.',
            ),
          );
          return;
        }
        final runtime = _peerRuntimes[conn.peerId!];
        if (runtime != null) {
          runtime.media = RemoteDeviceMedia(
            deviceId: runtime.record.deviceId,
            deviceName: runtime.record.deviceName,
            state: message.media,
            isSimulated: false,
          );
          _emitPeers();
        }
      case MediaCommandMessage():
        if (!conn.authenticated) {
          if (conn.authenticatingOutbound) {
            conn.deferredPayloads.add(payload);
            return;
          }
          _sendMessage(
            conn,
            const ErrorMessage(
              code: 'unauthorized',
              message: 'Pair or authenticate before sending commands.',
            ),
          );
          return;
        }
        unawaited(_dispatchLocalCommand(message));
      case RevokedMessage():
        final peerId = conn.peerId;
        if (peerId != null) {
          final runtime = _peerRuntimes[peerId];
          if (runtime != null) {
            runtime.reconnectTimer?.cancel();
            runtime.reconnectTimer = null;
            runtime.status = PeerConnectionStatus.revoked;
            runtime.media = null;
            runtime.activeConnection = null;
            _emitPeers();
          }
        }
        _emitLog('Access revoked by peer: ${message.reason}');
        unawaited(_disposeConnection(conn));
      case ErrorMessage():
        _emitLog('Peer error (${message.code}): ${message.message}');
        final err = StateError('${message.code}: ${message.message}');
        if (conn.pendingPairResponse != null &&
            !conn.pendingPairResponse!.isCompleted) {
          conn.pendingPairResponse!.completeError(err);
        }
        if (conn.pendingAuthResponse != null &&
            !conn.pendingAuthResponse!.isCompleted) {
          conn.pendingAuthResponse!.completeError(err);
        }
      case PeerIntroduceMessage():
        if (!conn.authenticated || conn.peerId == null) {
          if (conn.authenticatingOutbound) {
            conn.deferredPayloads.add(payload);
            return;
          }
          _sendMessage(
            conn,
            const ErrorMessage(
              code: 'unauthorized',
              message: 'Authenticate before introducing peers.',
            ),
          );
          return;
        }
        unawaited(_handlePeerIntroduce(conn, message));
      case PeerIntroduceAckMessage():
        if (!conn.authenticated || conn.peerId == null) {
          if (conn.authenticatingOutbound) {
            conn.deferredPayloads.add(payload);
            return;
          }
          _sendMessage(
            conn,
            const ErrorMessage(
              code: 'unauthorized',
              message: 'Authenticate before sending introduction ack.',
            ),
          );
          return;
        }
        _handlePeerIntroduceAck(conn, message);
      case PeerLeftMessage():
        if (!conn.authenticated || conn.peerId == null) {
          if (conn.authenticatingOutbound) {
            conn.deferredPayloads.add(payload);
            return;
          }
          _sendMessage(
            conn,
            const ErrorMessage(
              code: 'unauthorized',
              message: 'Authenticate before leaving.',
            ),
          );
          return;
        }
        unawaited(_handlePeerLeft(conn, message));
    }
  }

  Future<void> _handleInboundPairRequest(
    _MeshConnection conn,
    PairRequestMessage request, {
    String? remoteIp,
  }) async {
    try {
      final pairing = activePairingSession;
      if (pairing == null) {
        _sendMessage(
          conn,
          const PairResponseMessage(
            accepted: false,
            reason: 'No active pairing session on device.',
          ),
        );
        return;
      }

      if (!constantTimeEquals(request.pairingCode.trim(), pairing.code)) {
        pairing.failedAttempts++;
        _emitLog('Rejected invalid pairing code attempt.');
        if (pairing.failedAttempts >= 5) {
          cancelPairingSession();
        }
        _sendMessage(
          conn,
          const PairResponseMessage(
            accepted: false,
            reason: 'Invalid pairing code.',
          ),
        );
        return;
      }

      if (request.deviceId == localIdentity.deviceId) {
        _sendMessage(
          conn,
          const PairResponseMessage(
            accepted: false,
            reason: 'Cannot pair a device with itself.',
          ),
        );
        return;
      }

      final peerFp = normalizeFingerprint(request.certFingerprintSha256);
      if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(peerFp)) {
        _sendMessage(
          conn,
          const PairResponseMessage(
            accepted: false,
            reason: 'Invalid requester certificate fingerprint.',
          ),
        );
        return;
      }

      final sharedSecret = generateSecureToken();
      final normRemote = _normalizeRemoteIp(remoteIp);
      final reqHost = request.host?.trim();
      final hostIp = _isRoutableIpv4(normRemote)
          ? normRemote
          : (reqHost != null && reqHost.isNotEmpty)
          ? reqHost
          : (normRemote ?? '127.0.0.1');

      final record = PairedPeerRecord(
        deviceId: request.deviceId,
        deviceName: request.deviceName,
        platform: request.platform,
        certFingerprintSha256: peerFp,
        sharedSecret: sharedSecret,
        lastHost: hostIp,
        port: request.listenPort > 0 ? request.listenPort : defaultZyncPort,
        pairedAtUtc: DateTime.now().toUtc(),
      );

      _leftPeerIds.remove(record.deviceId);
      if (_revokedPeerIds.remove(record.deviceId)) {
        await storage.saveRevokedPeerIds(_revokedPeerIds);
      }
      cancelPairingSession();
      await _upsertPeerRecord(record);

      final kept = await _registerAuthenticatedConnection(
        record.deviceId,
        conn,
      );
      _sendMessage(
        conn,
        PairResponseMessage(
          accepted: true,
          serverId: localIdentity.deviceId,
          serverName: localIdentity.deviceName,
          platform: localPlatform,
          certFingerprintSha256: tlsIdentity.fingerprintSha256,
          listenPort: boundPort ?? defaultZyncPort,
          authToken: sharedSecret,
        ),
      );
      if (kept) {
        _sendLocalMediaState(conn);
        _introducePeerToMesh(record.deviceId);
      }
      _emitLog(
        'Paired inbound peer: ${record.deviceName} (${record.platform}).',
      );
    } catch (error) {
      _emitLog('Inbound pair error: $error');
      _sendMessage(
        conn,
        PairResponseMessage(accepted: false, reason: 'Pairing failed: $error'),
      );
    }
  }

  Future<void> _handleInboundAuth(
    _MeshConnection conn,
    AuthMessage auth, {
    String? remoteIp,
  }) async {
    try {
      final runtime = _peerRuntimes[auth.deviceId];
      if (runtime == null && _leftPeerIds.contains(auth.deviceId)) {
        _emitLog('Rejected auth from ${auth.deviceName}: peer left network.');
        _sendMessage(
          conn,
          const AuthResponseMessage(accepted: false, reason: 'left_network'),
        );
        await _disposeConnection(
          conn,
          closeCode: wsCloseCodeLeft,
          reason: 'Left network',
          graceful: true,
        );
        return;
      }
      if (runtime == null ||
          !constantTimeEquals(auth.authToken, runtime.record.sharedSecret)) {
        _emitLog('Rejected unauthorized auth from ${auth.deviceName}.');
        _sendMessage(
          conn,
          const AuthResponseMessage(
            accepted: false,
            reason: 'revoked_or_unknown',
          ),
        );
        await _disposeConnection(
          conn,
          closeCode: wsCloseCodeRevoked,
          reason: 'Unauthorized or revoked',
        );
        return;
      }

      var recordUpdated = false;
      var updated = runtime.record;
      if (auth.deviceName != updated.deviceName) {
        updated = updated.copyWith(deviceName: auth.deviceName);
        recordUpdated = true;
      }
      if (auth.listenPort != null &&
          auth.listenPort! > 0 &&
          auth.listenPort != updated.port) {
        updated = updated.copyWith(port: auth.listenPort);
        recordUpdated = true;
      }
      final normRemote = _normalizeRemoteIp(remoteIp);
      if (_isRoutableIpv4(normRemote) && normRemote != updated.lastHost) {
        updated = updated.copyWith(lastHost: normRemote);
        recordUpdated = true;
      }
      if (recordUpdated) {
        runtime.record = updated;
        await _persistAllPeers();
      }

      _sendMessage(
        conn,
        AuthResponseMessage(
          accepted: true,
          serverId: localIdentity.deviceId,
          serverName: localIdentity.deviceName,
        ),
      );

      final kept = await _registerAuthenticatedConnection(auth.deviceId, conn);
      if (kept) {
        _sendLocalMediaState(conn);
        _introducePeerToMesh(auth.deviceId);
        _emitLog('Authenticated inbound peer: ${updated.deviceName}.');
      }
    } catch (error) {
      _emitLog('Inbound auth error: $error');
      _sendMessage(
        conn,
        AuthResponseMessage(accepted: false, reason: 'Auth error: $error'),
      );
    }
  }

  void _introducePeerToMesh(String joinedPeerId) {
    if (_disposed) {
      return;
    }
    final joinedRuntime = _peerRuntimes[joinedPeerId];
    final joinedConn = joinedRuntime?.activeConnection;
    if (joinedRuntime == null ||
        joinedConn == null ||
        !joinedConn.authenticated) {
      return;
    }

    for (final otherRuntime in _peerRuntimes.values.toList(growable: false)) {
      final otherId = otherRuntime.record.deviceId;
      if (otherId == joinedPeerId) {
        continue;
      }
      final otherConn = otherRuntime.activeConnection;
      if (otherConn == null ||
          !otherConn.authenticated ||
          otherRuntime.status != PeerConnectionStatus.connected) {
        continue;
      }

      final dialerId = joinedPeerId.compareTo(otherId) < 0
          ? joinedPeerId
          : otherId;
      final listenerId = joinedPeerId.compareTo(otherId) < 0
          ? otherId
          : joinedPeerId;
      final pairKey = '$dialerId|$listenerId';
      if (!_inFlightIntroPairs.add(pairKey)) {
        continue;
      }

      final dialerRuntime = _peerRuntimes[dialerId];
      final listenerRuntime = _peerRuntimes[listenerId];
      final listenerConn = listenerRuntime?.activeConnection;
      if (dialerRuntime == null ||
          listenerRuntime == null ||
          listenerConn == null ||
          !listenerConn.authenticated) {
        _inFlightIntroPairs.remove(pairKey);
        continue;
      }

      final introId = generateUuidV4();
      final sharedSecret = generateSecureToken();
      final timer = Timer(const Duration(seconds: 10), () {
        final expired = _pendingIntroductions.remove(introId);
        if (expired != null) {
          _inFlightIntroPairs.remove(expired.pairKey);
        }
      });

      _pendingIntroductions[introId] = _PendingIntroduction(
        introId: introId,
        pairKey: pairKey,
        dialerId: dialerId,
        listenerId: listenerId,
        sharedSecret: sharedSecret,
        timeoutTimer: timer,
      );

      final dialerRecord = dialerRuntime.record;
      final sent = _sendRaw(
        listenerConn,
        PeerIntroduceMessage(
          introId: introId,
          deviceId: dialerRecord.deviceId,
          deviceName: dialerRecord.deviceName,
          platform: dialerRecord.platform,
          certFingerprintSha256: dialerRecord.certFingerprintSha256,
          sharedSecret: sharedSecret,
          listenPort: dialerRecord.port,
          host: dialerRecord.lastHost,
          alternateHosts: _collectAlternateHostsForPeer(dialerRuntime),
          introducedBy: localIdentity.deviceId,
          initiateDial: false,
        ).encode(),
      );
      if (!sent) {
        timer.cancel();
        _pendingIntroductions.remove(introId);
        _inFlightIntroPairs.remove(pairKey);
      }
    }
  }

  Future<void> _handlePeerIntroduce(
    _MeshConnection conn,
    PeerIntroduceMessage message,
  ) async {
    if (message.deviceId == localIdentity.deviceId) {
      _sendMessage(
        conn,
        PeerIntroduceAckMessage(
          introId: message.introId,
          accepted: false,
          reason: 'self',
        ),
      );
      return;
    }

    final peerFp = normalizeFingerprint(message.certFingerprintSha256);
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(peerFp) ||
        message.sharedSecret.trim().isEmpty) {
      _sendMessage(
        conn,
        PeerIntroduceAckMessage(
          introId: message.introId,
          accepted: false,
          reason: 'invalid',
        ),
      );
      return;
    }

    final existing = _peerRuntimes[message.deviceId];
    if (_revokedPeerIds.contains(message.deviceId)) {
      _sendMessage(
        conn,
        PeerIntroduceAckMessage(
          introId: message.introId,
          accepted: false,
          reason: 'revoked',
        ),
      );
      return;
    }

    if (existing != null &&
        existing.activeConnection != null &&
        existing.status == PeerConnectionStatus.connected) {
      _sendMessage(
        conn,
        PeerIntroduceAckMessage(
          introId: message.introId,
          accepted: false,
          reason: 'already_known',
        ),
      );
      return;
    }

    final trimmedHost = message.host?.trim();
    final effectiveHost = (trimmedHost != null && trimmedHost.isNotEmpty)
        ? trimmedHost
        : existing?.record.lastHost;
    final record = PairedPeerRecord(
      deviceId: message.deviceId,
      deviceName: message.deviceName,
      platform: message.platform,
      certFingerprintSha256: peerFp,
      sharedSecret: message.sharedSecret,
      lastHost: effectiveHost,
      port: message.listenPort > 0 ? message.listenPort : defaultZyncPort,
      pairedAtUtc: DateTime.now().toUtc(),
    );

    if (existing != null) {
      existing.reconnectTimer?.cancel();
      existing.reconnectTimer = null;
      existing.status = PeerConnectionStatus.offline;
      existing.backoffAttempt = 0;
      existing.media = null;
    }

    _leftPeerIds.remove(record.deviceId);
    await _upsertPeerRecord(record);
    final runtime = _peerRuntimes[record.deviceId];
    if (runtime != null) {
      _mergeAlternateHosts(runtime, message.alternateHosts);
    }
    _sendMessage(
      conn,
      PeerIntroduceAckMessage(introId: message.introId, accepted: true),
    );
    _emitLog('Added mesh peer via introduction: ${record.deviceName}.');

    if (record.lastHost != null && !_disposed && runtime != null) {
      if (message.initiateDial) {
        runtime.introAuthGraceRetries = 1;
        unawaited(_dialPeer(record.deviceId));
      } else {
        runtime.introAuthGraceRetries = 2;
        if (runtime.activeConnection == null) {
          final generation = _nodeGeneration;
          final waitDelay = largerIdDialDelay.inMilliseconds >= 1000
              ? const Duration(milliseconds: 2500)
              : largerIdDialDelay;
          runtime.reconnectTimer?.cancel();
          runtime.reconnectTimer = Timer(waitDelay, () {
            runtime.reconnectTimer = null;
            if (_disposed ||
                generation != _nodeGeneration ||
                runtime.activeConnection != null ||
                runtime.status == PeerConnectionStatus.revoked) {
              return;
            }
            unawaited(_dialPeer(record.deviceId));
          });
        }
      }
    }
  }

  void _handlePeerIntroduceAck(
    _MeshConnection conn,
    PeerIntroduceAckMessage message,
  ) {
    final pending = _pendingIntroductions.remove(message.introId);
    if (pending == null) {
      return;
    }
    pending.timeoutTimer.cancel();
    _inFlightIntroPairs.remove(pending.pairKey);

    if (conn.peerId != pending.listenerId || !message.accepted) {
      return;
    }

    final dialerRuntime = _peerRuntimes[pending.dialerId];
    final listenerRuntime = _peerRuntimes[pending.listenerId];
    final dialerConn = dialerRuntime?.activeConnection;
    if (dialerRuntime == null ||
        listenerRuntime == null ||
        dialerConn == null ||
        !dialerConn.authenticated) {
      return;
    }

    final listenerRecord = listenerRuntime.record;
    _sendMessage(
      dialerConn,
      PeerIntroduceMessage(
        introId: pending.introId,
        deviceId: listenerRecord.deviceId,
        deviceName: listenerRecord.deviceName,
        platform: listenerRecord.platform,
        certFingerprintSha256: listenerRecord.certFingerprintSha256,
        sharedSecret: pending.sharedSecret,
        listenPort: listenerRecord.port,
        host: listenerRecord.lastHost,
        alternateHosts: _collectAlternateHostsForPeer(listenerRuntime),
        introducedBy: localIdentity.deviceId,
        initiateDial: true,
      ),
    );
  }

  Future<void> _handlePeerLeft(
    _MeshConnection conn,
    PeerLeftMessage message,
  ) async {
    final peerId = conn.peerId;
    if (peerId == null) {
      await _disposeConnection(conn);
      return;
    }
    final runtime = _peerRuntimes.remove(peerId);
    if (runtime != null) {
      runtime.reconnectTimer?.cancel();
      runtime.reconnectTimer = null;
      runtime.activeConnection = null;
      _emitLog('Peer ${runtime.record.deviceName} left the network.');
    }
    await _disposeConnection(conn);
    await _persistAllPeers();
    _emitPeers();
  }

  /// Registers [conn] for [peerId], deduplicating dual-direction mesh links.
  /// Returns `true` if [conn] was kept as the active connection.
  Future<bool> _registerAuthenticatedConnection(
    String peerId,
    _MeshConnection conn,
  ) async {
    final runtime = _peerRuntimes[peerId];
    if (runtime == null) {
      await _disposeConnection(conn);
      return false;
    }

    conn.authenticated = true;
    conn.peerId = peerId;

    final existing = runtime.activeConnection;
    if (existing != null && !identical(existing, conn)) {
      final preferOutbound = localIdentity.deviceId.compareTo(peerId) < 0;
      final keepNew =
          (existing.isOutbound == conn.isOutbound) ||
          (conn.isOutbound == preferOutbound);
      if (keepNew) {
        existing.closedByDeduplication = true;
        runtime.activeConnection = conn;
        runtime.status = PeerConnectionStatus.connected;
        runtime.backoffAttempt = 0;
        runtime.introAuthGraceRetries = 0;
        runtime.reconnectTimer?.cancel();
        runtime.reconnectTimer = null;
        unawaited(
          _disposeConnection(
            existing,
            closeCode: wsCloseCodeDuplicate,
            reason: 'Deduplicated',
          ),
        );
        _emitPeers();
        return true;
      } else {
        conn.closedByDeduplication = true;
        unawaited(
          _disposeConnection(
            conn,
            closeCode: wsCloseCodeDuplicate,
            reason: 'Deduplicated',
          ),
        );
        return false;
      }
    }

    runtime.activeConnection = conn;
    runtime.status = PeerConnectionStatus.connected;
    runtime.backoffAttempt = 0;
    runtime.introAuthGraceRetries = 0;
    runtime.reconnectTimer?.cancel();
    runtime.reconnectTimer = null;
    _emitPeers();
    return true;
  }

  Future<bool> _dialPeer(String peerId) async {
    final runtime = _peerRuntimes[peerId];
    if (_disposed ||
        runtime == null ||
        runtime.status == PeerConnectionStatus.revoked ||
        runtime.record.lastHost == null) {
      return false;
    }
    if (runtime.activeConnection != null) {
      return true;
    }
    final existingDial = runtime.inFlightDial;
    if (existingDial != null) {
      return existingDial.future;
    }

    final completer = Completer<bool>();
    runtime.inFlightDial = completer;
    final generation = _nodeGeneration;
    final endpoints = _buildDialEndpoints(runtime);

    runtime.status = runtime.backoffAttempt > 0
        ? PeerConnectionStatus.reconnecting
        : PeerConnectionStatus.connecting;
    _emitPeers();

    _MeshConnection? conn;
    try {
      final opened = await _openFirstReachablePinnedSocket(
        endpoints: endpoints,
        expectedFingerprintSha256: runtime.record.certFingerprintSha256,
      );

      if (opened.host != runtime.record.lastHost ||
          opened.port != runtime.record.port) {
        runtime.record = runtime.record.copyWith(
          lastHost: opened.host,
          port: opened.port,
        );
        unawaited(_persistAllPeers());
      }

      if (_disposed ||
          generation != _nodeGeneration ||
          runtime.status == PeerConnectionStatus.revoked) {
        await opened.socket.close();
        opened.httpClient.close(force: true);
        completer.complete(false);
        return false;
      }

      if (runtime.activeConnection != null) {
        await opened.socket.close();
        opened.httpClient.close(force: true);
        completer.complete(true);
        return true;
      }

      conn = _MeshConnection(
        socket: opened.socket,
        httpClient: opened.httpClient,
        isOutbound: true,
        generation: generation,
      );
      _allConnections.add(conn);

      conn.authenticatingOutbound = true;
      final authCompleter = Completer<AuthResponseMessage>();
      conn.pendingAuthResponse = authCompleter;

      conn.subscription = opened.socket.listen(
        (dynamic payload) => _handleIncomingPayload(conn!, payload),
        onDone: () {
          if (!authCompleter.isCompleted) {
            authCompleter.completeError(
              StateError('Connection closed before auth completed.'),
            );
          }
          _handleConnectionClosed(conn!);
        },
        onError: (Object error) {
          if (!authCompleter.isCompleted) {
            authCompleter.completeError(error);
          }
          _handleConnectionClosed(conn!);
        },
        cancelOnError: true,
      );

      opened.socket.add(
        AuthMessage(
          deviceId: localIdentity.deviceId,
          deviceName: localIdentity.deviceName,
          authToken: runtime.record.sharedSecret,
          listenPort: boundPort,
        ).encode(),
      );

      final response = await authCompleter.future.timeout(connectTimeout);
      conn.pendingAuthResponse = null;

      if (!identical(_peerRuntimes[peerId], runtime)) {
        await _disposeConnection(conn);
        completer.complete(false);
        return false;
      }

      if (!response.accepted) {
        if (response.reason == 'left_network') {
          _peerRuntimes.remove(peerId);
          runtime.reconnectTimer?.cancel();
          runtime.reconnectTimer = null;
          runtime.activeConnection = null;
          runtime.media = null;
          await _disposeConnection(conn);
          await _persistAllPeers();
          _emitPeers();
          _emitLog('Peer ${runtime.record.deviceName} left the network.');
          completer.complete(false);
          return false;
        }
        if (runtime.introAuthGraceRetries > 0) {
          runtime.introAuthGraceRetries--;
          await _disposeConnection(conn);
          _schedulePeerReconnect(
            peerId,
            generation,
            overrideDelay: const Duration(milliseconds: 1200),
          );
          completer.complete(false);
          return false;
        }
        runtime.status = PeerConnectionStatus.revoked;
        runtime.media = null;
        runtime.reconnectTimer?.cancel();
        runtime.reconnectTimer = null;
        _emitPeers();
        await _disposeConnection(conn);
        completer.complete(false);
        return false;
      }

      final kept = await _registerAuthenticatedConnection(peerId, conn);
      conn.authenticatingOutbound = false;
      if (kept) {
        _drainDeferredPayloads(conn);
        _sendLocalMediaState(conn);
        _introducePeerToMesh(peerId);
        _emitLog('Connected outbound to ${runtime.record.deviceName}.');
      } else {
        conn.deferredPayloads.clear();
      }
      completer.complete(true);
      return true;
    } catch (error) {
      _emitLog('Dial to ${runtime.record.deviceName} failed: $error');
      if (conn != null) {
        conn.authenticatingOutbound = false;
        conn.deferredPayloads.clear();
        conn.pendingAuthResponse = null;
        await _disposeConnection(conn);
      }
      if (!_disposed &&
          generation == _nodeGeneration &&
          runtime.activeConnection == null &&
          runtime.status != PeerConnectionStatus.revoked) {
        _schedulePeerReconnect(peerId, generation);
      }
      if (!completer.isCompleted) {
        completer.complete(false);
      }
      return false;
    } finally {
      if (identical(runtime.inFlightDial, completer)) {
        runtime.inFlightDial = null;
      }
    }
  }

  void _handleConnectionClosed(_MeshConnection conn) {
    final closeCode = conn.socket.closeCode;
    final peerId = conn.peerId;
    unawaited(_disposeConnection(conn));

    if (_disposed || conn.generation != _nodeGeneration || peerId == null) {
      return;
    }

    final runtime = _peerRuntimes[peerId];
    if (runtime == null) {
      return;
    }

    if (conn.closedByDeduplication) {
      return;
    }

    if (!identical(runtime.activeConnection, conn)) {
      return;
    }
    runtime.activeConnection = null;

    if (closeCode == wsCloseCodeRevoked) {
      runtime.status = PeerConnectionStatus.revoked;
      runtime.media = null;
      runtime.reconnectTimer?.cancel();
      runtime.reconnectTimer = null;
      _emitPeers();
      return;
    }

    if (closeCode == wsCloseCodeLeft) {
      _peerRuntimes.remove(peerId);
      runtime.reconnectTimer?.cancel();
      runtime.reconnectTimer = null;
      runtime.activeConnection = null;
      runtime.media = null;
      unawaited(_persistAllPeers());
      _emitPeers();
      _emitLog('Peer ${runtime.record.deviceName} left the network.');
      return;
    }

    if (closeCode == wsCloseCodeDuplicate) {
      // Remote kept its preferred direction; wait slightly before dialing back.
      _schedulePeerReconnect(
        peerId,
        conn.generation,
        overrideDelay: largerIdDialDelay,
      );
      return;
    }

    if (runtime.record.lastHost != null && _httpServer != null) {
      _schedulePeerReconnect(peerId, conn.generation);
    } else {
      runtime.status = PeerConnectionStatus.offline;
      _emitPeers();
    }
  }

  void _schedulePeerReconnect(
    String peerId,
    int generation, {
    Duration? overrideDelay,
  }) {
    final runtime = _peerRuntimes[peerId];
    if (_disposed ||
        runtime == null ||
        generation != _nodeGeneration ||
        runtime.activeConnection != null ||
        runtime.status == PeerConnectionStatus.revoked ||
        runtime.record.lastHost == null ||
        runtime.reconnectTimer != null) {
      return;
    }

    runtime.status = PeerConnectionStatus.reconnecting;
    _emitPeers();

    final index = runtime.backoffAttempt < _backoffSchedule.length
        ? runtime.backoffAttempt
        : _backoffSchedule.length - 1;
    final delay = overrideDelay ?? _backoffSchedule[index];
    if (overrideDelay == null) {
      runtime.backoffAttempt++;
    }

    runtime.reconnectTimer = Timer(delay, () {
      runtime.reconnectTimer = null;
      if (_disposed ||
          generation != _nodeGeneration ||
          runtime.activeConnection != null ||
          runtime.status == PeerConnectionStatus.revoked) {
        return;
      }
      unawaited(_dialPeer(peerId));
    });
  }

  Future<void> _handleDiscoveredHosts(List<DiscoveredHost> hosts) async {
    if (_disposed || _httpServer == null) {
      return;
    }
    var updatedAny = false;
    for (final host in hosts) {
      final runtime = _peerRuntimes[host.serverId];
      if (runtime == null || runtime.status == PeerConnectionStatus.revoked) {
        continue;
      }
      if (host.fingerprintPrefix.isNotEmpty &&
          !runtime.record.certFingerprintSha256.startsWith(
            host.fingerprintPrefix.toLowerCase(),
          )) {
        continue;
      }
      final hasLiveHost =
          runtime.activeConnection != null &&
          runtime.record.lastHost != null &&
          runtime.record.lastHost!.isNotEmpty;
      if (hasLiveHost) {
        if (host.host != runtime.record.lastHost) {
          _mergeAlternateHosts(runtime, <String>[host.host]);
        }
        continue;
      }
      final endpointChanged =
          runtime.record.lastHost != host.host ||
          runtime.record.port != host.port;
      if (endpointChanged) {
        runtime.record = runtime.record.copyWith(
          lastHost: host.host,
          port: host.port,
        );
        updatedAny = true;
        if (runtime.activeConnection == null) {
          runtime.reconnectTimer?.cancel();
          runtime.reconnectTimer = null;
          unawaited(_dialPeer(host.serverId));
        }
      }
    }
    if (updatedAny) {
      await _persistAllPeers();
      _emitPeers();
    }
  }

  void _mergeAlternateHosts(_PeerRuntime runtime, Iterable<String> hosts) {
    final primary = runtime.record.lastHost?.trim();
    final seen = <String>{
      if (primary != null && primary.isNotEmpty) primary,
      ...runtime.alternateHosts,
    };
    for (final raw in hosts) {
      final trimmed = raw.trim();
      if (trimmed.isNotEmpty && seen.add(trimmed)) {
        runtime.alternateHosts.add(trimmed);
      }
    }
  }

  List<String> _collectAlternateHostsForPeer(_PeerRuntime runtime) {
    final primary = runtime.record.lastHost?.trim();
    final seen = <String>{if (primary != null && primary.isNotEmpty) primary};
    final result = <String>[];
    void add(String raw) {
      final trimmed = raw.trim();
      if (trimmed.isNotEmpty && seen.add(trimmed)) {
        result.add(trimmed);
      }
    }

    for (final host in runtime.alternateHosts) {
      add(host);
    }
    for (final discovered in discoveredHosts) {
      if (discovered.serverId == runtime.record.deviceId &&
          (discovered.fingerprintPrefix.isEmpty ||
              runtime.record.certFingerprintSha256.startsWith(
                discovered.fingerprintPrefix.toLowerCase(),
              ))) {
        add(discovered.host);
      }
    }
    return result;
  }

  List<({String host, int port})> _buildDialEndpoints(_PeerRuntime runtime) {
    final endpoints = <({String host, int port})>[];
    final seen = <String>{};
    void addEndpoint(String rawHost, int port) {
      final trimmed = rawHost.trim();
      if (trimmed.isEmpty || port <= 0 || port > 65535) {
        return;
      }
      final key = '$trimmed:$port';
      if (seen.add(key)) {
        endpoints.add((host: trimmed, port: port));
      }
    }

    final primary = runtime.record.lastHost;
    if (primary != null) {
      addEndpoint(primary, runtime.record.port);
    }
    for (final alt in runtime.alternateHosts) {
      addEndpoint(alt, runtime.record.port);
    }
    for (final discovered in discoveredHosts) {
      if (discovered.serverId == runtime.record.deviceId &&
          (discovered.fingerprintPrefix.isEmpty ||
              runtime.record.certFingerprintSha256.startsWith(
                discovered.fingerprintPrefix.toLowerCase(),
              ))) {
        addEndpoint(discovered.host, discovered.port);
      }
    }
    return endpoints;
  }

  void _handleLocalMedia(MediaState state) {
    if (state == _lastBroadcastState) {
      return;
    }
    _lastBroadcastState = state;
    final encoded = MediaStateMessage(
      deviceId: localIdentity.deviceId,
      deviceName: localIdentity.deviceName,
      media: state,
    ).encode();

    for (final runtime in _peerRuntimes.values) {
      final conn = runtime.activeConnection;
      if (conn != null && conn.authenticated) {
        _sendRaw(conn, encoded);
      }
    }
  }

  void _drainDeferredPayloads(_MeshConnection conn) {
    if (conn.deferredPayloads.isEmpty) {
      return;
    }
    final queued = List<String>.from(conn.deferredPayloads);
    conn.deferredPayloads.clear();
    for (final queuedPayload in queued) {
      _handleIncomingPayload(conn, queuedPayload);
    }
  }

  void _sendLocalMediaState(_MeshConnection conn) {
    final current = _mediaController.currentState;
    _lastBroadcastState = current;
    _sendMessage(
      conn,
      MediaStateMessage(
        deviceId: localIdentity.deviceId,
        deviceName: localIdentity.deviceName,
        media: current,
      ),
    );
  }

  Future<void> _dispatchLocalCommand(MediaCommandMessage command) async {
    _emitLog('Executed command: ${command.action.wireValue}.');
    switch (command.action) {
      case RemoteMediaAction.play:
        await _mediaController.play();
      case RemoteMediaAction.pause:
        await _mediaController.pause();
      case RemoteMediaAction.togglePlayPause:
        if (_mediaController.currentState.status == PlaybackStatus.playing) {
          await _mediaController.pause();
        } else {
          await _mediaController.play();
        }
      case RemoteMediaAction.next:
        await _mediaController.next();
      case RemoteMediaAction.previous:
        await _mediaController.previous();
      case RemoteMediaAction.seek:
        final positionMs = command.positionMs;
        if (positionMs != null) {
          await _mediaController.seek(
            Duration(milliseconds: positionMs < 0 ? 0 : positionMs),
          );
        }
      case RemoteMediaAction.volumeUp:
        await _mediaController.volumeUp();
      case RemoteMediaAction.volumeDown:
        await _mediaController.volumeDown();
    }
  }

  Future<({HttpClient httpClient, WebSocket socket, String host, int port})>
  _openFirstReachablePinnedSocket({
    required List<({String host, int port})> endpoints,
    required String expectedFingerprintSha256,
  }) async {
    if (endpoints.length == 1) {
      final only = endpoints.first;
      final opened = await _openPinnedSocket(
        host: only.host,
        port: only.port,
        expectedFingerprintSha256: expectedFingerprintSha256,
      );
      return (
        httpClient: opened.httpClient,
        socket: opened.socket,
        host: only.host,
        port: only.port,
      );
    }

    final completer =
        Completer<
          ({HttpClient httpClient, WebSocket socket, String host, int port})
        >();
    Timer? staggerTimer;
    var startedFallbacks = false;
    var remaining = endpoints.length;
    Object? firstError;
    StackTrace? firstStack;

    void launch(int index) {
      final endpoint = endpoints[index];
      unawaited(
        _openPinnedSocket(
          host: endpoint.host,
          port: endpoint.port,
          expectedFingerprintSha256: expectedFingerprintSha256,
        ).then(
          (opened) {
            if (!completer.isCompleted) {
              staggerTimer?.cancel();
              completer.complete((
                httpClient: opened.httpClient,
                socket: opened.socket,
                host: endpoint.host,
                port: endpoint.port,
              ));
            } else {
              unawaited(opened.socket.close());
              opened.httpClient.close(force: true);
            }
          },
          onError: (Object error, StackTrace stack) {
            firstError ??= error;
            firstStack ??= stack;
            remaining--;
            if (index == 0 && !startedFallbacks && !completer.isCompleted) {
              startedFallbacks = true;
              staggerTimer?.cancel();
              for (var i = 1; i < endpoints.length; i++) {
                launch(i);
              }
            }
            if (remaining == 0 && !completer.isCompleted) {
              staggerTimer?.cancel();
              completer.completeError(
                firstError ??
                    StateError('Unable to reach any candidate peer address.'),
                firstStack,
              );
            }
          },
        ),
      );
    }

    launch(0);
    staggerTimer = Timer(const Duration(milliseconds: 2500), () {
      if (startedFallbacks || completer.isCompleted) {
        return;
      }
      startedFallbacks = true;
      for (var i = 1; i < endpoints.length; i++) {
        launch(i);
      }
    });

    try {
      return await completer.future;
    } finally {
      staggerTimer.cancel();
    }
  }

  Future<({HttpClient httpClient, WebSocket socket})> _openPinnedSocket({
    required String host,
    required int port,
    required String expectedFingerprintSha256,
  }) async {
    final normalizedExpected = normalizeFingerprint(expectedFingerprintSha256);
    final httpClient = HttpClient()
      ..connectionTimeout = connectTimeout
      ..badCertificateCallback = (X509Certificate cert, String _, int _) {
        final actual = sha256FingerprintFromDer(cert.der);
        return constantTimeEquals(actual, normalizedExpected);
      }
      ..findProxy = (_) => 'DIRECT';

    final hostPart = host.contains(':') && !host.startsWith('[')
        ? '[$host]'
        : host;
    try {
      final url = 'wss://$hostPart:$port/ws';
      final socket = await WebSocket.connect(
        url,
        customClient: httpClient,
      ).timeout(connectTimeout);
      socket.pingInterval = const Duration(seconds: 20);
      return (httpClient: httpClient, socket: socket);
    } catch (_) {
      httpClient.close(force: true);
      rethrow;
    }
  }

  Future<void> _upsertPeerRecord(PairedPeerRecord record) async {
    final existing = _peerRuntimes[record.deviceId];
    if (existing != null) {
      existing.record = record;
    } else {
      _peerRuntimes[record.deviceId] = _PeerRuntime(record: record);
    }
    await _persistAllPeers();
    _emitPeers();
  }

  Future<void> _persistAllPeers() async {
    await storage.savePairedPeers(
      _peerRuntimes.values.map((r) => r.record).toList(growable: false),
    );
  }

  void _sendMessage(_MeshConnection conn, ZyncMessage message) {
    _sendRaw(conn, message.encode());
  }

  bool _sendRaw(_MeshConnection conn, String payload) {
    if (conn.socket.readyState != WebSocket.open) {
      _handleConnectionClosed(conn);
      return false;
    }
    try {
      conn.socket.add(payload);
      return true;
    } catch (error) {
      _emitLog('Send failed: $error');
      _handleConnectionClosed(conn);
      return false;
    }
  }

  Future<void> _disposeConnection(
    _MeshConnection conn, {
    int? closeCode,
    String? reason,
    bool graceful = false,
  }) async {
    _allConnections.remove(conn);
    if (graceful) {
      try {
        if (closeCode != null) {
          await conn.socket.close(closeCode, reason);
        } else {
          await conn.socket.close();
        }
        await conn.socket.done.timeout(
          const Duration(milliseconds: 250),
          onTimeout: () => null,
        );
      } catch (_) {}
      final sub = conn.subscription;
      conn.subscription = null;
      if (sub != null) {
        await sub.cancel();
      }
      conn.httpClient?.close();
      return;
    }
    final sub = conn.subscription;
    conn.subscription = null;
    if (sub != null) {
      await sub.cancel();
    }
    try {
      if (closeCode != null) {
        await conn.socket.close(closeCode, reason);
      } else {
        await conn.socket.close();
      }
    } catch (_) {}
    conn.httpClient?.close(force: true);
  }

  void _emitPeers() {
    if (!_disposed) {
      _peersController.add(peers);
    }
  }

  void _emitLog(String message) {
    if (!_disposed) {
      _logController.add(message);
    }
  }

  /// Stops listening, stops mDNS, and closes all active peer connections.
  Future<void> stop() async {
    _nodeGeneration++;
    cancelPairingSession();

    await _localMediaSub?.cancel();
    _localMediaSub = null;
    await _requestSub?.cancel();
    _requestSub = null;
    await _mdnsSub?.cancel();
    _mdnsSub = null;

    await _mdnsService.stopBroadcast();
    await _mdnsService.stopDiscovery();

    for (final pending in _pendingIntroductions.values) {
      pending.timeoutTimer.cancel();
    }
    _pendingIntroductions.clear();
    _inFlightIntroPairs.clear();

    for (final runtime in _peerRuntimes.values) {
      runtime.reconnectTimer?.cancel();
      runtime.reconnectTimer = null;
      runtime.activeConnection = null;
      if (runtime.status != PeerConnectionStatus.revoked) {
        runtime.status = PeerConnectionStatus.offline;
      }
    }

    for (final conn in List<_MeshConnection>.from(_allConnections)) {
      await _disposeConnection(conn);
    }
    _allConnections.clear();
    _emitPeers();

    final server = _httpServer;
    _httpServer = null;
    if (server != null) {
      await server.close(force: true);
      _emitLog('Mesh node stopped.');
    }
  }

  /// Stops the node and releases all internal resources.
  Future<void> dispose() async {
    if (_disposed) {
      return;
    }
    await stop();
    _disposed = true;
    if (_ownsMdns) {
      await _mdnsService.dispose();
    }
    await _peersController.close();
    await _discoveredController.close();
    await _pairingSessionController.close();
    await _logController.close();
  }
}
