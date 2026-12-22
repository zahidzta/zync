import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zync/core/discovery/mdns_service.dart';
import 'package:zync/core/media/media_controller.dart';
import 'package:zync/core/media/media_models.dart';
import 'package:zync/core/network/zync_mesh_node.dart';
import 'package:zync/core/protocol/zync_protocol.dart';
import 'package:zync/core/security/tls_identity.dart';
import 'package:zync/core/storage/zync_storage.dart';

class _FakeMediaController implements MediaController {
  _FakeMediaController(this._state);

  final StreamController<MediaState> _controller =
      StreamController<MediaState>.broadcast();
  MediaState _state;
  final List<String> commands = <String>[];

  @override
  Stream<MediaState> get stateStream => _controller.stream;

  @override
  MediaState get currentState => _state;

  void emit(MediaState next) {
    _state = next;
    _controller.add(next);
  }

  @override
  Future<void> play() async {
    commands.add('play');
    emit(_state.copyWith(status: PlaybackStatus.playing));
  }

  @override
  Future<void> pause() async {
    commands.add('pause');
    emit(_state.copyWith(status: PlaybackStatus.paused));
  }

  @override
  Future<void> next() async {
    commands.add('next');
    emit(_state.copyWith(title: 'Next Track'));
  }

  @override
  Future<void> previous() async {
    commands.add('previous');
    emit(_state.copyWith(title: 'Prev Track'));
  }

  @override
  Future<void> seek(Duration position) async {
    commands.add('seek:${position.inMilliseconds}');
    emit(_state.copyWith(position: position));
  }

  @override
  Future<void> volumeUp() async {
    commands.add('volumeUp');
    final nextVol = ((_state.volumePercent ?? 50) + 5).clamp(0, 100);
    emit(_state.copyWith(volumePercent: nextVol));
  }

  @override
  Future<void> volumeDown() async {
    commands.add('volumeDown');
    final nextVol = ((_state.volumePercent ?? 50) - 5).clamp(0, 100);
    emit(_state.copyWith(volumePercent: nextVol));
  }

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}

class _FakeMdnsService implements MdnsService {
  final StreamController<List<DiscoveredHost>> _controller =
      StreamController<List<DiscoveredHost>>.broadcast();
  List<DiscoveredHost> _hosts = const <DiscoveredHost>[];

  void emitHosts(List<DiscoveredHost> hosts) {
    _hosts = List<DiscoveredHost>.unmodifiable(hosts);
    _controller.add(_hosts);
  }

  @override
  List<DiscoveredHost> get discoveredHosts => _hosts;

  @override
  Stream<List<DiscoveredHost>> get discoveredHostsStream => _controller.stream;

  @override
  Future<void> startBroadcast({
    required String serverId,
    required String serverName,
    required int port,
    required String fingerprintPrefix,
  }) async {}

  @override
  Future<void> stopBroadcast() async {}

  @override
  Future<void> startDiscovery() async {}

  @override
  Future<void> stopDiscovery() async {}

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}

Future<
  ({
    Directory dir,
    ZyncStorage storage,
    _FakeMediaController media,
    ZyncMeshNode node,
    int port,
  })
>
_createStartedNode({
  required String id,
  required String name,
  required String platform,
  required MediaState initialState,
  MdnsService? mdnsService,
  bool enableMdns = false,
  List<PairedPeerRecord> seedPeers = const <PairedPeerRecord>[],
}) async {
  final dir = await Directory.systemTemp.createTemp('zync_mesh_${id}_');
  final storage = ZyncStorage(baseDirectory: dir);
  final identity = DeviceIdentity(deviceId: id, deviceName: name);
  await storage.saveIdentity(identity);
  if (seedPeers.isNotEmpty) {
    await storage.savePairedPeers(seedPeers);
  }
  final tls = await const TlsIdentityManager().loadOrCreate(
    dir,
    commonName: name,
  );
  final media = _FakeMediaController(initialState);
  final node = ZyncMeshNode(
    mediaController: media,
    tlsIdentity: tls,
    storage: storage,
    localIdentity: identity,
    localPlatform: platform,
    mdnsService: mdnsService,
    largerIdDialDelay: const Duration(milliseconds: 120),
    backoffSchedule: const <Duration>[Duration(milliseconds: 100)],
  );
  final port = await node.start(port: 0, enableMdns: enableMdns);
  return (dir: dir, storage: storage, media: media, node: node, port: port);
}

Future<WebSocket> _rawPinnedConnect(
  int port,
  String expectedFingerprint,
) async {
  final httpClient = HttpClient()
    ..badCertificateCallback = (cert, _, _) => constantTimeEquals(
      sha256FingerprintFromDer(cert.der),
      expectedFingerprint,
    );
  return WebSocket.connect(
    'wss://127.0.0.1:$port/ws',
    customClient: httpClient,
  );
}

MediaState _sampleState(String title, {List<int>? art}) {
  return MediaState(
    title: title,
    artist: 'Artist',
    status: PlaybackStatus.playing,
    position: const Duration(seconds: 12),
    duration: const Duration(minutes: 3),
    updatedAtUtc: null,
    artworkBytes: art == null ? null : Uint8List.fromList(art),
    volumePercent: 50,
    capabilities: const MediaCapabilities(
      canPlay: true,
      canPause: true,
      canSkipNext: true,
      canSkipPrevious: true,
      canSeek: true,
    ),
  );
}

Future<void> _waitForPeers(
  ZyncMeshNode node,
  bool Function(List<MeshPeerState>) predicate, {
  Duration timeout = const Duration(seconds: 5),
  String label = '',
  List<String>? logs,
}) async {
  if (predicate(node.peers)) {
    return;
  }
  await node.peersStream
      .firstWhere(predicate)
      .timeout(
        timeout,
        onTimeout: () {
          final snapshot = node.peers
              .map(
                (p) =>
                    '${p.peer.deviceId}:${p.status.name}'
                    '(${p.peer.lastHost}:${p.peer.port})',
              )
              .join(', ');
          final logTail = logs == null || logs.isEmpty
              ? '(no logs)'
              : logs.reversed.take(12).toList().reversed.join(' | ');
          throw TimeoutException(
            'Timed out waiting for [$label] on ${node.localIdentity.deviceId}. '
            'peers=[$snapshot] logs=[$logTail]',
            timeout,
          );
        },
      );
}

void main() {
  test('full-mesh nodes reject unauth, pair bidirectionally, deduplicate reconnects, and enforce revocation', () async {
    final a = await _createStartedNode(
      id: 'node-a',
      name: 'Desktop A',
      platform: 'windows',
      initialState: _sampleState('Song A', art: <int>[137, 80, 78, 71]),
    );
    final b = await _createStartedNode(
      id: 'node-b',
      name: 'Phone B',
      platform: 'android',
      initialState: _sampleState('Song B'),
    );
    final c = await _createStartedNode(
      id: 'node-c',
      name: 'Phone C',
      platform: 'android',
      initialState: _sampleState('Song C'),
    );

    addTearDown(() async {
      await a.node.dispose();
      await b.node.dispose();
      await c.node.dispose();
      await a.media.dispose();
      await b.media.dispose();
      await c.media.dispose();
      await a.dir.delete(recursive: true);
      await b.dir.delete(recursive: true);
      await c.dir.delete(recursive: true);
    });

    // 1. Unauthenticated socket sending command must be rejected.
    final unauthSocket = await _rawPinnedConnect(
      a.port,
      a.node.tlsIdentity.fingerprintSha256,
    );
    final unauthCompleter = Completer<String>();
    unauthSocket.listen((dynamic data) {
      if (data is String && !unauthCompleter.isCompleted) {
        unauthCompleter.complete(data);
      }
    });
    unauthSocket.add(
      const MediaCommandMessage(action: RemoteMediaAction.pause).encode(),
    );
    final unauthReply = decodeZyncMessage(
      await unauthCompleter.future.timeout(const Duration(seconds: 3)),
    );
    expect(unauthReply, isA<ErrorMessage>());
    expect((unauthReply as ErrorMessage).code, 'unauthorized');
    expect(a.media.commands, isEmpty);
    await unauthSocket.close();

    // 2. Wrong fingerprint and wrong pairing code are rejected.
    final sessionA = a.node.startPairingSession();
    await expectLater(
      b.node.pairWithPeer(
        host: '127.0.0.1',
        port: a.port,
        pairingCode: sessionA.code,
        expectedFingerprintSha256: 'f' * 64,
      ),
      throwsA(isA<HandshakeException>()),
    );
    final wrongCode = sessionA.code == '000000' ? '111111' : '000000';
    await expectLater(
      b.node.pairWithPeer(
        host: '127.0.0.1',
        port: a.port,
        pairingCode: wrongCode,
        expectedFingerprintSha256: a.node.tlsIdentity.fingerprintSha256,
      ),
      throwsA(isA<StateError>()),
    );

    // 3. Pair B -> A, then C -> A only; A automatically introduces B <-> C.
    await b.node.pairWithPeer(
      host: '127.0.0.1',
      port: a.port,
      pairingCode: sessionA.code,
      expectedFingerprintSha256: a.node.tlsIdentity.fingerprintSha256,
    );

    final sessionA2 = a.node.startPairingSession();
    await c.node.pairWithPeer(
      host: '127.0.0.1',
      port: a.port,
      pairingCode: sessionA2.code,
      expectedFingerprintSha256: a.node.tlsIdentity.fingerprintSha256,
    );

    await _waitForPeers(
      b.node,
      (list) =>
          list.any(
            (p) =>
                p.peer.deviceId == 'node-a' &&
                p.media?.state.artworkBytes != null,
          ) &&
          list.any(
            (p) =>
                p.peer.deviceId == 'node-c' &&
                p.status == PeerConnectionStatus.connected &&
                p.media?.state.title == 'Song C',
          ),
    );
    await _waitForPeers(
      c.node,
      (list) => list.any(
        (p) =>
            p.peer.deviceId == 'node-b' &&
            p.status == PeerConnectionStatus.connected &&
            p.media?.state.title == 'Song B',
      ),
    );
    await _waitForPeers(
      a.node,
      (list) => list.any(
        (p) => p.peer.deviceId == 'node-b' && p.media?.state.title == 'Song B',
      ),
    );

    // Verify all peers have live state & artwork.
    expect(
      b.node.peers
          .firstWhere((p) => p.peer.deviceId == 'node-a')
          .media
          ?.state
          .artworkBytes,
      Uint8List.fromList(<int>[137, 80, 78, 71]),
    );
    expect(
      a.node.peers
          .firstWhere((p) => p.peer.deviceId == 'node-b')
          .media
          ?.state
          .title,
      'Song B',
    );
    expect(
      b.node.peers
          .firstWhere((p) => p.peer.deviceId == 'node-c')
          .media
          ?.state
          .title,
      'Song C',
    );

    // 4. Bidirectional control across all pairs (A -> B, B -> A, C -> B, B -> C).
    expect(await a.node.sendCommand('node-b', RemoteMediaAction.pause), isTrue);
    expect(await b.node.sendCommand('node-a', RemoteMediaAction.pause), isTrue);
    expect(
      await c.node.sendCommand(
        'node-b',
        RemoteMediaAction.seek,
        position: const Duration(seconds: 45),
      ),
      isTrue,
    );
    expect(await b.node.sendCommand('node-c', RemoteMediaAction.next), isTrue);
    expect(
      await a.node.sendCommand('node-b', RemoteMediaAction.volumeUp),
      isTrue,
    );
    expect(
      await c.node.sendCommand('node-b', RemoteMediaAction.volumeDown),
      isTrue,
    );
    await Future<void>.delayed(const Duration(milliseconds: 200));

    expect(
      b.media.commands,
      containsAll(<String>['pause', 'seek:45000', 'volumeUp', 'volumeDown']),
    );
    expect(a.media.commands, contains('pause'));
    expect(c.media.commands, contains('next'));

    // 5. Stop & restart B on same port -> mesh auto-reconnects & deduplicates.
    await b.node.stop();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(
      a.node.peers.firstWhere((p) => p.peer.deviceId == 'node-b').status,
      isNot(PeerConnectionStatus.connected),
    );

    await b.node.start(port: b.port, enableMdns: false);
    await _waitForPeers(
      b.node,
      (list) =>
          list.length == 2 &&
          list.every((p) => p.status == PeerConnectionStatus.connected),
    );
    await _waitForPeers(
      a.node,
      (list) => list.any(
        (p) =>
            p.peer.deviceId == 'node-b' &&
            p.status == PeerConnectionStatus.connected,
      ),
    );
    expect(
      a.node.peers.firstWhere((p) => p.peer.deviceId == 'node-b').status,
      PeerConnectionStatus.connected,
    );
    expect(await b.node.sendCommand('node-a', RemoteMediaAction.play), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(a.media.commands, contains('play'));

    // 6. A revokes B -> B becomes revoked while A <-> C and B <-> C survive.
    await a.node.revokePeer('node-b');
    await _waitForPeers(
      b.node,
      (list) => list.any(
        (p) =>
            p.peer.deviceId == 'node-a' &&
            p.status == PeerConnectionStatus.revoked,
      ),
    );

    expect(a.node.peers.any((p) => p.peer.deviceId == 'node-b'), isFalse);
    expect(
      a.node.peers.firstWhere((p) => p.peer.deviceId == 'node-c').status,
      PeerConnectionStatus.connected,
    );
    expect(
      b.node.peers.firstWhere((p) => p.peer.deviceId == 'node-c').status,
      PeerConnectionStatus.connected,
    );

    // Reconnecting C does not re-introduce revoked B back to A.
    await c.node.stop();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await c.node.start(port: c.port, enableMdns: false);
    await _waitForPeers(
      c.node,
      (list) =>
          list.any(
            (p) =>
                p.peer.deviceId == 'node-a' &&
                p.status == PeerConnectionStatus.connected,
          ) &&
          list.any(
            (p) =>
                p.peer.deviceId == 'node-b' &&
                p.status == PeerConnectionStatus.connected,
          ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(a.node.peers.any((p) => p.peer.deviceId == 'node-b'), isFalse);
  });

  test(
    '4-node transitive full mesh propagates peers and bidirectional control',
    () async {
      final a = await _createStartedNode(
        id: 'm-a',
        name: 'Node A',
        platform: 'windows',
        initialState: _sampleState('Track A'),
      );
      final b = await _createStartedNode(
        id: 'm-b',
        name: 'Node B',
        platform: 'android',
        initialState: _sampleState('Track B'),
      );
      final c = await _createStartedNode(
        id: 'm-c',
        name: 'Node C',
        platform: 'android',
        initialState: _sampleState('Track C'),
      );
      final d = await _createStartedNode(
        id: 'm-d',
        name: 'Node D',
        platform: 'linux',
        initialState: _sampleState('Track D'),
      );

      addTearDown(() async {
        await a.node.dispose();
        await b.node.dispose();
        await c.node.dispose();
        await d.node.dispose();
        await a.media.dispose();
        await b.media.dispose();
        await c.media.dispose();
        await d.media.dispose();
        await a.dir.delete(recursive: true);
        await b.dir.delete(recursive: true);
        await c.dir.delete(recursive: true);
        await d.dir.delete(recursive: true);
      });

      final sA1 = a.node.startPairingSession();
      await b.node.pairWithPeer(
        host: '127.0.0.1',
        port: a.port,
        pairingCode: sA1.code,
        expectedFingerprintSha256: a.node.tlsIdentity.fingerprintSha256,
      );

      final sA2 = a.node.startPairingSession();
      await c.node.pairWithPeer(
        host: '127.0.0.1',
        port: a.port,
        pairingCode: sA2.code,
        expectedFingerprintSha256: a.node.tlsIdentity.fingerprintSha256,
      );

      await _waitForPeers(
        b.node,
        (list) => list.any(
          (p) =>
              p.peer.deviceId == 'm-c' &&
              p.status == PeerConnectionStatus.connected,
        ),
      );

      // D pairs ONLY with C and should automatically link with A and B as well.
      final sC = c.node.startPairingSession();
      await d.node.pairWithPeer(
        host: '127.0.0.1',
        port: c.port,
        pairingCode: sC.code,
        expectedFingerprintSha256: c.node.tlsIdentity.fingerprintSha256,
      );

      for (final entry in [a, b, c, d]) {
        await _waitForPeers(
          entry.node,
          (list) =>
              list.length == 3 &&
              list.every((p) => p.status == PeerConnectionStatus.connected),
          timeout: const Duration(seconds: 8),
        );
      }

      expect(await d.node.sendCommand('m-a', RemoteMediaAction.pause), isTrue);
      expect(await a.node.sendCommand('m-d', RemoteMediaAction.next), isTrue);
      expect(
        await d.node.sendCommand('m-b', RemoteMediaAction.previous),
        isTrue,
      );
      expect(await b.node.sendCommand('m-d', RemoteMediaAction.pause), isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 150));

      expect(a.media.commands, contains('pause'));
      expect(b.media.commands, contains('previous'));
      expect(d.media.commands, containsAll(<String>['next', 'pause']));
    },
  );

  test('rankLocalIpv4Candidates prioritizes Wi-Fi/LAN RFC1918 over cellular/VPN/virtual', () {
    final ranked = ZyncMeshNode.rankLocalIpv4Candidates(
      const <({String interfaceName, String address})>[
        (interfaceName: 'rmnet_data0', address: '10.50.1.2'),
        (interfaceName: 'tun0', address: '10.8.0.2'),
        (interfaceName: 'vEthernet (WSL)', address: '172.20.0.1'),
        (interfaceName: 'p2p-wlan0-0', address: '192.168.49.1'),
        (interfaceName: 'wlan0', address: '192.168.1.42'),
      ],
    );
    expect(ranked.first, '192.168.1.42');
    expect(ranked, hasLength(5));
  });

  test(
    'pairWithPeer succeeds via fallbackHosts and fails fast on ErrorMessage',
    () async {
      final hostNode = await _createStartedNode(
        id: 'fb-host',
        name: 'Fallback Host',
        platform: 'android',
        initialState: _sampleState('Song'),
      );
      final clientNode = await _createStartedNode(
        id: 'fb-client',
        name: 'Fallback Client',
        platform: 'android',
        initialState: _sampleState('Song 2'),
      );
      addTearDown(() async {
        await hostNode.node.dispose();
        await clientNode.node.dispose();
        await hostNode.media.dispose();
        await clientNode.media.dispose();
        await hostNode.dir.delete(recursive: true);
        await clientNode.dir.delete(recursive: true);
      });

      // Reserve an unused port so the primary endpoint refuses immediately.
      final tempServer = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      final deadPort = tempServer.port;
      await tempServer.close();

      // 1. Verify fast error completion when server sends ErrorMessage.
      final errorServer = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv4,
        0,
        hostNode.node.tlsIdentity.toServerSecurityContext(),
      );
      addTearDown(() => errorServer.close(force: true));
      errorServer.listen((req) async {
        final ws = await WebSocketTransformer.upgrade(req);
        ws.listen((_) {
          ws.add(const ErrorMessage(code: 'bad_req', message: 'boom').encode());
        });
      });

      final sw = Stopwatch()..start();
      await expectLater(
        clientNode.node.pairWithPeer(
          host: '127.0.0.1',
          port: errorServer.port,
          pairingCode: '123456',
          expectedFingerprintSha256:
              hostNode.node.tlsIdentity.fingerprintSha256,
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('boom'),
          ),
        ),
      );
      sw.stop();
      expect(sw.elapsed, lessThan(const Duration(seconds: 3)));

      // 2. Verify fallbackHosts succeeds when primary host fails.
      final session = hostNode.node.startPairingSession();
      final paired = await clientNode.node.pairWithPeer(
        host: '198.51.100.1',
        port: hostNode.port,
        pairingCode: session.code,
        expectedFingerprintSha256: hostNode.node.tlsIdentity.fingerprintSha256,
        fallbackHosts: const <String>['127.0.0.1'],
      );
      expect(paired.deviceId, 'fb-host');
      expect(paired.lastHost, '127.0.0.1');
      expect(deadPort, greaterThan(0));
    },
  );

  test('leaveMesh notifies peers, removes self cleanly, preserves remaining mesh, and allows rejoining', () async {
    final a = await _createStartedNode(
      id: 'lv-a',
      name: 'Node A',
      platform: 'windows',
      initialState: _sampleState('Track A'),
    );
    final b = await _createStartedNode(
      id: 'lv-b',
      name: 'Node B',
      platform: 'android',
      initialState: _sampleState('Track B'),
    );
    final c = await _createStartedNode(
      id: 'lv-c',
      name: 'Node C',
      platform: 'android',
      initialState: _sampleState('Track C'),
    );

    final logsA = <String>[];
    final logsB = <String>[];
    final logsC = <String>[];
    final subA = a.node.logStream.listen(logsA.add);
    final subB = b.node.logStream.listen(logsB.add);
    final subC = c.node.logStream.listen(logsC.add);

    addTearDown(() async {
      await subA.cancel();
      await subB.cancel();
      await subC.cancel();
      await a.node.dispose();
      await b.node.dispose();
      await c.node.dispose();
      await a.media.dispose();
      await b.media.dispose();
      await c.media.dispose();
      await a.dir.delete(recursive: true);
      await b.dir.delete(recursive: true);
      await c.dir.delete(recursive: true);
    });

    final sA1 = a.node.startPairingSession();
    await b.node.pairWithPeer(
      host: '127.0.0.1',
      port: a.port,
      pairingCode: sA1.code,
      expectedFingerprintSha256: a.node.tlsIdentity.fingerprintSha256,
    );
    final sA2 = a.node.startPairingSession();
    await c.node.pairWithPeer(
      host: '127.0.0.1',
      port: a.port,
      pairingCode: sA2.code,
      expectedFingerprintSha256: a.node.tlsIdentity.fingerprintSha256,
    );

    for (final (name, entry, logs) in [
      ('a', a, logsA),
      ('b', b, logsB),
      ('c', c, logsC),
    ]) {
      await _waitForPeers(
        entry.node,
        (list) =>
            list.length == 2 &&
            list.every((p) => p.status == PeerConnectionStatus.connected),
        label: 'initial-mesh-$name',
        logs: logs,
      );
    }

    // C leaves the network voluntarily.
    await c.node.leaveMesh();
    expect(c.node.peers, isEmpty);

    await _waitForPeers(
      a.node,
      (list) =>
          list.length == 1 &&
          list.first.peer.deviceId == 'lv-b' &&
          list.first.status == PeerConnectionStatus.connected,
      label: 'after-leave-a',
      logs: logsA,
    );
    await _waitForPeers(
      b.node,
      (list) =>
          list.length == 1 &&
          list.first.peer.deviceId == 'lv-a' &&
          list.first.status == PeerConnectionStatus.connected,
      label: 'after-leave-b',
      logs: logsB,
    );

    // Remaining A <-> B mesh continues working.
    expect(await a.node.sendCommand('lv-b', RemoteMediaAction.pause), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(b.media.commands, contains('pause'));

    // C can rejoin cleanly via A and is automatically re-introduced to B.
    final sA3 = a.node.startPairingSession();
    await c.node.pairWithPeer(
      host: '127.0.0.1',
      port: a.port,
      pairingCode: sA3.code,
      expectedFingerprintSha256: a.node.tlsIdentity.fingerprintSha256,
    );

    for (final (name, entry, logs) in [
      ('a', a, logsA),
      ('b', b, logsB),
      ('c', c, logsC),
    ]) {
      await _waitForPeers(
        entry.node,
        (list) =>
            list.length == 2 &&
            list.every((p) => p.status == PeerConnectionStatus.connected),
        timeout: const Duration(seconds: 8),
        label: 'rejoin-mesh-$name',
        logs: logs,
      );
    }
  });

  test('mesh introduction heals stale offline peer record with mismatched secret', () async {
    final a = await _createStartedNode(
      id: 'heal-a',
      name: 'Node A',
      platform: 'windows',
      initialState: _sampleState('A'),
    );
    final c = await _createStartedNode(
      id: 'heal-c',
      name: 'Node C',
      platform: 'linux',
      initialState: _sampleState('C'),
    );
    // Pre-seed B with a stale offline record for C holding an outdated secret.
    final b = await _createStartedNode(
      id: 'heal-b',
      name: 'Node B',
      platform: 'android',
      initialState: _sampleState('B'),
      seedPeers: <PairedPeerRecord>[
        PairedPeerRecord(
          deviceId: 'heal-c',
          deviceName: 'Node C',
          platform: 'linux',
          certFingerprintSha256: c.node.tlsIdentity.fingerprintSha256,
          sharedSecret: 'stale-outdated-secret',
          lastHost: '127.0.0.1',
          port: c.port,
          pairedAtUtc: DateTime.now().toUtc(),
        ),
      ],
    );

    addTearDown(() async {
      await a.node.dispose();
      await b.node.dispose();
      await c.node.dispose();
      await a.media.dispose();
      await b.media.dispose();
      await c.media.dispose();
      await a.dir.delete(recursive: true);
      await b.dir.delete(recursive: true);
      await c.dir.delete(recursive: true);
    });

    final s1 = a.node.startPairingSession();
    await b.node.pairWithPeer(
      host: '127.0.0.1',
      port: a.port,
      pairingCode: s1.code,
      expectedFingerprintSha256: a.node.tlsIdentity.fingerprintSha256,
    );

    final s2 = a.node.startPairingSession();
    await c.node.pairWithPeer(
      host: '127.0.0.1',
      port: a.port,
      pairingCode: s2.code,
      expectedFingerprintSha256: a.node.tlsIdentity.fingerprintSha256,
    );

    for (final entry in [a, b, c]) {
      await _waitForPeers(
        entry.node,
        (list) =>
            list.length == 2 &&
            list.every((p) => p.status == PeerConnectionStatus.connected),
        timeout: const Duration(seconds: 8),
        label: 'heal-${entry.node.localIdentity.deviceId}',
      );
    }

    expect(await b.node.sendCommand('heal-c', RemoteMediaAction.pause), isTrue);
    expect(await c.node.sendCommand('heal-b', RemoteMediaAction.next), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(c.media.commands, contains('pause'));
    expect(b.media.commands, contains('next'));
  });

  test('mDNS does not overwrite connected peer lastHost but updates disconnected peer', () async {
    final mdnsA = _FakeMdnsService();
    final a = await _createStartedNode(
      id: 'mdns-a',
      name: 'Node A',
      platform: 'windows',
      initialState: _sampleState('A'),
      mdnsService: mdnsA,
      enableMdns: true,
    );
    final b = await _createStartedNode(
      id: 'mdns-b',
      name: 'Node B',
      platform: 'android',
      initialState: _sampleState('B'),
    );

    addTearDown(() async {
      await a.node.dispose();
      await b.node.dispose();
      await a.media.dispose();
      await b.media.dispose();
      await mdnsA.dispose();
      await a.dir.delete(recursive: true);
      await b.dir.delete(recursive: true);
    });

    final s = a.node.startPairingSession();
    await b.node.pairWithPeer(
      host: '127.0.0.1',
      port: a.port,
      pairingCode: s.code,
      expectedFingerprintSha256: a.node.tlsIdentity.fingerprintSha256,
    );
    await _waitForPeers(
      a.node,
      (list) => list.any(
        (p) =>
            p.peer.deviceId == 'mdns-b' &&
            p.status == PeerConnectionStatus.connected,
      ),
    );

    // Emit a bogus/virtual mDNS address while B is connected -> lastHost must stay 127.0.0.1.
    mdnsA.emitHosts(<DiscoveredHost>[
      DiscoveredHost(
        serverId: 'mdns-b',
        serverName: 'Node B',
        host: '192.168.56.1',
        port: b.port,
        fingerprintPrefix: b.node.tlsIdentity.fingerprintSha256.substring(
          0,
          12,
        ),
      ),
    ]);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(
      a.node.peers.firstWhere((p) => p.peer.deviceId == 'mdns-b').peer.lastHost,
      '127.0.0.1',
    );

    // Disconnect B -> mDNS update SHOULD now replace lastHost.
    await b.node.stop();
    await _waitForPeers(
      a.node,
      (list) =>
          list.firstWhere((p) => p.peer.deviceId == 'mdns-b').status !=
          PeerConnectionStatus.connected,
    );
    mdnsA.emitHosts(<DiscoveredHost>[
      DiscoveredHost(
        serverId: 'mdns-b',
        serverName: 'Node B',
        host: '192.168.56.2',
        port: b.port,
        fingerprintPrefix: b.node.tlsIdentity.fingerprintSha256.substring(
          0,
          12,
        ),
      ),
    ]);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(
      a.node.peers.firstWhere((p) => p.peer.deviceId == 'mdns-b').peer.lastHost,
      '192.168.56.2',
    );
  });

  test('PeerIntroduceMessage round-trips alternateHosts and _dialPeer uses alternate host', () async {
    const encoded = PeerIntroduceMessage(
      introId: 'intro-1',
      deviceId: 'dev-1',
      deviceName: 'Dev 1',
      platform: 'windows',
      certFingerprintSha256: 'abc',
      sharedSecret: 'secret',
      listenPort: 47832,
      host: '192.168.0.10',
      alternateHosts: <String>['10.0.0.5', '172.20.10.2'],
      introducedBy: 'hub',
      initiateDial: true,
    );
    final decoded = decodeZyncMessage(encoded.encode());
    expect(decoded, isA<PeerIntroduceMessage>());
    expect((decoded as PeerIntroduceMessage).alternateHosts, <String>[
      '10.0.0.5',
      '172.20.10.2',
    ]);

    final mdnsA = _FakeMdnsService();
    final a = await _createStartedNode(
      id: 'alt-a',
      name: 'Node A',
      platform: 'windows',
      initialState: _sampleState('A'),
      mdnsService: mdnsA,
      enableMdns: true,
    );
    final b = await _createStartedNode(
      id: 'alt-b',
      name: 'Node B',
      platform: 'android',
      initialState: _sampleState('B'),
    );
    final mdnsC = _FakeMdnsService();
    final c = await _createStartedNode(
      id: 'alt-c',
      name: 'Node C',
      platform: 'linux',
      initialState: _sampleState('C'),
      mdnsService: mdnsC,
      enableMdns: true,
    );

    addTearDown(() async {
      await a.node.dispose();
      await b.node.dispose();
      await c.node.dispose();
      await a.media.dispose();
      await b.media.dispose();
      await c.media.dispose();
      await mdnsA.dispose();
      await mdnsC.dispose();
      await a.dir.delete(recursive: true);
      await b.dir.delete(recursive: true);
      await c.dir.delete(recursive: true);
    });

    final s1 = a.node.startPairingSession();
    await b.node.pairWithPeer(
      host: '127.0.0.1',
      port: a.port,
      pairingCode: s1.code,
      expectedFingerprintSha256: a.node.tlsIdentity.fingerprintSha256,
    );
    await _waitForPeers(
      a.node,
      (list) => list.any(
        (p) =>
            p.peer.deviceId == 'alt-b' &&
            p.status == PeerConnectionStatus.connected,
      ),
    );

    // Advertise reachable 127.0.0.1 via mDNS for B on C, then test direct alternate dialing.
    mdnsC.emitHosts(<DiscoveredHost>[
      DiscoveredHost(
        serverId: 'alt-b',
        serverName: 'Node B',
        host: '127.0.0.1',
        port: b.port,
        fingerprintPrefix: b.node.tlsIdentity.fingerprintSha256.substring(
          0,
          12,
        ),
      ),
    ]);

    final s2 = a.node.startPairingSession();
    await c.node.pairWithPeer(
      host: '127.0.0.1',
      port: a.port,
      pairingCode: s2.code,
      expectedFingerprintSha256: a.node.tlsIdentity.fingerprintSha256,
    );

    for (final entry in [a, b, c]) {
      await _waitForPeers(
        entry.node,
        (list) =>
            list.length == 2 &&
            list.every((p) => p.status == PeerConnectionStatus.connected),
        timeout: const Duration(seconds: 8),
        label: 'alt-${entry.node.localIdentity.deviceId}',
      );
    }

    // Force C to forget B's connection and dial B with an unreachable primary host
    // while mDNS still advertises 127.0.0.1 as alternate.
    final bRecord = c.node.peers
        .firstWhere((p) => p.peer.deviceId == 'alt-b')
        .peer;
    await c.node.stop();
    await c.storage.savePairedPeers(<PairedPeerRecord>[
      bRecord.copyWith(lastHost: '192.0.2.1'),
    ]);
    await c.node.start(port: c.port, enableMdns: true);
    mdnsC.emitHosts(<DiscoveredHost>[
      DiscoveredHost(
        serverId: 'alt-b',
        serverName: 'Node B',
        host: '127.0.0.1',
        port: b.port,
        fingerprintPrefix: b.node.tlsIdentity.fingerprintSha256.substring(
          0,
          12,
        ),
      ),
    ]);

    await _waitForPeers(
      c.node,
      (list) => list.any(
        (p) =>
            p.peer.deviceId == 'alt-b' &&
            p.status == PeerConnectionStatus.connected &&
            p.peer.lastHost == '127.0.0.1',
      ),
      timeout: const Duration(seconds: 8),
      label: 'alt-dial-fallback',
    );
  });

  test(
    'rankLocalIpv4Candidates deprioritizes VirtualBox, ZeroTier, and OpenVPN',
    () {
      final ranked = ZyncMeshNode.rankLocalIpv4Candidates(
        const <({String interfaceName, String address})>[
          (
            interfaceName: 'VirtualBox Host-Only Network',
            address: '192.168.56.1',
          ),
          (interfaceName: 'ZeroTier One [abc123]', address: '10.147.20.5'),
          (interfaceName: 'OpenVPN Data Channel Offload', address: '10.8.0.6'),
          (interfaceName: 'Wi-Fi', address: '192.168.0.25'),
        ],
      );
      expect(ranked.first, '192.168.0.25');
      expect(ranked, hasLength(4));
    },
  );
}
