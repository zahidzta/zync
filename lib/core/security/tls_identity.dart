import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart';
import 'package:crypto/crypto.dart' as crypto;

/// Holds the server's persistent X.509 identity and SHA-256 fingerprint.
class TlsIdentity {
  /// Creates a [TlsIdentity] from PEM strings and lowercase hex [fingerprintSha256].
  const TlsIdentity({
    required this.certPem,
    required this.keyPem,
    required this.fingerprintSha256,
  });

  /// PEM-encoded X.509 certificate.
  final String certPem;

  /// PEM-encoded PKCS#8 private key.
  final String keyPem;

  /// Lowercase 64-character SHA-256 digest of the DER-encoded certificate.
  final String fingerprintSha256;

  /// Builds a Dart [SecurityContext] configured for `HttpServer.bindSecure`.
  SecurityContext toServerSecurityContext() {
    return SecurityContext()
      ..useCertificateChainBytes(utf8.encode(certPem))
      ..usePrivateKeyBytes(utf8.encode(keyPem));
  }
}

/// Computes the lowercase 64-char SHA-256 hex digest of DER certificate bytes.
String sha256FingerprintFromDer(List<int> derBytes) {
  return crypto.sha256.convert(derBytes).toString().toLowerCase();
}

/// Extracts DER bytes from a PEM certificate and returns its SHA-256 hex digest.
String sha256FingerprintFromPem(String certPem) {
  final lines = certPem
      .split(RegExp(r'\r?\n'))
      .map((line) => line.trim())
      .where(
        (line) =>
            line.isNotEmpty &&
            !line.startsWith('-----BEGIN ') &&
            !line.startsWith('-----END '),
      )
      .join();
  final derBytes = base64Decode(lines);
  return sha256FingerprintFromDer(derBytes);
}

/// Normalizes a user-entered fingerprint (strips separators and lowercases).
String normalizeFingerprint(String input) {
  return input.replaceAll(RegExp(r'[^0-9a-fA-F]'), '').toLowerCase();
}

/// Formats the first 12 hex chars of [hexFingerprint] as `ABCD-EF01-2345`.
String formatFingerprintShort(String hexFingerprint) {
  final clean = normalizeFingerprint(hexFingerprint).toUpperCase();
  if (clean.length < 12) {
    return clean;
  }
  return '${clean.substring(0, 4)}-${clean.substring(4, 8)}-${clean.substring(8, 12)}';
}

/// Constant-time string comparison to avoid timing leaks on tokens and codes.
bool constantTimeEquals(String a, String b) {
  final aBytes = utf8.encode(a);
  final bBytes = utf8.encode(b);
  if (aBytes.length != bBytes.length) {
    return false;
  }
  var diff = 0;
  for (var i = 0; i < aBytes.length; i++) {
    diff |= aBytes[i] ^ bBytes[i];
  }
  return diff == 0;
}

/// Returns the lowercase SHA-256 hex digest of UTF-8 [input].
String sha256Hex(String input) {
  return crypto.sha256.convert(utf8.encode(input)).toString().toLowerCase();
}

/// Generates a URL-safe cryptographic bearer token.
String generateSecureToken({int byteLength = 32}) {
  final rng = Random.secure();
  final bytes = Uint8List.fromList(
    List<int>.generate(byteLength, (_) => rng.nextInt(256)),
  );
  return base64UrlEncode(bytes).replaceAll('=', '');
}

/// Generates a 6-digit numeric pairing code using [Random.secure].
String generatePairingCode() {
  final rng = Random.secure();
  final value = rng.nextInt(1000000);
  return value.toString().padLeft(6, '0');
}

/// Generates a random RFC 4122 v4 UUID string.
String generateUuidV4() {
  final rng = Random.secure();
  final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;

  String hexByte(int b) => b.toRadixString(16).padLeft(2, '0');
  final hex = bytes.map(hexByte).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// Loads or generates and persists the host's self-signed TLS certificate.
class TlsIdentityManager {
  /// Creates a manager storing TLS files inside `[storageDir]/tls`.
  const TlsIdentityManager();

  /// Loads an existing TLS identity from [storageDir] or generates a new one.
  Future<TlsIdentity> loadOrCreate(
    Directory storageDir, {
    String commonName = 'Zync Local Host',
  }) async {
    final tlsDir = Directory('${storageDir.path}${Platform.pathSeparator}tls');
    final certFile = File(
      '${tlsDir.path}${Platform.pathSeparator}server_cert.pem',
    );
    final keyFile = File(
      '${tlsDir.path}${Platform.pathSeparator}server_key.pem',
    );

    if (await certFile.exists() && await keyFile.exists()) {
      try {
        final certPem = await certFile.readAsString();
        final keyPem = await keyFile.readAsString();
        final fingerprint = sha256FingerprintFromPem(certPem);
        final identity = TlsIdentity(
          certPem: certPem,
          keyPem: keyPem,
          fingerprintSha256: fingerprint,
        );
        // Verify BoringSSL accepts the stored cert + key pair.
        identity.toServerSecurityContext();
        return identity;
      } catch (_) {
        // Regenerate if stored PEM files are corrupted or incompatible.
      }
    }

    final identity = _generateIdentity(commonName: commonName);
    await tlsDir.create(recursive: true);
    await _writeAtomically(certFile, identity.certPem);
    await _writeAtomically(keyFile, identity.keyPem);
    return identity;
  }

  TlsIdentity _generateIdentity({required String commonName}) {
    final attributes = <String, String>{'CN': commonName, 'O': 'Zync'};
    final serial = (Random.secure().nextInt(0x7fffffff) + 1).toString();

    try {
      final ecIdentity = _generateEcIdentity(attributes, serial);
      ecIdentity.toServerSecurityContext();
      return ecIdentity;
    } catch (_) {
      final rsaIdentity = _generateRsaIdentity(attributes, serial);
      rsaIdentity.toServerSecurityContext();
      return rsaIdentity;
    }
  }

  TlsIdentity _generateEcIdentity(
    Map<String, String> attributes,
    String serial,
  ) {
    final pair = CryptoUtils.generateEcKeyPair(curve: 'prime256v1');
    final privateKey = pair.privateKey as ECPrivateKey;
    final publicKey = pair.publicKey as ECPublicKey;

    final csrPem = X509Utils.generateEccCsrPem(
      attributes,
      privateKey,
      publicKey,
    );
    final certPem = X509Utils.generateSelfSignedCertificate(
      privateKey,
      csrPem,
      3650,
      issuer: attributes,
      serialNumber: serial,
      sans: const <String>['localhost', '127.0.0.1'],
    );
    final keyPem = CryptoUtils.encodePrivateEcdsaKeyToPkcs8(privateKey);
    return TlsIdentity(
      certPem: certPem,
      keyPem: keyPem,
      fingerprintSha256: sha256FingerprintFromPem(certPem),
    );
  }

  TlsIdentity _generateRsaIdentity(
    Map<String, String> attributes,
    String serial,
  ) {
    final pair = CryptoUtils.generateRSAKeyPair(keySize: 2048);
    final privateKey = pair.privateKey as RSAPrivateKey;
    final publicKey = pair.publicKey as RSAPublicKey;

    final csrPem = X509Utils.generateRsaCsrPem(
      attributes,
      privateKey,
      publicKey,
    );
    final certPem = X509Utils.generateSelfSignedCertificate(
      privateKey,
      csrPem,
      3650,
      issuer: attributes,
      serialNumber: serial,
      sans: const <String>['localhost', '127.0.0.1'],
    );
    final keyPem = CryptoUtils.encodeRSAPrivateKeyToPem(privateKey);
    return TlsIdentity(
      certPem: certPem,
      keyPem: keyPem,
      fingerprintSha256: sha256FingerprintFromPem(certPem),
    );
  }

  Future<void> _writeAtomically(File target, String content) async {
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsString(content, flush: true);
    if (await target.exists()) {
      await target.delete();
    }
    await tmp.rename(target.path);
  }
}
