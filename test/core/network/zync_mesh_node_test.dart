import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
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
}) async {
  final dir = await Directory.systemTemp.createTemp('zync_mesh_${id}_');
  final storage = ZyncStorage(baseDirectory: dir);
  final identity = DeviceIdentity(deviceId: id, deviceName: name);
  await storage.saveIdentity(identity);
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
    largerIdDialDelay: const Duration(milliseconds: 120),
    backoffSchedule: const <Duration>[Duration(milliseconds: 100)],
  );
  final port = await node.start(port: 0, enableMdns: false);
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
}) async {
  if (predicate(node.peers)) {
    return;
  }
  await node.peersStream.firstWhere(predicate).timeout(timeout);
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

    // 3. Pair 3-node full mesh: B -> A, C -> A, and C -> B (Android <-> Android).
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

    final sessionB = b.node.startPairingSession();
    await c.node.pairWithPeer(
      host: '127.0.0.1',
      port: b.port,
      pairingCode: sessionB.code,
      expectedFingerprintSha256: b.node.tlsIdentity.fingerprintSha256,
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
                p.peer.deviceId == 'node-c' && p.media?.state.title == 'Song C',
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

    // 4. Bidirectional control across all pairs (A -> B, B -> A, C -> B).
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
    await Future<void>.delayed(const Duration(milliseconds: 120));

    expect(b.media.commands, containsAll(<String>['pause', 'seek:45000']));
    expect(a.media.commands, contains('pause'));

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
  });
}
