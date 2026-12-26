import 'dart:convert';
import 'dart:typed_data';

import '../media/media_models.dart';

/// Protocol version enforced on all Zync WebSocket messages.
const int zyncProtocolVersion = 1;

/// Default TCP port for the Zync TLS WebSocket server.
const int defaultZyncPort = 47832;

/// WebSocket close code sent when a paired client is revoked or unknown.
const int wsCloseCodeRevoked = 4001;

/// WebSocket close code sent when closing a redundant bidirectional mesh link.
const int wsCloseCodeDuplicate = 4002;

/// WebSocket close code sent when a peer voluntarily leaves the mesh network.
const int wsCloseCodeLeft = 4003;

/// Transport actions supported between remote clients and media hosts.
enum RemoteMediaAction {
  play('play'),
  pause('pause'),
  togglePlayPause('togglePlayPause'),
  next('next'),
  previous('previous'),
  seek('seek'),
  volumeUp('volumeUp'),
  volumeDown('volumeDown');

  const RemoteMediaAction(this.wireValue);

  /// Wire string serialized in JSON messages.
  final String wireValue;

  /// Resolves a [RemoteMediaAction] from its [wireValue].
  static RemoteMediaAction fromWireValue(String value) {
    for (final action in RemoteMediaAction.values) {
      if (action.wireValue == value) {
        return action;
      }
    }
    throw FormatException('Unsupported remote media action: $value');
  }
}

/// Snapshot of a local or simulated remote device and its media state.
class RemoteDeviceMedia {
  /// Creates an immutable remote device media snapshot.
  const RemoteDeviceMedia({
    required this.deviceId,
    required this.deviceName,
    required this.state,
    this.isSimulated = false,
  });

  /// Stable device identifier.
  final String deviceId;

  /// Human-readable device name shown in the UI and notifications.
  final String deviceName;

  /// Current media state reported by this device.
  final MediaState state;

  /// Whether this device is locally simulated for notification testing.
  final bool isSimulated;

  /// Returns a copy of this snapshot with the specified fields replaced.
  RemoteDeviceMedia copyWith({
    String? deviceId,
    String? deviceName,
    MediaState? state,
    bool? isSimulated,
  }) {
    return RemoteDeviceMedia(
      deviceId: deviceId ?? this.deviceId,
      deviceName: deviceName ?? this.deviceName,
      state: state ?? this.state,
      isSimulated: isSimulated ?? this.isSimulated,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is RemoteDeviceMedia &&
        other.deviceId == deviceId &&
        other.deviceName == deviceName &&
        other.state == state &&
        other.isSimulated == isSimulated;
  }

  @override
  int get hashCode => Object.hash(deviceId, deviceName, state, isSimulated);
}

/// Base class for all versioned JSON messages exchanged over `wss://`.
sealed class ZyncMessage {
  const ZyncMessage({required this.version});

  /// Protocol version number.
  final int version;

  /// Message type discriminator.
  String get type;

  /// Encodes this message to a JSON map.
  Map<String, Object?> toJson();

  /// Serializes this message as a JSON string.
  String encode() => jsonEncode(toJson());
}

/// Peer-to-peer pairing request carrying the requester's code and TLS identity.
class PairRequestMessage extends ZyncMessage {
  /// Creates a pairing request message.
  const PairRequestMessage({
    super.version = zyncProtocolVersion,
    required this.pairingCode,
    required this.deviceId,
    required this.deviceName,
    required this.platform,
    required this.certFingerprintSha256,
    required this.listenPort,
    this.host,
  });

  /// Six-digit pairing code entered or scanned from the target peer.
  final String pairingCode;

  /// Requester's persistent device ID.
  final String deviceId;

  /// Requester's human-readable name.
  final String deviceName;

  /// Requester OS label (`android`, `windows`, `linux`).
  final String platform;

  /// Requester's SHA-256 TLS certificate fingerprint.
  final String certFingerprintSha256;

  /// TCP port where the requester's `wss://` server listens.
  final int listenPort;

  /// Optional LAN IPv4 address advertised by the requester.
  final String? host;

  @override
  String get type => 'pair_request';

  @override
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'v': version,
      'type': type,
      'pairingCode': pairingCode,
      'deviceId': deviceId,
      'deviceName': deviceName,
      'platform': platform,
      'certFingerprintSha256': certFingerprintSha256,
      'listenPort': listenPort,
      if (host != null) 'host': host,
    };
  }
}

/// Response to a [PairRequestMessage] returning responder's mesh credentials.
class PairResponseMessage extends ZyncMessage {
  /// Creates a pairing response message.
  const PairResponseMessage({
    super.version = zyncProtocolVersion,
    required this.accepted,
    this.serverId,
    this.serverName,
    this.platform,
    this.certFingerprintSha256,
    this.listenPort,
    this.authToken,
    this.reason,
  });

  /// Whether pairing succeeded.
  final bool accepted;

  /// Responder device ID when [accepted] is `true`.
  final String? serverId;

  /// Responder display name when [accepted] is `true`.
  final String? serverName;

  /// Responder OS label when [accepted] is `true`.
  final String? platform;

  /// Responder SHA-256 TLS certificate fingerprint when [accepted] is `true`.
  final String? certFingerprintSha256;

  /// Responder listening TCP port when [accepted] is `true`.
  final int? listenPort;

  /// Symmetric shared secret issued when [accepted] is `true`.
  final String? authToken;

  /// Failure reason when [accepted] is `false`.
  final String? reason;

  @override
  String get type => 'pair_response';

  @override
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'v': version,
      'type': type,
      'accepted': accepted,
      if (serverId != null) 'serverId': serverId,
      if (serverName != null) 'serverName': serverName,
      if (platform != null) 'platform': platform,
      if (certFingerprintSha256 != null)
        'certFingerprintSha256': certFingerprintSha256,
      if (listenPort != null) 'listenPort': listenPort,
      if (authToken != null) 'authToken': authToken,
      if (reason != null) 'reason': reason,
    };
  }
}

/// Peer-to-peer authentication message sent upon reconnect.
class AuthMessage extends ZyncMessage {
  /// Creates an authentication message.
  const AuthMessage({
    super.version = zyncProtocolVersion,
    required this.deviceId,
    required this.deviceName,
    required this.authToken,
    this.listenPort,
  });

  /// Sender's persistent device ID.
  final String deviceId;

  /// Sender's current display name.
  final String deviceName;

  /// Symmetric shared secret established during pairing.
  final String authToken;

  /// Optional updated listening TCP port of the sender.
  final int? listenPort;

  @override
  String get type => 'auth';

  @override
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'v': version,
      'type': type,
      'deviceId': deviceId,
      'deviceName': deviceName,
      'authToken': authToken,
      if (listenPort != null) 'listenPort': listenPort,
    };
  }
}

/// Server-to-client authentication result message.
class AuthResponseMessage extends ZyncMessage {
  /// Creates an authentication response message.
  const AuthResponseMessage({
    super.version = zyncProtocolVersion,
    required this.accepted,
    this.serverId,
    this.serverName,
    this.reason,
  });

  /// Whether the client token matched a non-revoked paired record.
  final bool accepted;

  /// Host device ID when [accepted] is `true`.
  final String? serverId;

  /// Host display name when [accepted] is `true`.
  final String? serverName;

  /// Rejection reason when [accepted] is `false`.
  final String? reason;

  @override
  String get type => 'auth_response';

  @override
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'v': version,
      'type': type,
      'accepted': accepted,
      if (serverId != null) 'serverId': serverId,
      if (serverName != null) 'serverName': serverName,
      if (reason != null) 'reason': reason,
    };
  }
}

/// Media state snapshot message broadcast on change to authenticated clients.
class MediaStateMessage extends ZyncMessage {
  /// Creates a media state snapshot message.
  const MediaStateMessage({
    super.version = zyncProtocolVersion,
    required this.deviceId,
    required this.deviceName,
    required this.media,
  });

  /// Originating media host device ID.
  final String deviceId;

  /// Originating media host display name.
  final String deviceName;

  /// Current media state snapshot.
  final MediaState media;

  @override
  String get type => 'state';

  @override
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'v': version,
      'type': type,
      'deviceId': deviceId,
      'deviceName': deviceName,
      'media': _mediaStateToJson(media),
    };
  }
}

/// Transport control command sent by an authenticated client.
class MediaCommandMessage extends ZyncMessage {
  /// Creates a media transport command message.
  const MediaCommandMessage({
    super.version = zyncProtocolVersion,
    required this.action,
    this.targetDeviceId,
    this.positionMs,
  });

  /// Transport command to execute.
  final RemoteMediaAction action;

  /// Optional target device ID for multi-device routing.
  final String? targetDeviceId;

  /// Target seek position in milliseconds when [action] is [RemoteMediaAction.seek].
  final int? positionMs;

  @override
  String get type => 'command';

  @override
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'v': version,
      'type': type,
      'action': action.wireValue,
      if (targetDeviceId != null) 'targetDeviceId': targetDeviceId,
      if (positionMs != null) 'positionMs': positionMs,
    };
  }
}

/// Notification sent before closing a revoked client's connection.
class RevokedMessage extends ZyncMessage {
  /// Creates a revocation notification message.
  const RevokedMessage({
    super.version = zyncProtocolVersion,
    required this.reason,
  });

  /// Human-readable revocation reason.
  final String reason;

  @override
  String get type => 'revoked';

  @override
  Map<String, Object?> toJson() {
    return <String, Object?>{'v': version, 'type': type, 'reason': reason};
  }
}

/// Protocol or authorization error emitted by the server.
class ErrorMessage extends ZyncMessage {
  /// Creates an error message.
  const ErrorMessage({
    super.version = zyncProtocolVersion,
    required this.code,
    required this.message,
  });

  /// Machine-readable error code.
  final String code;

  /// Human-readable diagnostic message.
  final String message;

  @override
  String get type => 'error';

  @override
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'v': version,
      'type': type,
      'code': code,
      'message': message,
    };
  }
}

/// Introduces an existing mesh peer to another peer with a freshly issued secret.
class PeerIntroduceMessage extends ZyncMessage {
  /// Creates a peer introduction message.
  const PeerIntroduceMessage({
    super.version = zyncProtocolVersion,
    required this.introId,
    required this.deviceId,
    required this.deviceName,
    required this.platform,
    required this.certFingerprintSha256,
    required this.sharedSecret,
    required this.listenPort,
    this.host,
    this.alternateHosts = const <String>[],
    required this.introducedBy,
    required this.initiateDial,
  });

  /// Unique correlation ID for the two-step mesh introduction handshake.
  final String introId;

  /// Introduced peer's persistent device ID.
  final String deviceId;

  /// Introduced peer's display name.
  final String deviceName;

  /// Introduced peer's OS label (`android`, `windows`, `linux`).
  final String platform;

  /// Introduced peer's SHA-256 TLS certificate fingerprint.
  final String certFingerprintSha256;

  /// Fresh symmetric secret shared between the two introduced peers.
  final String sharedSecret;

  /// Listening TCP port of the introduced peer's `wss://` server.
  final int listenPort;

  /// Optional last known reachable host address of the introduced peer.
  final String? host;

  /// Optional additional reachable host addresses for multi-NIC fallback dialing.
  final List<String> alternateHosts;

  /// Device ID of the introducer peer sending this message.
  final String introducedBy;

  /// Whether the recipient should immediately dial the introduced peer.
  final bool initiateDial;

  @override
  String get type => 'peer_introduce';

  @override
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'v': version,
      'type': type,
      'introId': introId,
      'deviceId': deviceId,
      'deviceName': deviceName,
      'platform': platform,
      'certFingerprintSha256': certFingerprintSha256,
      'sharedSecret': sharedSecret,
      'listenPort': listenPort,
      if (host != null) 'host': host,
      if (alternateHosts.isNotEmpty) 'alternateHosts': alternateHosts,
      'introducedBy': introducedBy,
      'initiateDial': initiateDial,
    };
  }
}

/// Acknowledgement returned by the listener peer for a [PeerIntroduceMessage].
class PeerIntroduceAckMessage extends ZyncMessage {
  /// Creates a peer introduction acknowledgement message.
  const PeerIntroduceAckMessage({
    super.version = zyncProtocolVersion,
    required this.introId,
    required this.accepted,
    this.reason,
  });

  /// Correlation ID matching the received [PeerIntroduceMessage.introId].
  final String introId;

  /// Whether the recipient stored the peer and is ready for it to connect.
  final bool accepted;

  /// Optional rejection reason when [accepted] is `false`.
  final String? reason;

  @override
  String get type => 'peer_introduce_ack';

  @override
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'v': version,
      'type': type,
      'introId': introId,
      'accepted': accepted,
      if (reason != null) 'reason': reason,
    };
  }
}

/// Notification sent when a peer voluntarily leaves the mesh network.
class PeerLeftMessage extends ZyncMessage {
  /// Creates a peer-left notification message.
  const PeerLeftMessage({
    super.version = zyncProtocolVersion,
    required this.deviceId,
    this.reason,
  });

  /// Sender's persistent device ID.
  final String deviceId;

  /// Optional human-readable departure reason.
  final String? reason;

  @override
  String get type => 'peer_left';

  @override
  Map<String, Object?> toJson() {
    return <String, Object?>{
      'v': version,
      'type': type,
      'deviceId': deviceId,
      if (reason != null) 'reason': reason,
    };
  }
}

/// Decodes and validates a JSON-encoded [ZyncMessage].
ZyncMessage decodeZyncMessage(String rawJson) {
  final decoded = jsonDecode(rawJson);
  if (decoded is! Map<Object?, Object?>) {
    throw const FormatException('Zync message must be a JSON object.');
  }
  final json = decoded.map((key, value) {
    if (key is! String) {
      throw const FormatException('Zync message keys must be strings.');
    }
    return MapEntry<String, Object?>(key, value);
  });

  final version = _readInt(json, 'v');
  if (version != zyncProtocolVersion) {
    throw FormatException('Unsupported protocol version: $version');
  }
  final type = _readString(json, 'type');

  switch (type) {
    case 'pair_request':
      return PairRequestMessage(
        version: version,
        pairingCode: _readString(json, 'pairingCode'),
        deviceId: _readString(json, 'deviceId'),
        deviceName: _readString(json, 'deviceName'),
        platform: _readNullableString(json, 'platform') ?? 'unknown',
        certFingerprintSha256: _readString(json, 'certFingerprintSha256'),
        listenPort: _readInt(json, 'listenPort'),
        host: _readNullableString(json, 'host'),
      );
    case 'pair_response':
      final rawListenPort = json['listenPort'];
      int? listenPort;
      if (rawListenPort != null) {
        if (rawListenPort is! int) {
          throw const FormatException('listenPort must be an integer.');
        }
        listenPort = rawListenPort;
      }
      return PairResponseMessage(
        version: version,
        accepted: _readBool(json, 'accepted'),
        serverId: _readNullableString(json, 'serverId'),
        serverName: _readNullableString(json, 'serverName'),
        platform: _readNullableString(json, 'platform'),
        certFingerprintSha256: _readNullableString(
          json,
          'certFingerprintSha256',
        ),
        listenPort: listenPort,
        authToken: _readNullableString(json, 'authToken'),
        reason: _readNullableString(json, 'reason'),
      );
    case 'auth':
      final rawListenPort = json['listenPort'];
      int? listenPort;
      if (rawListenPort != null) {
        if (rawListenPort is! int) {
          throw const FormatException('listenPort must be an integer.');
        }
        listenPort = rawListenPort;
      }
      return AuthMessage(
        version: version,
        deviceId: _readString(json, 'deviceId'),
        deviceName: _readString(json, 'deviceName'),
        authToken: _readString(json, 'authToken'),
        listenPort: listenPort,
      );
    case 'auth_response':
      return AuthResponseMessage(
        version: version,
        accepted: _readBool(json, 'accepted'),
        serverId: _readNullableString(json, 'serverId'),
        serverName: _readNullableString(json, 'serverName'),
        reason: _readNullableString(json, 'reason'),
      );
    case 'state':
      return MediaStateMessage(
        version: version,
        deviceId: _readString(json, 'deviceId'),
        deviceName: _readString(json, 'deviceName'),
        media: _mediaStateFromJson(_readMap(json, 'media')),
      );
    case 'command':
      final action = RemoteMediaAction.fromWireValue(
        _readString(json, 'action'),
      );
      final rawPos = json['positionMs'];
      int? positionMs;
      if (rawPos != null) {
        if (rawPos is! int) {
          throw const FormatException('positionMs must be an integer.');
        }
        positionMs = rawPos;
      }
      if (action == RemoteMediaAction.seek && positionMs == null) {
        throw const FormatException('seek command requires positionMs.');
      }
      return MediaCommandMessage(
        version: version,
        action: action,
        targetDeviceId: _readNullableString(json, 'targetDeviceId'),
        positionMs: positionMs,
      );
    case 'revoked':
      return RevokedMessage(
        version: version,
        reason: _readNullableString(json, 'reason') ?? 'revoked',
      );
    case 'error':
      return ErrorMessage(
        version: version,
        code: _readString(json, 'code'),
        message: _readString(json, 'message'),
      );
    case 'peer_introduce':
      final rawAlternateHosts = json['alternateHosts'];
      final alternateHosts = rawAlternateHosts is List<Object?>
          ? rawAlternateHosts
                .whereType<String>()
                .map((h) => h.trim())
                .where((h) => h.isNotEmpty)
                .toList(growable: false)
          : const <String>[];
      return PeerIntroduceMessage(
        version: version,
        introId: _readString(json, 'introId'),
        deviceId: _readString(json, 'deviceId'),
        deviceName: _readString(json, 'deviceName'),
        platform: _readNullableString(json, 'platform') ?? 'unknown',
        certFingerprintSha256: _readString(json, 'certFingerprintSha256'),
        sharedSecret: _readString(json, 'sharedSecret'),
        listenPort: _readInt(json, 'listenPort'),
        host: _readNullableString(json, 'host'),
        alternateHosts: alternateHosts,
        introducedBy: _readString(json, 'introducedBy'),
        initiateDial: _readBool(json, 'initiateDial'),
      );
    case 'peer_introduce_ack':
      return PeerIntroduceAckMessage(
        version: version,
        introId: _readString(json, 'introId'),
        accepted: _readBool(json, 'accepted'),
        reason: _readNullableString(json, 'reason'),
      );
    case 'peer_left':
      return PeerLeftMessage(
        version: version,
        deviceId: _readString(json, 'deviceId'),
        reason: _readNullableString(json, 'reason'),
      );
    default:
      throw FormatException('Unknown Zync message type: $type');
  }
}

Map<String, Object?> _mediaStateToJson(MediaState state) {
  return <String, Object?>{
    'title': state.title,
    'artist': state.artist,
    'status': state.status.name,
    'positionMs': state.position.inMilliseconds,
    'durationMs': state.duration.inMilliseconds,
    'updatedAtEpochMs': state.updatedAtUtc?.millisecondsSinceEpoch,
    if (state.artworkBytes != null && state.artworkBytes!.isNotEmpty)
      'artworkBase64': base64Encode(state.artworkBytes!),
    if (state.volumePercent != null) 'volumePercent': state.volumePercent,
    'capabilities': <String, Object?>{
      'canPlay': state.capabilities.canPlay,
      'canPause': state.capabilities.canPause,
      'canSkipNext': state.capabilities.canSkipNext,
      'canSkipPrevious': state.capabilities.canSkipPrevious,
      'canSeek': state.capabilities.canSeek,
    },
  };
}

MediaState _mediaStateFromJson(Map<String, Object?> json) {
  final statusName = _readString(json, 'status');
  final status = PlaybackStatus.values.firstWhere(
    (value) => value.name == statusName,
    orElse: () => PlaybackStatus.unknown,
  );
  final positionMs = _readInt(json, 'positionMs');
  final durationMs = _readInt(json, 'durationMs');
  final rawUpdatedAt = json['updatedAtEpochMs'];
  DateTime? updatedAtUtc;
  if (rawUpdatedAt != null) {
    if (rawUpdatedAt is! int) {
      throw const FormatException('updatedAtEpochMs must be an integer.');
    }
    updatedAtUtc = DateTime.fromMillisecondsSinceEpoch(
      rawUpdatedAt,
      isUtc: true,
    );
  }
  final rawArtwork = _readNullableString(json, 'artworkBase64');
  Uint8List? artworkBytes;
  if (rawArtwork != null && rawArtwork.isNotEmpty) {
    try {
      artworkBytes = base64Decode(rawArtwork);
    } catch (_) {
      artworkBytes = null;
    }
  }
  final rawVolume = json['volumePercent'];
  int? volumePercent;
  if (rawVolume != null) {
    if (rawVolume is! int) {
      throw const FormatException('volumePercent must be an integer.');
    }
    volumePercent = rawVolume.clamp(0, 100);
  }
  final capsMap = _readMap(json, 'capabilities');
  final capabilities = MediaCapabilities(
    canPlay: _readBool(capsMap, 'canPlay'),
    canPause: _readBool(capsMap, 'canPause'),
    canSkipNext: _readBool(capsMap, 'canSkipNext'),
    canSkipPrevious: _readBool(capsMap, 'canSkipPrevious'),
    canSeek: _readBool(capsMap, 'canSeek'),
  );
  return MediaState(
    title: _readNullableString(json, 'title'),
    artist: _readNullableString(json, 'artist'),
    status: status,
    position: Duration(milliseconds: positionMs < 0 ? 0 : positionMs),
    duration: Duration(milliseconds: durationMs < 0 ? 0 : durationMs),
    updatedAtUtc: updatedAtUtc,
    capabilities: capabilities,
    artworkBytes: artworkBytes,
    volumePercent: volumePercent,
  );
}

int _readInt(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value is int) {
    return value;
  }
  throw FormatException('Missing or invalid integer field "$key".');
}

String _readString(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value is String) {
    return value;
  }
  throw FormatException('Missing or invalid string field "$key".');
}

String? _readNullableString(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value == null) {
    return null;
  }
  if (value is String) {
    return value;
  }
  throw FormatException('Invalid string field "$key".');
}

bool _readBool(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value is bool) {
    return value;
  }
  throw FormatException('Missing or invalid boolean field "$key".');
}

Map<String, Object?> _readMap(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value is Map<Object?, Object?>) {
    return value.map((k, v) {
      if (k is! String) {
        throw FormatException('Map field "$key" contains non-string key.');
      }
      return MapEntry<String, Object?>(k, v);
    });
  }
  throw FormatException('Missing or invalid object field "$key".');
}
