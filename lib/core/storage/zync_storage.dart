import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../features/prototype/carousel_state.dart';
import '../protocol/zync_protocol.dart';
import '../security/tls_identity.dart';

/// Preferred layout mode for the compact desktop window.
enum DesktopViewMode {
  carousel('carousel'),
  list('list');

  const DesktopViewMode(this.code);

  /// Wire string persisted in `identity.json`.
  final String code;

  /// Resolves a [DesktopViewMode] from [code], defaulting to [carousel].
  static DesktopViewMode fromCode(String? code) {
    for (final mode in DesktopViewMode.values) {
      if (mode.code == code) {
        return mode;
      }
    }
    return DesktopViewMode.carousel;
  }
}

/// Persistent local device identity and user preferences.
class DeviceIdentity {
  /// Creates a local device identity record.
  const DeviceIdentity({
    required this.deviceId,
    required this.deviceName,
    this.preferredNotificationVariant = NotificationVariant.variantB,
    this.preferredDesktopView = DesktopViewMode.carousel,
  });

  /// Stable UUID for this installation.
  final String deviceId;

  /// Human-readable device name shown to peers.
  final String deviceName;

  /// Saved Android notification variant choice (`B` or `C`).
  final NotificationVariant preferredNotificationVariant;

  /// Saved desktop layout preference (`carousel` or `list`).
  final DesktopViewMode preferredDesktopView;

  /// Returns a copy with specified fields updated.
  DeviceIdentity copyWith({
    String? deviceId,
    String? deviceName,
    NotificationVariant? preferredNotificationVariant,
    DesktopViewMode? preferredDesktopView,
  }) {
    return DeviceIdentity(
      deviceId: deviceId ?? this.deviceId,
      deviceName: deviceName ?? this.deviceName,
      preferredNotificationVariant:
          preferredNotificationVariant ?? this.preferredNotificationVariant,
      preferredDesktopView: preferredDesktopView ?? this.preferredDesktopView,
    );
  }

  /// Encodes this record to a JSON map.
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'deviceId': deviceId,
      'deviceName': deviceName,
      'preferredNotificationVariant': preferredNotificationVariant.code,
      'preferredDesktopView': preferredDesktopView.code,
    };
  }

  /// Decodes a [DeviceIdentity] from a JSON map.
  static DeviceIdentity fromJson(Map<String, Object?> json) {
    final deviceId = (json['deviceId'] as String? ?? '').trim();
    final deviceName = (json['deviceName'] as String? ?? '').trim();
    if (deviceId.isEmpty || deviceName.isEmpty) {
      throw const FormatException('Invalid DeviceIdentity JSON.');
    }
    return DeviceIdentity(
      deviceId: deviceId,
      deviceName: deviceName,
      preferredNotificationVariant: NotificationVariant.fromCode(
        json['preferredNotificationVariant'] as String?,
      ),
      preferredDesktopView: DesktopViewMode.fromCode(
        json['preferredDesktopView'] as String?,
      ),
    );
  }
}

/// Unified record of a paired mesh peer with pinned certificate and shared secret.
class PairedPeerRecord {
  /// Creates a paired mesh peer record.
  const PairedPeerRecord({
    required this.deviceId,
    required this.deviceName,
    required this.platform,
    required this.certFingerprintSha256,
    required this.sharedSecret,
    this.lastHost,
    this.port = defaultZyncPort,
    required this.pairedAtUtc,
  });

  /// Peer's stable UUID device identifier.
  final String deviceId;

  /// Peer's human-readable display name.
  final String deviceName;

  /// Peer OS label (`android`, `windows`, `linux`).
  final String platform;

  /// Pinned lowercase 64-char SHA-256 hex digest of the peer's TLS certificate.
  final String certFingerprintSha256;

  /// Symmetric 32-byte base64url secret established during pairing.
  final String sharedSecret;

  /// Last reachable IPv4/hostname of the peer's `wss://` server, if known.
  final String? lastHost;

  /// TCP port where the peer's `wss://` server listens.
  final int port;

  /// UTC timestamp when pairing succeeded.
  final DateTime pairedAtUtc;

  /// Returns a copy with updated endpoint or metadata fields.
  PairedPeerRecord copyWith({
    String? deviceId,
    String? deviceName,
    String? platform,
    String? certFingerprintSha256,
    String? sharedSecret,
    String? lastHost,
    int? port,
    DateTime? pairedAtUtc,
  }) {
    return PairedPeerRecord(
      deviceId: deviceId ?? this.deviceId,
      deviceName: deviceName ?? this.deviceName,
      platform: platform ?? this.platform,
      certFingerprintSha256:
          certFingerprintSha256 ?? this.certFingerprintSha256,
      sharedSecret: sharedSecret ?? this.sharedSecret,
      lastHost: lastHost ?? this.lastHost,
      port: port ?? this.port,
      pairedAtUtc: pairedAtUtc ?? this.pairedAtUtc,
    );
  }

  /// Encodes this record to a JSON map.
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'deviceId': deviceId,
      'deviceName': deviceName,
      'platform': platform,
      'certFingerprintSha256': certFingerprintSha256,
      'sharedSecret': sharedSecret,
      if (lastHost != null) 'lastHost': lastHost,
      'port': port,
      'pairedAtEpochMs': pairedAtUtc.millisecondsSinceEpoch,
    };
  }

  /// Decodes a [PairedPeerRecord] from a JSON map.
  static PairedPeerRecord fromJson(Map<String, Object?> json) {
    return PairedPeerRecord(
      deviceId: json['deviceId'] as String,
      deviceName: json['deviceName'] as String,
      platform: json['platform'] as String? ?? 'unknown',
      certFingerprintSha256: json['certFingerprintSha256'] as String,
      sharedSecret: json['sharedSecret'] as String,
      lastHost: json['lastHost'] as String?,
      port: json['port'] as int? ?? defaultZyncPort,
      pairedAtUtc: DateTime.fromMillisecondsSinceEpoch(
        json['pairedAtEpochMs'] as int,
        isUtc: true,
      ),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is PairedPeerRecord &&
        other.deviceId == deviceId &&
        other.deviceName == deviceName &&
        other.platform == platform &&
        other.certFingerprintSha256 == certFingerprintSha256 &&
        other.sharedSecret == sharedSecret &&
        other.lastHost == lastHost &&
        other.port == port &&
        other.pairedAtUtc == pairedAtUtc;
  }

  @override
  int get hashCode => Object.hash(
    deviceId,
    deviceName,
    platform,
    certFingerprintSha256,
    sharedSecret,
    lastHost,
    port,
    pairedAtUtc,
  );
}

/// JSON-backed local persistence for device identity, TLS keys, and mesh peers.
class ZyncStorage {
  /// Creates a storage instance optionally rooted at [baseDirectory].
  ZyncStorage({Directory? baseDirectory})
    : _baseDirectoryOverride = baseDirectory;

  final Directory? _baseDirectoryOverride;
  Directory? _resolvedDir;
  Future<void>? _writeChain;

  /// Resolves and ensures the application storage directory exists.
  Future<Directory> resolveDirectory() async {
    if (_resolvedDir != null) {
      return _resolvedDir!;
    }
    final dir =
        _baseDirectoryOverride ?? await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    _resolvedDir = dir;
    return dir;
  }

  /// Loads the local [DeviceIdentity], creating and persisting one if absent.
  Future<DeviceIdentity> loadOrCreateIdentity({
    required String defaultName,
  }) async {
    final file = await _file('identity.json');
    if (await file.exists()) {
      try {
        final raw = await file.readAsString();
        final decoded = jsonDecode(raw);
        if (decoded is Map<Object?, Object?>) {
          return DeviceIdentity.fromJson(_stringKeyedMap(decoded));
        }
      } catch (_) {
        // Fall through to regenerate identity.
      }
    }

    final identity = DeviceIdentity(
      deviceId: generateUuidV4(),
      deviceName: defaultName,
    );
    await saveIdentity(identity);
    return identity;
  }

  /// Persists [identity] atomically.
  Future<void> saveIdentity(DeviceIdentity identity) async {
    final file = await _file('identity.json');
    await _writeAtomically(file, jsonEncode(identity.toJson()));
  }

  /// Loads all paired mesh peer records from `paired_peers.json`.
  Future<List<PairedPeerRecord>> loadPairedPeers() async {
    final file = await _file('paired_peers.json');
    if (!await file.exists()) {
      return const <PairedPeerRecord>[];
    }
    try {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! List<Object?>) {
        return const <PairedPeerRecord>[];
      }
      final records = <PairedPeerRecord>[];
      for (final item in decoded) {
        if (item is Map<Object?, Object?>) {
          records.add(PairedPeerRecord.fromJson(_stringKeyedMap(item)));
        }
      }
      return List<PairedPeerRecord>.unmodifiable(records);
    } catch (_) {
      return const <PairedPeerRecord>[];
    }
  }

  /// Persists [peers] atomically to `paired_peers.json`.
  Future<void> savePairedPeers(List<PairedPeerRecord> peers) async {
    final file = await _file('paired_peers.json');
    final payload = peers.map((p) => p.toJson()).toList(growable: false);
    await _writeAtomically(file, jsonEncode(payload));
  }

  /// Loads explicitly revoked peer IDs from `revoked_peers.json`.
  Future<Set<String>> loadRevokedPeerIds() async {
    final file = await _file('revoked_peers.json');
    if (!await file.exists()) {
      return <String>{};
    }
    try {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! List<Object?>) {
        return <String>{};
      }
      final ids = <String>{};
      for (final item in decoded) {
        if (item is String && item.trim().isNotEmpty) {
          ids.add(item.trim());
        }
      }
      return ids;
    } catch (_) {
      return <String>{};
    }
  }

  /// Persists explicitly revoked [peerIds] atomically to `revoked_peers.json`.
  Future<void> saveRevokedPeerIds(Set<String> peerIds) async {
    final file = await _file('revoked_peers.json');
    final sorted = peerIds.toList(growable: false)..sort();
    await _writeAtomically(file, jsonEncode(sorted));
  }

  Future<File> _file(String name) async {
    final dir = await resolveDirectory();
    return File('${dir.path}${Platform.pathSeparator}$name');
  }

  Future<void> _writeAtomically(File target, String content) {
    final previous = _writeChain;
    Future<void> performWrite() async {
      final tmp = File('${target.path}.tmp');
      await tmp.writeAsString(content, flush: true);
      if (await target.exists()) {
        await target.delete();
      }
      await tmp.rename(target.path);
    }

    late final Future<void> current;
    current =
        (previous == null
                ? performWrite()
                : previous
                      .catchError((Object _) {})
                      .then((_) => performWrite()))
            .whenComplete(() {
              if (identical(_writeChain, current)) {
                _writeChain = null;
              }
            });
    _writeChain = current;
    return current;
  }

  static Map<String, Object?> _stringKeyedMap(Map<Object?, Object?> raw) {
    return raw.map((key, value) {
      if (key is! String) {
        throw const FormatException('JSON object keys must be strings.');
      }
      return MapEntry<String, Object?>(key, value);
    });
  }
}
