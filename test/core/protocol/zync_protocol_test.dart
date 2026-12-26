import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zync/core/media/media_models.dart';
import 'package:zync/core/protocol/zync_protocol.dart';

void main() {
  group('ZyncProtocol v1 (mesh)', () {
    test('round-trips pairing, auth, state, command, revoked, and error', () {
      const pairReq = PairRequestMessage(
        pairingCode: '123456',
        deviceId: 'dev-1',
        deviceName: 'Pixel',
        platform: 'android',
        certFingerprintSha256:
            'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        listenPort: 47832,
        host: '192.168.1.20',
      );
      final decodedPairReq =
          decodeZyncMessage(pairReq.encode()) as PairRequestMessage;
      expect(decodedPairReq.pairingCode, '123456');
      expect(decodedPairReq.platform, 'android');
      expect(decodedPairReq.listenPort, 47832);
      expect(decodedPairReq.host, '192.168.1.20');

      const pairResp = PairResponseMessage(
        accepted: true,
        serverId: 'srv-1',
        serverName: 'WinBox',
        platform: 'windows',
        certFingerprintSha256:
            'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
        listenPort: 47832,
        authToken: 'secret-token',
      );
      final decodedPairResp =
          decodeZyncMessage(pairResp.encode()) as PairResponseMessage;
      expect(decodedPairResp.accepted, isTrue);
      expect(decodedPairResp.platform, 'windows');
      expect(decodedPairResp.listenPort, 47832);
      expect(decodedPairResp.authToken, 'secret-token');

      const authMsg = AuthMessage(
        deviceId: 'dev-1',
        deviceName: 'Pixel',
        authToken: 'secret-token',
        listenPort: 47832,
      );
      final decodedAuth = decodeZyncMessage(authMsg.encode()) as AuthMessage;
      expect(decodedAuth.deviceId, 'dev-1');
      expect(decodedAuth.listenPort, 47832);

      const authResp = AuthResponseMessage(
        accepted: true,
        serverId: 'srv-1',
        serverName: 'WinBox',
      );
      expect(
        (decodeZyncMessage(authResp.encode()) as AuthResponseMessage).accepted,
        isTrue,
      );

      final stateMsg = MediaStateMessage(
        deviceId: 'srv-1',
        deviceName: 'WinBox',
        media: MediaState(
          title: 'Track',
          artist: 'Artist',
          status: PlaybackStatus.playing,
          position: const Duration(seconds: 15),
          duration: const Duration(minutes: 3),
          updatedAtUtc: DateTime.utc(2026, 12, 17, 18, 0, 0),
          artworkBytes: Uint8List.fromList(<int>[1, 2, 3, 4]),
          volumePercent: 65,
          capabilities: const MediaCapabilities(
            canPlay: true,
            canPause: true,
            canSkipNext: true,
            canSkipPrevious: true,
            canSeek: true,
          ),
        ),
      );
      final decodedState =
          decodeZyncMessage(stateMsg.encode()) as MediaStateMessage;
      expect(decodedState.media, stateMsg.media);

      const cmdMsg = MediaCommandMessage(
        action: RemoteMediaAction.seek,
        targetDeviceId: 'srv-1',
        positionMs: 45000,
      );
      final decodedCmd =
          decodeZyncMessage(cmdMsg.encode()) as MediaCommandMessage;
      expect(decodedCmd.action, RemoteMediaAction.seek);
      expect(decodedCmd.positionMs, 45000);

      const volUpCmd = MediaCommandMessage(
        action: RemoteMediaAction.volumeUp,
        targetDeviceId: 'srv-1',
      );
      expect(
        (decodeZyncMessage(volUpCmd.encode()) as MediaCommandMessage).action,
        RemoteMediaAction.volumeUp,
      );
      const volDownCmd = MediaCommandMessage(
        action: RemoteMediaAction.volumeDown,
        targetDeviceId: 'srv-1',
      );
      expect(
        (decodeZyncMessage(volDownCmd.encode()) as MediaCommandMessage).action,
        RemoteMediaAction.volumeDown,
      );

      const revokedMsg = RevokedMessage(reason: 'revoked');
      expect(
        (decodeZyncMessage(revokedMsg.encode()) as RevokedMessage).reason,
        'revoked',
      );

      const errorMsg = ErrorMessage(code: 'unauthorized', message: 'Denied');
      expect(
        (decodeZyncMessage(errorMsg.encode()) as ErrorMessage).code,
        'unauthorized',
      );

      const introMsg = PeerIntroduceMessage(
        introId: 'intro-1',
        deviceId: 'dev-c',
        deviceName: 'Phone C',
        platform: 'android',
        certFingerprintSha256:
            'cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc',
        sharedSecret: 'mesh-secret',
        listenPort: 47832,
        host: '192.168.1.30',
        introducedBy: 'srv-1',
        initiateDial: true,
      );
      final decodedIntro =
          decodeZyncMessage(introMsg.encode()) as PeerIntroduceMessage;
      expect(decodedIntro.introId, 'intro-1');
      expect(decodedIntro.deviceId, 'dev-c');
      expect(decodedIntro.deviceName, 'Phone C');
      expect(decodedIntro.platform, 'android');
      expect(decodedIntro.sharedSecret, 'mesh-secret');
      expect(decodedIntro.listenPort, 47832);
      expect(decodedIntro.host, '192.168.1.30');
      expect(decodedIntro.introducedBy, 'srv-1');
      expect(decodedIntro.initiateDial, isTrue);

      const introAck = PeerIntroduceAckMessage(
        introId: 'intro-1',
        accepted: false,
        reason: 'revoked',
      );
      final decodedAck =
          decodeZyncMessage(introAck.encode()) as PeerIntroduceAckMessage;
      expect(decodedAck.introId, 'intro-1');
      expect(decodedAck.accepted, isFalse);
      expect(decodedAck.reason, 'revoked');

      const peerLeft = PeerLeftMessage(
        deviceId: 'dev-c',
        reason: 'Leaving mesh',
      );
      final decodedLeft =
          decodeZyncMessage(peerLeft.encode()) as PeerLeftMessage;
      expect(decodedLeft.deviceId, 'dev-c');
      expect(decodedLeft.reason, 'Leaving mesh');
    });

    test('rejects unsupported protocol version and invalid seek', () {
      expect(
        () => decodeZyncMessage('{"v":99,"type":"revoked"}'),
        throwsFormatException,
      );
      expect(
        () => decodeZyncMessage('{"v":1,"type":"command","action":"seek"}'),
        throwsFormatException,
      );
    });
  });
}
