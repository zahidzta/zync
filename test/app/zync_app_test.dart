import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zync/app/zync_app.dart';
import 'package:zync/core/discovery/mdns_service.dart';
import 'package:zync/core/l10n/app_strings.dart';
import 'package:zync/core/media/media_controller.dart';
import 'package:zync/core/media/media_models.dart';
import 'package:zync/core/network/zync_mesh_node.dart';
import 'package:zync/core/protocol/zync_protocol.dart';
import 'package:zync/core/security/tls_identity.dart';
import 'package:zync/core/storage/zync_storage.dart';
import 'package:zync/platform/android/android_notification_bridge.dart';
import 'package:zync/platform/desktop/desktop_shell_controller.dart';

class _TestMediaController implements MediaController {
  _TestMediaController(this._state);

  final StreamController<MediaState> _controller =
      StreamController<MediaState>.broadcast();
  final MediaState _state;
  final List<String> commands = <String>[];

  @override
  Stream<MediaState> get stateStream => _controller.stream;

  @override
  MediaState get currentState => _state;

  @override
  Future<void> play() async {
    commands.add('play');
  }

  @override
  Future<void> pause() async {
    commands.add('pause');
  }

  @override
  Future<void> next() async {
    commands.add('next');
  }

  @override
  Future<void> previous() async {
    commands.add('previous');
  }

  @override
  Future<void> seek(Duration position) async {
    commands.add('seek:${position.inMilliseconds}');
  }

  @override
  Future<void> volumeUp() async {
    commands.add('volumeUp');
  }

  @override
  Future<void> volumeDown() async {
    commands.add('volumeDown');
  }

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}

class _FakeMeshNode extends ZyncMeshNode {
  _FakeMeshNode({
    required super.mediaController,
    required super.tlsIdentity,
    required super.storage,
    required super.localIdentity,
    required super.localPlatform,
  });

  final StreamController<List<MeshPeerState>> _fakePeersController =
      StreamController<List<MeshPeerState>>.broadcast();
  final List<(String, RemoteMediaAction, Duration?)> sentCommands =
      <(String, RemoteMediaAction, Duration?)>[];
  final List<String> revokedPeers = <String>[];
  int leaveMeshCalls = 0;
  List<MeshPeerState> _fakePeers = const <MeshPeerState>[];
  bool _fakeRunning = false;

  @override
  bool get isRunning => _fakeRunning;

  @override
  int? get boundPort => _fakeRunning ? defaultZyncPort : null;

  @override
  List<MeshPeerState> get peers => _fakePeers;

  @override
  Stream<List<MeshPeerState>> get peersStream => _fakePeersController.stream;

  void emitPeers(List<MeshPeerState> next) {
    _fakePeers = next;
    if (!_fakePeersController.isClosed) {
      _fakePeersController.add(next);
    }
  }

  @override
  Future<bool> sendCommand(
    String targetDeviceId,
    RemoteMediaAction action, {
    Duration? position,
  }) async {
    sentCommands.add((targetDeviceId, action, position));
    return true;
  }

  @override
  Future<void> revokePeer(String peerId) async {
    revokedPeers.add(peerId);
    emitPeers(_fakePeers.where((p) => p.peer.deviceId != peerId).toList());
  }

  @override
  Future<void> leaveMesh() async {
    leaveMeshCalls++;
    emitPeers(const <MeshPeerState>[]);
  }

  @override
  Future<int> start({
    int port = defaultZyncPort,
    bool enableMdns = true,
  }) async {
    _fakeRunning = true;
    return defaultZyncPort;
  }

  @override
  Future<void> stop() async {
    _fakeRunning = false;
  }

  @override
  Future<void> dispose() async {
    await _fakePeersController.close();
    await super.dispose();
  }
}

void main() {
  testWidgets('ZyncApp renders fallback HomeScreen on other platforms', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ZyncApp(platformTargetOverride: PrototypePlatformTarget.other),
    );

    expect(find.text(AppStrings.current.appTitle), findsOneWidget);
    expect(find.text(AppStrings.current.noDevicesConnected), findsOneWidget);
  });

  testWidgets(
    'ZyncApp renders Stage 3 compact Windows view with Carousel/List',
    (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('zync_win_widget_');
      addTearDown(() {
        try {
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        } catch (_) {}
      });

      final controller = _TestMediaController(
        const MediaState(
          title: 'Desktop Track',
          artist: 'Desktop Artist',
          status: PlaybackStatus.playing,
          position: Duration(seconds: 30),
          duration: Duration(minutes: 3),
          updatedAtUtc: null,
          volumePercent: 65,
          capabilities: MediaCapabilities(
            canPlay: true,
            canPause: true,
            canSkipNext: true,
            canSkipPrevious: true,
            canSeek: true,
          ),
        ),
      );
      addTearDown(controller.dispose);
      final mdns = NoOpMdnsService();
      addTearDown(mdns.dispose);
      final shell = NoOpDesktopShellController();
      addTearDown(shell.dispose);

      await tester.pumpWidget(
        ZyncApp(
          platformTargetOverride: PrototypePlatformTarget.windows,
          mediaController: controller,
          storage: ZyncStorage(baseDirectory: tempDir),
          mdnsService: mdns,
          desktopShell: shell,
          autoStartHostServices: false,
        ),
      );

      for (var i = 0; i < 30; i++) {
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await tester.pump();
        final settingsFinder = find.byWidgetPredicate(
          (w) =>
              w is IconButton && w.tooltip == AppStrings.current.settingsTitle,
        );
        final settingsButton = tester.widget<IconButton>(settingsFinder);
        if (settingsButton.onPressed != null) {
          break;
        }
      }

      expect(find.text('Desktop Track'), findsOneWidget);
      expect(find.text('Vol 65%'), findsOneWidget);
      expect(find.byType(Slider), findsOneWidget);
      expect(
        find.byTooltip(AppStrings.current.volumeDownTooltip),
        findsOneWidget,
      );
      expect(
        find.byTooltip(AppStrings.current.volumeUpTooltip),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip(AppStrings.current.volumeUpTooltip));
      await tester.pump();
      await tester.tap(find.byTooltip(AppStrings.current.volumeDownTooltip));
      await tester.pump();
      expect(
        find.byTooltip(AppStrings.current.nextDeviceTooltip),
        findsNothing,
      );

      await tester.tap(find.byTooltip(AppStrings.current.listViewTooltip));
      await tester.pump();
      expect(
        find.byTooltip(AppStrings.current.carouselViewTooltip),
        findsOneWidget,
      );

      await tester.tap(find.byTooltip(AppStrings.current.addDeviceAction));
      for (var i = 0; i < 30; i++) {
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pump();
        if (find
            .text(AppStrings.current.shareThisDeviceTab)
            .evaluate()
            .isNotEmpty) {
          break;
        }
      }
      expect(find.text(AppStrings.current.shareThisDeviceTab), findsOneWidget);
      expect(find.text(AppStrings.current.pairWithDeviceTab), findsOneWidget);
      expect(find.text(AppStrings.current.pairWithUriAction), findsNothing);
      expect(find.text(AppStrings.current.copyPairCodeAction), findsNothing);

      await tester.tap(find.byTooltip(AppStrings.current.settingsTitle));
      await tester.pump();
      expect(
        find.text(AppStrings.current.launchAtStartupLabel),
        findsOneWidget,
      );
      expect(
        find.text(AppStrings.current.includeSimulatedDevices),
        findsNothing,
      );
      expect(find.text(AppStrings.current.pairedDevicesTitle), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'ZyncApp renders Android mesh view and handles disconnect/revocation',
    (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('zync_and_widget_');
      addTearDown(() {
        try {
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        } catch (_) {}
      });

      final storage = ZyncStorage(baseDirectory: tempDir);
      late DeviceIdentity identity;
      late TlsIdentity tls;
      final peerRecord = PairedPeerRecord(
        deviceId: 'win-1',
        deviceName: 'WinHost',
        platform: 'windows',
        certFingerprintSha256: 'a' * 64,
        sharedSecret: 'secret-1',
        lastHost: '127.0.0.1',
        port: defaultZyncPort,
        pairedAtUtc: DateTime.utc(2026, 12, 18),
      );
      await tester.runAsync(() async {
        identity = await storage.loadOrCreateIdentity(defaultName: 'TestPhone');
        tls = await const TlsIdentityManager().loadOrCreate(tempDir);
        await storage.savePairedPeers(<PairedPeerRecord>[peerRecord]);
      });

      final mdns = NoOpMdnsService();
      addTearDown(mdns.dispose);
      final localMedia = NoOpMediaController();
      addTearDown(localMedia.dispose);
      final fakeMesh = _FakeMeshNode(
        mediaController: localMedia,
        tlsIdentity: tls,
        storage: storage,
        localIdentity: identity,
        localPlatform: 'android',
      );
      addTearDown(fakeMesh.dispose);
      fakeMesh.emitPeers(<MeshPeerState>[
        MeshPeerState(
          peer: peerRecord,
          status: PeerConnectionStatus.connected,
          media: const RemoteDeviceMedia(
            deviceId: 'win-1',
            deviceName: 'WinHost',
            isSimulated: false,
            state: MediaState(
              title: 'Live Host Song',
              artist: 'Host Artist',
              status: PlaybackStatus.playing,
              position: Duration(seconds: 5),
              duration: Duration(minutes: 2),
              updatedAtUtc: null,
              volumePercent: 80,
              capabilities: MediaCapabilities(
                canPlay: true,
                canPause: true,
                canSkipNext: true,
                canSkipPrevious: true,
                canSeek: true,
              ),
            ),
          ),
        ),
      ]);

      final methodCalls = <MethodCall>[];
      const channel = MethodChannel('dev.zync.zync/android_notification_test');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            methodCalls.add(call);
            if (call.method == 'getNotificationStatus') {
              return <String, Object?>{
                'notificationsEnabled': true,
                'postNotificationsGranted': true,
                'ignoringBatteryOptimizations': true,
                'sdkInt': 29,
              };
            }
            return true;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final bridge = AndroidNotificationBridge(channel: channel);
      addTearDown(bridge.dispose);

      await tester.pumpWidget(
        ZyncApp(
          platformTargetOverride: PrototypePlatformTarget.android,
          storage: storage,
          mdnsService: mdns,
          meshNode: fakeMesh,
          notificationBridge: bridge,
          autoStartHostServices: true,
        ),
      );
      for (var i = 0; i < 30; i++) {
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await tester.pump();
        if (methodCalls.any((c) => c.method == 'startOrUpdateNotification')) {
          await tester.pump();
          break;
        }
      }

      expect(
        methodCalls.map((c) => c.method).toList(),
        contains('startOrUpdateNotification'),
      );
      expect(find.text(AppStrings.current.remoteScreenTitle), findsOneWidget);
      expect(find.text('WinHost'), findsOneWidget);
      expect(find.text('Live Host Song'), findsOneWidget);
      expect(find.text('Vol 80%'), findsOneWidget);
      expect(find.byType(Slider), findsOneWidget);

      final initialNotifCall = methodCalls.firstWhere(
        (c) => c.method == 'startOrUpdateNotification',
      );
      final initialArgs = initialNotifCall.arguments as Map<Object?, Object?>;
      final initialDevices = initialArgs['devices'] as List<Object?>;
      expect(
        (initialDevices.first as Map<Object?, Object?>)['volumePercent'],
        80,
      );

      // Tapping Pause in the vertical list card dispatches command to win-1.
      await tester.tap(find.text(AppStrings.current.pauseAction));
      await tester.pump();
      await tester.tap(find.byTooltip(AppStrings.current.volumeDownTooltip));
      await tester.pump();
      await tester.tap(find.byTooltip(AppStrings.current.volumeUpTooltip));
      await tester.pump();
      expect(fakeMesh.sentCommands, hasLength(3));
      expect(fakeMesh.sentCommands[0].$1, 'win-1');
      expect(fakeMesh.sentCommands[0].$2, RemoteMediaAction.togglePlayPause);
      expect(fakeMesh.sentCommands[1].$2, RemoteMediaAction.volumeDown);
      expect(fakeMesh.sentCommands[2].$2, RemoteMediaAction.volumeUp);

      // Notification volumeUp action dispatches to win-1.
      await tester.runAsync(() async {
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              channel.name,
              const StandardMethodCodec().encodeMethodCall(
                const MethodCall('onNotificationAction', <String, Object?>{
                  'action': 'volumeUp',
                  'deviceId': 'win-1',
                }),
              ),
              (_) {},
            );
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(fakeMesh.sentCommands, hasLength(4));
      expect(fakeMesh.sentCommands[3].$2, RemoteMediaAction.volumeUp);

      // Opening Settings shows Variant B and Variant C options, without simulated devices.
      await tester.tap(find.byTooltip(AppStrings.current.settingsTitle));
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.current.variantBTitle), findsOneWidget);
      expect(find.text(AppStrings.current.variantCTitle), findsOneWidget);
      expect(
        find.text(AppStrings.current.includeSimulatedDevices),
        findsNothing,
      );
      Navigator.of(tester.element(find.text(AppStrings.current.variantBTitle)))
          .pop();
      await tester.pumpAndSettle();

      // Peer connection drops -> notification updates to reconnecting alert.
      fakeMesh.emitPeers(<MeshPeerState>[
        MeshPeerState(
          peer: peerRecord,
          status: PeerConnectionStatus.reconnecting,
        ),
      ]);
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();

      final updateCalls = methodCalls
          .where((c) => c.method == 'startOrUpdateNotification')
          .toList();
      expect(updateCalls, isNotEmpty);
      final lastArgs = updateCalls.last.arguments as Map<Object?, Object?>;
      final devices = lastArgs['devices'] as List<Object?>;
      final firstDevice = devices.first as Map<Object?, Object?>;
      expect(
        firstDevice['title'],
        AppStrings.current.notificationReconnectingTitle,
      );

      // Peer revokes device -> stopNotification is called so it disappears.
      fakeMesh.emitPeers(<MeshPeerState>[
        MeshPeerState(peer: peerRecord, status: PeerConnectionStatus.revoked),
      ]);
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();

      expect(methodCalls.any((c) => c.method == 'stopNotification'), isTrue);

      // Re-attach peer and trigger notification X (dismissAndRevoke) action.
      fakeMesh.emitPeers(<MeshPeerState>[
        MeshPeerState(peer: peerRecord, status: PeerConnectionStatus.connected),
      ]);
      await tester.pump();
      await tester.runAsync(() async {
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              channel.name,
              const StandardMethodCodec().encodeMethodCall(
                const MethodCall('onNotificationAction', <String, Object?>{
                  'action': 'dismissAndRevoke',
                }),
              ),
              (_) {},
            );
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(fakeMesh.revokedPeers, contains('win-1'));

      // Re-attach peer and verify Leave network confirmation clears peers & stops notification.
      methodCalls.clear();
      fakeMesh.emitPeers(<MeshPeerState>[
        MeshPeerState(peer: peerRecord, status: PeerConnectionStatus.connected),
      ]);
      await tester.pump();
      await tester.tap(find.byTooltip(AppStrings.current.leaveNetworkAction));
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.current.leaveNetworkTitle), findsOneWidget);
      await tester.tap(
        find.widgetWithText(
          FilledButton,
          AppStrings.current.leaveNetworkAction,
        ),
      );
      await tester.pumpAndSettle();
      expect(fakeMesh.leaveMeshCalls, 1);
      expect(find.text('WinHost'), findsNothing);
      expect(methodCalls.any((c) => c.method == 'stopNotification'), isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'Windows desktop shows Leave network button and calls leaveMesh',
    (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('zync_win_leave_');
      addTearDown(() {
        try {
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        } catch (_) {}
      });

      final storage = ZyncStorage(baseDirectory: tempDir);
      late DeviceIdentity identity;
      late TlsIdentity tls;
      final peerRecord = PairedPeerRecord(
        deviceId: 'and-1',
        deviceName: 'MyPhone',
        platform: 'android',
        certFingerprintSha256: 'b' * 64,
        sharedSecret: 'secret-2',
        lastHost: '192.168.1.50',
        port: defaultZyncPort,
        pairedAtUtc: DateTime.utc(2026, 12, 21),
      );
      await tester.runAsync(() async {
        identity = await storage.loadOrCreateIdentity(defaultName: 'WinBox');
        tls = await const TlsIdentityManager().loadOrCreate(tempDir);
        await storage.savePairedPeers(<PairedPeerRecord>[peerRecord]);
      });

      final controller = _TestMediaController(const MediaState.empty());
      addTearDown(controller.dispose);
      final mdns = NoOpMdnsService();
      addTearDown(mdns.dispose);
      final shell = NoOpDesktopShellController();
      addTearDown(shell.dispose);
      final fakeMesh = _FakeMeshNode(
        mediaController: controller,
        tlsIdentity: tls,
        storage: storage,
        localIdentity: identity,
        localPlatform: 'windows',
      );
      addTearDown(fakeMesh.dispose);
      fakeMesh.emitPeers(<MeshPeerState>[
        MeshPeerState(peer: peerRecord, status: PeerConnectionStatus.connected),
      ]);

      await tester.pumpWidget(
        ZyncApp(
          platformTargetOverride: PrototypePlatformTarget.windows,
          mediaController: controller,
          storage: storage,
          mdnsService: mdns,
          desktopShell: shell,
          meshNode: fakeMesh,
          autoStartHostServices: false,
        ),
      );

      for (var i = 0; i < 30; i++) {
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pump();
        if (find
            .byTooltip(AppStrings.current.leaveNetworkAction)
            .evaluate()
            .isNotEmpty) {
          break;
        }
      }

      expect(
        find.byTooltip(AppStrings.current.leaveNetworkAction),
        findsOneWidget,
      );

      await tester.tap(find.byTooltip(AppStrings.current.settingsTitle));
      await tester.pump();
      expect(find.text(AppStrings.current.leaveNetworkAction), findsOneWidget);

      await tester.tap(find.byTooltip(AppStrings.current.leaveNetworkAction));
      await tester.pumpAndSettle();
      expect(find.text(AppStrings.current.leaveNetworkTitle), findsOneWidget);

      await tester.tap(
        find.widgetWithText(
          FilledButton,
          AppStrings.current.leaveNetworkAction,
        ),
      );
      await tester.pumpAndSettle();
      expect(fakeMesh.leaveMeshCalls, 1);
      expect(
        find.byTooltip(AppStrings.current.leaveNetworkAction),
        findsNothing,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets('ZyncApp renders Stage 6 compact Linux desktop view', (
    tester,
  ) async {
    final tempDir = Directory.systemTemp.createTempSync('zync_linux_widget_');
    addTearDown(() {
      try {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      } catch (_) {}
    });

    final controller = _TestMediaController(
      const MediaState(
        title: 'MPRIS Track',
        artist: 'MPRIS Artist',
        status: PlaybackStatus.playing,
        position: Duration(seconds: 15),
        duration: Duration(minutes: 4),
        updatedAtUtc: null,
        capabilities: MediaCapabilities(
          canPlay: true,
          canPause: true,
          canSkipNext: true,
          canSkipPrevious: true,
          canSeek: true,
        ),
      ),
    );
    addTearDown(controller.dispose);
    final mdns = NoOpMdnsService();
    addTearDown(mdns.dispose);
    final shell = NoOpDesktopShellController();
    addTearDown(shell.dispose);

    await tester.pumpWidget(
      ZyncApp(
        platformTargetOverride: PrototypePlatformTarget.linux,
        mediaController: controller,
        storage: ZyncStorage(baseDirectory: tempDir),
        mdnsService: mdns,
        desktopShell: shell,
        autoStartHostServices: false,
      ),
    );

    expect(find.text('MPRIS Track'), findsOneWidget);
    expect(find.text('MPRIS Artist'), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
