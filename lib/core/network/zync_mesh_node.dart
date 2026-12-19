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

class _PeerRuntime {
  _PeerRuntime({required this.record}) : status = PeerConnectionStatus.offline;

  PairedPeerRecord record;
  PeerConnectionStatus status;
  RemoteDeviceMedia? media;
  _MeshConnection? activeConnection;
  Timer? reconnectTimer;
  int backoffAttempt = 0;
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
    this.connectTimeout = const Duration(seconds: 5),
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

  /// Lists non-loopback, non-link-local IPv4 addresses on this device.
  static Future<List<String>> listLocalIpv4Addresses() async {
    final addresses = <String>[];
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLinkLocal: false,
      includeLoopback: false,
    );
    for (final iface in interfaces) {
      for (final addr in iface.addresses) {
        final ip = addr.address;
        if (!ip.startsWith('127.') && !ip.startsWith('169.254.')) {
          addresses.add(ip);
        }
      }
    }
    return addresses;
  }

  /// Inspects a peer's TLS certificate SHA-256 fingerprint without trusting it.
  static Future<String> probePeerFingerprint(
    String host,
    int port, {
    Duration timeout = const Duration(seconds: 5),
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

  Future<HttpServer> _bindSecureWithRetry(int port) async {
    const maxAttempts = 4;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        return await HttpServer.bindSecure(
          InternetAddress.anyIPv4,
          port,
          tlsIdentity.toServerSecurityContext(),
        );
      } on SocketException {
        if (port == 0 || attempt == maxAttempts) {
          rethrow;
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
  }) async {
    if (_disposed) {
      throw StateError('ZyncMeshNode has been disposed.');
    }

    final normalizedHost = host.trim();
    final normalizedFp = normalizeFingerprint(expectedFingerprintSha256);
    if (normalizedHost.isEmpty) {
      throw ArgumentError('Host cannot be empty.');
    }

    final generation = _nodeGeneration;
    final opened = await _openPinnedSocket(
      host: normalizedHost,
      port: port,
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
      final localHostHint = localIps.isNotEmpty ? localIps.first : null;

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
        deviceName: response.serverName ?? normalizedHost,
        platform: response.platform ?? 'unknown',
        certFingerprintSha256: peerFp,
        sharedSecret: response.authToken!,
        lastHost: normalizedHost,
        port: response.listenPort ?? port,
        pairedAtUtc: DateTime.now().toUtc(),
      );

      await _upsertPeerRecord(record);
      final kept = await _registerAuthenticatedConnection(peerId, conn);
      conn.authenticatingOutbound = false;
      if (kept) {
        _drainDeferredPayloads(conn);
        _sendLocalMediaState(conn);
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
        await _disposeConnection(
          conn,
          closeCode: wsCloseCodeRevoked,
          reason: 'Revoked',
        );
      }
    }
    await _persistAllPeers();
    _emitPeers();
    _emitLog('Revoked peer $peerId.');
  }

  /// Removes a locally stored peer (e.g. after it revoked this device).
  Future<void> removePeer(String peerId) async {
    final runtime = _peerRuntimes.remove(peerId);
    if (runtime != null) {
      runtime.reconnectTimer?.cancel();
      runtime.reconnectTimer = null;
      final conn = runtime.activeConnection;
      runtime.activeConnection = null;
      if (conn != null) {
        await _disposeConnection(conn);
      }
    }
    await _persistAllPeers();
    _emitPeers();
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
    }
  }

  Future<void> _handleInboundPairRequest(
    _MeshConnection conn,
    PairRequestMessage request, {
    String? remoteIp,
  }) async {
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
    final hostIp = (request.host != null && request.host!.trim().isNotEmpty)
        ? request.host!.trim()
        : (remoteIp != null && remoteIp.isNotEmpty ? remoteIp : null);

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

    await _upsertPeerRecord(record);
    cancelPairingSession();

    await _registerAuthenticatedConnection(record.deviceId, conn);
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
    _sendLocalMediaState(conn);
    _emitLog('Paired inbound peer: ${record.deviceName} (${record.platform}).');
  }

  Future<void> _handleInboundAuth(
    _MeshConnection conn,
    AuthMessage auth, {
    String? remoteIp,
  }) async {
    final runtime = _peerRuntimes[auth.deviceId];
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
    if (remoteIp != null &&
        remoteIp.isNotEmpty &&
        updated.lastHost == null &&
        !remoteIp.startsWith('127.')) {
      updated = updated.copyWith(lastHost: remoteIp);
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
      _emitLog('Authenticated inbound peer: ${updated.deviceName}.');
    }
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
    final host = runtime.record.lastHost!;
    final port = runtime.record.port;

    runtime.status = runtime.backoffAttempt > 0
        ? PeerConnectionStatus.reconnecting
        : PeerConnectionStatus.connecting;
    _emitPeers();

    _MeshConnection? conn;
    try {
      final opened = await _openPinnedSocket(
        host: host,
        port: port,
        expectedFingerprintSha256: runtime.record.certFingerprintSha256,
      );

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

      if (!response.accepted) {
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
      };

    try {
      final url = 'wss://$host:$port/ws';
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
  }) async {
    _allConnections.remove(conn);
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
