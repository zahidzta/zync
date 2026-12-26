import 'tls_identity.dart';

/// Parsed payload encoded in a `zync://pair?...` QR code or copyable pair string.
class PairingPayload {
  /// Creates a validated pairing payload.
  const PairingPayload({
    required this.host,
    required this.port,
    required this.code,
    required this.fingerprintSha256,
    required this.serverId,
    required this.serverName,
    this.alternateHosts = const <String>[],
  });

  /// Current pairing URI version.
  static const int currentVersion = 1;

  /// Host IPv4/hostname advertised for pairing.
  final String host;

  /// TLS WebSocket port (`wss://`).
  final int port;

  /// Six-digit one-time pairing code.
  final String code;

  /// Lowercase 64-character SHA-256 certificate fingerprint.
  final String fingerprintSha256;

  /// Stable host device identifier.
  final String serverId;

  /// Human-readable host name.
  final String serverName;

  /// Optional fallback LAN IPv4/host addresses advertised for pairing.
  final List<String> alternateHosts;

  /// Encodes this payload as a `zync://pair?...` URI.
  Uri toUri() {
    return Uri(
      scheme: 'zync',
      host: 'pair',
      queryParameters: <String, String>{
        'v': '$currentVersion',
        'h': host,
        'p': '$port',
        'c': code,
        'fp': normalizeFingerprint(fingerprintSha256),
        'id': serverId,
        'n': serverName,
        if (alternateHosts.isNotEmpty) 'ah': alternateHosts.join(','),
      },
    );
  }

  /// Returns the string representation suitable for QR codes and clipboard copy.
  String toQrString() => toUri().toString();

  /// Parses and validates a `zync://pair?...` string.
  static PairingPayload parse(String raw) {
    final trimmed = raw.trim();
    final Uri uri;
    try {
      uri = Uri.parse(trimmed);
    } catch (_) {
      throw const FormatException('Invalid pairing URI syntax.');
    }

    if (uri.scheme != 'zync' || uri.host != 'pair') {
      throw const FormatException('Unsupported pairing URI scheme.');
    }

    final params = uri.queryParameters;
    final version = int.tryParse(params['v'] ?? '');
    if (version != currentVersion) {
      throw FormatException('Unsupported pairing version: ${params['v']}');
    }

    final host = (params['h'] ?? '').trim();
    if (host.isEmpty) {
      throw const FormatException('Missing host in pairing URI.');
    }

    final port = int.tryParse(params['p'] ?? '');
    if (port == null || port <= 0 || port > 65535) {
      throw FormatException('Invalid port in pairing URI: ${params['p']}');
    }

    final code = (params['c'] ?? '').trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      throw const FormatException('Pairing code must be 6 digits.');
    }

    final fp = normalizeFingerprint(params['fp'] ?? '');
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(fp)) {
      throw const FormatException('Invalid SHA-256 certificate fingerprint.');
    }

    final serverId = (params['id'] ?? '').trim();
    if (serverId.isEmpty) {
      throw const FormatException('Missing serverId in pairing URI.');
    }

    final serverName = (params['n'] ?? '').trim();
    final rawAlternates = params['ah'] ?? '';
    final alternateHosts = <String>[];
    final seen = <String>{host};
    for (final entry in rawAlternates.split(',')) {
      final candidate = entry.trim();
      if (candidate.isNotEmpty && seen.add(candidate)) {
        alternateHosts.add(candidate);
      }
    }
    return PairingPayload(
      host: host,
      port: port,
      code: code,
      fingerprintSha256: fp,
      serverId: serverId,
      serverName: serverName.isEmpty ? host : serverName,
      alternateHosts: List<String>.unmodifiable(alternateHosts),
    );
  }
}
