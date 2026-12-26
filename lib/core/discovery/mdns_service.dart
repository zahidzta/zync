import 'dart:async';
import 'dart:io';

import 'package:bonsoir/bonsoir.dart';

/// DNS-SD service type advertised and browsed by Zync on the local network.
const String zyncMdnsServiceType = '_zync._tcp';

/// Discovered Zync host announced over mDNS.
class DiscoveredHost {
  /// Creates an immutable mDNS host entry.
  const DiscoveredHost({
    required this.serverId,
    required this.serverName,
    required this.host,
    required this.port,
    required this.fingerprintPrefix,
  });

  /// Host's persistent device ID.
  final String serverId;

  /// Human-readable host name.
  final String serverName;

  /// Reachable IPv4/IPv6 address or `.local` hostname.
  final String host;

  /// Host `wss://` TCP port.
  final int port;

  /// Prefix of the host certificate SHA-256 fingerprint advertised in TXT.
  final String fingerprintPrefix;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is DiscoveredHost &&
        other.serverId == serverId &&
        other.serverName == serverName &&
        other.host == host &&
        other.port == port &&
        other.fingerprintPrefix == fingerprintPrefix;
  }

  @override
  int get hashCode =>
      Object.hash(serverId, serverName, host, port, fingerprintPrefix);
}

/// Abstract mDNS advertisement and discovery contract.
abstract interface class MdnsService {
  /// Advertises a local Zync host on the LAN.
  Future<void> startBroadcast({
    required String serverId,
    required String serverName,
    required int port,
    required String fingerprintPrefix,
  });

  /// Stops advertising the local Zync host.
  Future<void> stopBroadcast();

  /// Begins browsing for Zync hosts on the LAN.
  Future<void> startDiscovery();

  /// Stops browsing for Zync hosts.
  Future<void> stopDiscovery();

  /// Current list of discovered hosts.
  List<DiscoveredHost> get discoveredHosts;

  /// Broadcast stream of discovered host lists.
  Stream<List<DiscoveredHost>> get discoveredHostsStream;

  /// Stops all active mDNS operations and closes streams.
  Future<void> dispose();
}

/// No-op [MdnsService] used in unit/widget tests or unsupported environments.
class NoOpMdnsService implements MdnsService {
  final StreamController<List<DiscoveredHost>> _controller =
      StreamController<List<DiscoveredHost>>.broadcast();
  bool _disposed = false;

  @override
  List<DiscoveredHost> get discoveredHosts => const <DiscoveredHost>[];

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
    if (_disposed) {
      return;
    }
    _disposed = true;
    await _controller.close();
  }
}

/// [MdnsService] backed by `bonsoir` across Android, Windows, and Linux.
class BonsoirMdnsService implements MdnsService {
  final StreamController<List<DiscoveredHost>> _hostsController =
      StreamController<List<DiscoveredHost>>.broadcast();
  final Map<String, DiscoveredHost> _hostsById = <String, DiscoveredHost>{};

  BonsoirBroadcast? _broadcast;
  BonsoirDiscovery? _discovery;
  StreamSubscription<BonsoirDiscoveryEvent>? _discoverySub;
  bool _disposed = false;

  @override
  List<DiscoveredHost> get discoveredHosts =>
      List<DiscoveredHost>.unmodifiable(_hostsById.values);

  @override
  Stream<List<DiscoveredHost>> get discoveredHostsStream =>
      _hostsController.stream;

  @override
  Future<void> startBroadcast({
    required String serverId,
    required String serverName,
    required int port,
    required String fingerprintPrefix,
  }) async {
    if (_disposed) {
      return;
    }
    await stopBroadcast();

    try {
      final service = BonsoirService(
        name: serverName,
        type: zyncMdnsServiceType,
        port: port,
        attributes: <String, String>{
          'id': serverId,
          'name': serverName,
          'fp': fingerprintPrefix,
        },
      );
      final broadcast = BonsoirBroadcast(service: service, printLogs: false);
      await broadcast.initialize();
      await broadcast.start();
      _broadcast = broadcast;
    } catch (_) {
      // mDNS may be unavailable on systems without Avahi or multicast support.
    }
  }

  @override
  Future<void> stopBroadcast() async {
    final broadcast = _broadcast;
    _broadcast = null;
    if (broadcast != null) {
      try {
        await broadcast.stop();
      } catch (_) {}
    }
  }

  @override
  Future<void> startDiscovery() async {
    if (_disposed || _discovery != null) {
      return;
    }
    try {
      final discovery = BonsoirDiscovery(
        type: zyncMdnsServiceType,
        printLogs: false,
      );
      await discovery.initialize();
      _discovery = discovery;

      _discoverySub = discovery.eventStream?.listen((event) {
        _handleDiscoveryEvent(discovery, event);
      });
      await discovery.start();
    } catch (_) {
      await stopDiscovery();
    }
  }

  void _handleDiscoveryEvent(
    BonsoirDiscovery discovery,
    BonsoirDiscoveryEvent event,
  ) {
    if (_disposed) {
      return;
    }
    switch (event) {
      case BonsoirDiscoveryServiceFoundEvent():
        unawaited(
          Future<void>.sync(
            () => event.service.resolve(discovery.serviceResolver),
          ).catchError((Object _) {}),
        );
      case BonsoirDiscoveryServiceResolvedEvent():
        _upsertService(event.service);
      case BonsoirDiscoveryServiceUpdatedEvent():
        _upsertService(event.service);
      case BonsoirDiscoveryServiceLostEvent():
        final lostId = event.service.attributes['id'] ?? event.service.name;
        if (_hostsById.remove(lostId) != null) {
          _emitHosts();
        }
      case BonsoirDiscoveryStartedEvent():
      case BonsoirDiscoveryServiceResolveFailedEvent():
      case BonsoirDiscoveryStoppedEvent():
      case BonsoirDiscoveryUnknownEvent():
        break;
    }
  }

  void _upsertService(BonsoirService service) {
    final host = _pickBestAddress(service);
    if (host == null || service.port <= 0) {
      return;
    }
    final attrs = service.attributes;
    final serverId = (attrs['id'] ?? '').trim().isNotEmpty
        ? attrs['id']!.trim()
        : service.name;
    final serverName = (attrs['name'] ?? '').trim().isNotEmpty
        ? attrs['name']!.trim()
        : service.name;
    final fpPrefix = (attrs['fp'] ?? '').trim();

    _hostsById[serverId] = DiscoveredHost(
      serverId: serverId,
      serverName: serverName,
      host: host,
      port: service.port,
      fingerprintPrefix: fpPrefix,
    );
    _emitHosts();
  }

  String? _pickBestAddress(BonsoirService service) {
    final scoredIpv4 = <({int tier, int index, String address})>[];
    for (var i = 0; i < service.hostAddresses.length; i++) {
      final raw = service.hostAddresses[i].trim();
      final parsed = InternetAddress.tryParse(raw);
      if (parsed == null ||
          parsed.type != InternetAddressType.IPv4 ||
          parsed.isLoopback ||
          parsed.isLinkLocal) {
        continue;
      }
      final addr = parsed.address;
      scoredIpv4.add((tier: _rankIpv4Tier(addr), index: i, address: addr));
    }
    if (scoredIpv4.isNotEmpty) {
      scoredIpv4.sort((a, b) {
        final byTier = a.tier.compareTo(b.tier);
        return byTier != 0 ? byTier : a.index.compareTo(b.index);
      });
      return scoredIpv4.first.address;
    }
    for (final raw in service.hostAddresses) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) {
        continue;
      }
      final parsed = InternetAddress.tryParse(trimmed);
      if (parsed != null && (parsed.isLinkLocal || parsed.isLoopback)) {
        continue;
      }
      return trimmed;
    }
    final hostname = service.hostname?.trim();
    if (hostname != null && hostname.isNotEmpty) {
      return hostname;
    }
    return null;
  }

  static int _rankIpv4Tier(String ip) {
    final parts = ip.split('.');
    if (parts.length != 4) {
      return 4;
    }
    final a = int.tryParse(parts[0]);
    final b = int.tryParse(parts[1]);
    final c = int.tryParse(parts[2]);
    final d = int.tryParse(parts[3]);
    if (a == null || b == null || c == null || d == null) {
      return 4;
    }
    if (a == 192 && b == 168) {
      // Common VirtualBox host-only subnet.
      return c == 56 ? 3 : 0;
    }
    if (a == 10) {
      return 1;
    }
    if (a == 172 && b >= 16 && b <= 31) {
      // Common default Docker bridge gateway.
      return (b == 17 && c == 0 && d == 1) ? 3 : 2;
    }
    if (a == 100 && b >= 64 && b <= 127) {
      // Carrier-grade NAT / Tailscale / overlay VPNs.
      return 3;
    }
    return 4;
  }

  void _emitHosts() {
    if (!_disposed) {
      _hostsController.add(discoveredHosts);
    }
  }

  @override
  Future<void> stopDiscovery() async {
    await _discoverySub?.cancel();
    _discoverySub = null;
    final discovery = _discovery;
    _discovery = null;
    if (discovery != null) {
      try {
        await discovery.stop();
      } catch (_) {}
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) {
      return;
    }
    _disposed = true;
    await stopBroadcast();
    await stopDiscovery();
    await _hostsController.close();
  }
}
