import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zync/core/security/pairing_payload.dart';
import 'package:zync/core/security/tls_identity.dart';

void main() {
  group('TlsIdentityManager', () {
    test(
      'generates, persists, and reloads identical TLS fingerprint',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('zync_tls_test_');
        addTearDown(() => tempDir.delete(recursive: true));

        const manager = TlsIdentityManager();
        final created = await manager.loadOrCreate(
          tempDir,
          commonName: 'TestHost',
        );
        expect(created.fingerprintSha256, matches(RegExp(r'^[0-9a-f]{64}$')));
        expect(created.certPem, contains('BEGIN CERTIFICATE'));

        final reloaded = await manager.loadOrCreate(
          tempDir,
          commonName: 'TestHost',
        );
        expect(reloaded.fingerprintSha256, created.fingerprintSha256);
        expect(reloaded.certPem, created.certPem);
        expect(reloaded.keyPem, created.keyPem);
      },
    );

    test('binds HttpServer.bindSecure and pins SHA-256 fingerprint', () async {
      final tempDir = await Directory.systemTemp.createTemp('zync_tls_bind_');
      addTearDown(() => tempDir.delete(recursive: true));

      final identity = await const TlsIdentityManager().loadOrCreate(tempDir);
      final server = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv4,
        0,
        identity.toServerSecurityContext(),
      );
      addTearDown(() => server.close(force: true));

      server.listen((request) {
        request.response
          ..statusCode = HttpStatus.ok
          ..write('ok');
        request.response.close();
      });

      // Matching fingerprint succeeds.
      final goodClient = HttpClient()
        ..badCertificateCallback = (cert, _, _) => constantTimeEquals(
          sha256FingerprintFromDer(cert.der),
          identity.fingerprintSha256,
        );
      addTearDown(() => goodClient.close(force: true));

      final req = await goodClient.getUrl(
        Uri.parse('https://127.0.0.1:${server.port}/'),
      );
      final res = await req.close();
      expect(res.statusCode, HttpStatus.ok);

      // Mismatched fingerprint is rejected.
      final badClient = HttpClient()
        ..badCertificateCallback = (cert, _, _) =>
            constantTimeEquals(sha256FingerprintFromDer(cert.der), '0' * 64);
      addTearDown(() => badClient.close(force: true));

      await expectLater(
        badClient.getUrl(Uri.parse('https://127.0.0.1:${server.port}/')),
        throwsA(isA<HandshakeException>()),
      );
    });
  });

  group('PairingPayload', () {
    test('round-trips QR URI and rejects invalid fields', () {
      final fp = 'a' * 64;
      final payload = PairingPayload(
        host: '192.168.1.42',
        port: 47832,
        code: '042918',
        fingerprintSha256: fp,
        serverId: 'server-1',
        serverName: 'Studio PC',
      );

      final parsed = PairingPayload.parse(payload.toQrString());
      expect(parsed.host, '192.168.1.42');
      expect(parsed.port, 47832);
      expect(parsed.code, '042918');
      expect(parsed.fingerprintSha256, fp);
      expect(parsed.serverId, 'server-1');
      expect(parsed.serverName, 'Studio PC');

      expect(
        () => PairingPayload.parse('https://example.com'),
        throwsFormatException,
      );
      expect(
        () => PairingPayload.parse(
          'zync://pair?v=1&h=1.2.3.4&p=47832&c=123&fp=$fp&id=s1',
        ),
        throwsFormatException,
      );
    });
  });
}
