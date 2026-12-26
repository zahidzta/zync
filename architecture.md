# Zync Architecture

This document describes the architecture, wire protocol, security model, native OS bridges, and contributor invariants of **Zync v1.0.0**. Reading this document is required before contributing code or documentation changes.

For end-user setup, permissions, firewalls, and release publishing, see [docs/INSTALL.md](docs/INSTALL.md).

---

## 1. Overview & Core Design Principles

Zync is a local-network, bidirectional media remote control built with Flutter. It observes and controls media playback and system volume across paired **Android**, **Windows**, and **Linux** devices—without cloud relays, user accounts, or telemetry.

Core principles:

1. **Symmetric full-mesh peer-to-peer topology:** Every device (desktop or Android) runs its own TLS-encrypted WebSocket (`wss://`) server on TCP port `47832` with a persistent self-signed X.509 certificate and connects directly to all paired peers (`PC <-> Android`, `PC <-> PC`, `Android <-> Android`). Newly paired peers are transitively introduced to the rest of the mesh.
2. **Single codebase, native OS bridges:** UI and orchestration live in Dart/Flutter (`package:material_ui/material_ui.dart`), talking through a shared `MediaController` contract to platform-specific C++/WinRT + Core Audio (Windows), C++/GIO/D-Bus + PipeWire/PulseAudio (Linux), and Kotlin + AudioManager (Android) bridges.
3. **Change-driven state sync + client-side interpolation:** Nodes broadcast a `state` message only when local media state or volume actually changes. Clients compute live seek-bar progress using wall-clock extrapolation (`MediaState.estimatedPositionAt`) rather than polling over the network.
4. **Mandatory self-session filtering:** Every native bridge explicitly filters out Zync's own media session to prevent control feedback loops.
5. **Local-only privacy:** Discovery is LAN-only mDNS (`_zync._tcp`), TLS uses certificate fingerprint pinning (no external CA), and the Linux MPRIS bridge refuses remote `http(s)://` artwork URLs.

---

## 2. High-Level Architecture

```mermaid
flowchart TD
    subgraph UI["UI Layer (Flutter / package:material_ui)"]
        App["ZyncApp (routing & DI)"]
        DesktopUI["WindowsHostScreen (Windows & Linux)"]
        AndroidUI["AndroidRemoteScreen (Android)"]
        PairUI["MeshPairingView / MeshPairingDialog & QrScannerScreen"]
        FallbackUI["HomeScreen (unsupported OS fallback)"]
    end

    subgraph Core["Core Layer (lib/core/)"]
        Mesh["ZyncMeshNode (full-mesh wss:// :47832 + 2-step propagation)"]
        Proto["ZyncProtocol (JSON v1 messages)"]
        Sec["TlsIdentityManager & PairingPayload"]
        Mdns["BonsoirMdnsService (_zync._tcp)"]
        Store["ZyncStorage (serialized atomic JSON files)"]
        MC["MediaController interface & MediaState"]
    end

    subgraph Platform["Platform Adapters & Native Bridges"]
        WinBridge["Windows: C++20 WinRT GSMTC + Core Audio (zync_winrt_media)"]
        LinBridge["Linux: C++ GIO/D-Bus MPRIS2 + wpctl/pactl worker thread"]
        AndMedia["Android: ZyncMediaListenerService & ZyncAndroidMediaBridge"]
        AndNotif["Android: ZyncRemoteService (Variant B/C) & ZyncAndroidBridge"]
        Shell["DesktopTrayWindowController (tray, window, startup)"]
    end

    App --> DesktopUI
    App --> AndroidUI
    App --> FallbackUI
    DesktopUI --> PairUI
    AndroidUI --> PairUI
    DesktopUI --> Shell

    DesktopUI --> Mesh
    AndroidUI --> Mesh
    DesktopUI --> MC
    AndroidUI --> AndNotif

    Mesh --> Proto
    Mesh --> Sec
    Mesh --> Mdns
    Mesh --> Store
    Mesh --> MC

    MC --> WinBridge
    MC --> LinBridge
    MC --> AndMedia
```

---

## 3. Repository & Module Layout

| Path | Responsibility |
| --- | --- |
| `lib/main.dart` | Calls `WidgetsFlutterBinding.ensureInitialized()` and launches `ZyncApp`. |
| `lib/app/zync_app.dart` | Root `MaterialApp` (`seedColor: 0xFF00668B`, Material 3, light/dark themes), `PrototypePlatformTarget` routing, and dependency injection overrides for tests. |
| `lib/core/media/` | Shared `MediaController` interface (`play`, `pause`, `next`, `previous`, `seek`, `volumeUp`, `volumeDown`, `dispose`), `NoOpMediaController`, `PlaybackStatus`, `MediaCapabilities`, and `MediaState` (including `volumePercent`). |
| `lib/core/protocol/` | Versioned JSON wire protocol (`zync_protocol.dart`), message classes, constants, close codes (`4001`, `4002`, `4003`), and strict decoder. |
| `lib/core/network/` | `ZyncMeshNode` full-mesh `wss://` server/client, deduplication, 2-step transitive propagation, `leaveMesh()` vs `revokePeer()`, multi-endpoint dialing, IPv4 candidate ranking, reconnect backoff, and command routing. |
| `lib/core/security/` | `TlsIdentityManager` (ECDSA P-256 / RSA-2048 X.509 identity, SHA-256 pinning, CSPRNG helpers) and `PairingPayload` (`zync://pair` URI with `alternateHosts`). |
| `lib/core/discovery/` | `BonsoirMdnsService` advertising and discovering `_zync._tcp` on the local network with LAN IPv4 tier ranking. |
| `lib/core/storage/` | `ZyncStorage` serialized atomic `.tmp`-rename persistence (`_writeChain`) for `identity.json`, `paired_peers.json`, and `revoked_peers.json`. |
| `lib/core/l10n/` | Centralized UI strings in `AppStrings` (`app_strings.dart`, English). |
| `lib/features/host/` | `WindowsHostScreen` — compact desktop UI (**shared by both Windows and Linux**). |
| `lib/features/desktop/` | `DesktopMediaCard` — compact notification-style media & volume card used in carousel and list views. |
| `lib/features/remote/` | `AndroidRemoteScreen` and `RemoteDeviceCard` — vertical device list, permissions, Leave Network action, volume controls, and Variant B/C settings sheet. |
| `lib/features/pairing/` | Shared 2-tab `MeshPairingView` (embedded inline on desktop, wrapped in `MeshPairingDialog` on Android) and `QrScannerScreen` (`mobile_scanner`, Android only). |
| `lib/features/prototype/` | **Production code** (`carousel_state.dart`): `NotificationVariant` and `DeviceCarouselState` used by desktop and Android UIs and persisted in `ZyncStorage`. |
| `lib/features/home/` | Minimal fallback `HomeScreen` for unsupported platforms. |
| `lib/platform/` | `media_controller_factory.dart`, OS `MediaController` implementations (`android/`, `linux/`, `windows/`), `AndroidNotificationBridge`, and `DesktopTrayWindowController`. |
| `android/app/src/main/kotlin/dev/zync/zync/` | `MainActivity.kt` (engine caching), `media/` (`ZyncMediaListenerService`, `ZyncAndroidMediaBridge`), and `notification/` (`ZyncRemoteService`, `ZyncAndroidBridge`, `RemoteDevicePayload`). |
| `windows/runner/` | `windows_media_channel.*` and `windows_gsmtc_bridge.*` (compiled into `zync_winrt_media` static lib, linked with `windowsapp.lib` and `ole32.lib`). |
| `linux/runner/` | `my_application.cc`, `linux_media_channel.*`, and `linux_mpris_bridge.*`. |
| `packaging/` | Packaging scripts for Windows `.zip`, Linux `.deb`, and Linux `.AppImage` plus `.desktop` entry. |
| `landing-page/` | Static monochrome-bento landing page with animated K4 mesh demo, direct downloads, and bilingual EN/ES support (deployed to GitHub Pages). |
| `.github/workflows/` | `ci.yml` (format, analyze, test), `release.yml` (multi-platform build & public GitHub Release on `v*` tags), and `pages.yml` (GitHub Pages deployment). |
| `test/` | Unit, loopback `wss://` mesh integration (including 3-device propagation & leave/revoke races), mock platform-channel, and widget tests. |

### Notable Naming & Codebase Conventions

- **Shared desktop screen:** `WindowsHostScreen` (`lib/features/host/windows_host_screen.dart`) serves **both Windows and Linux** (`lib/app/zync_app.dart`).
- **Live `prototype/` directory:** `lib/features/prototype/carousel_state.dart` holds active production types (`NotificationVariant`, `DeviceCarouselState`) referenced by desktop and Android UIs and persisted in `ZyncStorage`.
- **UI package & strings:** UI files import `package:material_ui/material_ui.dart` (not `flutter/material.dart`). User-facing text is centralized in `lib/core/l10n/app_strings.dart`.

---

## 4. Core Subsystems

### 4.1 Media Contract (`lib/core/media/`)

- `MediaController` (`media_controller.dart`) exposes:
  - `Stream<MediaState> get stateStream`
  - `MediaState get currentState`
  - `play()`, `pause()`, `next()`, `previous()`, `seek(Duration position)`, `volumeUp()`, `volumeDown()`, `dispose()`
  - `NoOpMediaController` provides a safe default for unsupported platforms and tests.
- `MediaState` (`media_models.dart`) stores `title`, `artist`, `status`, `position`, `duration`, `updatedAtUtc`, `capabilities` (`MediaCapabilities`: `canPlay`, `canPause`, `canSkipNext`, `canSkipPrevious`, `canSeek`), optional `artworkBytes: Uint8List?`, and optional `volumePercent: int?` (`0..100`). Value equality compares `artworkBytes` byte-for-byte and includes `volumePercent`.
- `PlaybackStatus` enum order is: `stopped`, `playing`, `paused`, `buffering`, `unknown`. **This ordinal order is ABI-coupled to `ZyncPlaybackStatus` in `windows/runner/windows_gsmtc_bridge.h`.**
- `estimatedPositionAt(DateTime nowUtc)` interpolates position linearly while `status == PlaybackStatus.playing`, clamped to `[0, duration]`.

### 4.2 Versioned Wire Protocol (`lib/core/protocol/zync_protocol.dart`)

Constants:
- `zyncProtocolVersion = 1`
- `defaultZyncPort = 47832`
- `wsCloseCodeRevoked = 4001`
- `wsCloseCodeDuplicate = 4002`
- `wsCloseCodeLeft = 4003`

`RemoteMediaAction` wire values: `play`, `pause`, `togglePlayPause`, `next`, `previous`, `seek`, `volumeUp`, `volumeDown`.

Every message is a JSON object requiring `v: 1` and `type`. `decodeZyncMessage(String)` strictly validates version and field types:

| `type` | Class | Key Payload Fields | Purpose |
| --- | --- | --- | --- |
| `pair_request` | `PairRequestMessage` | `pairingCode`, `deviceId`, `deviceName`, `platform`, `certFingerprintSha256`, `listenPort`, optional `host` | Client initiates pairing with the 6-digit code and its certificate identity. |
| `pair_response` | `PairResponseMessage` | `accepted`, optional `serverId`, `serverName`, `platform`, `certFingerprintSha256`, `listenPort`, `authToken`, `reason` | Server accepts/rejects pairing and returns a 32-byte `sharedSecret` (`authToken`). |
| `auth` | `AuthMessage` | `deviceId`, `deviceName`, `authToken`, optional `listenPort` | Reconnect authentication using the stored `sharedSecret`. |
| `auth_response` | `AuthResponseMessage` | `accepted`, optional `serverId`, `serverName`, `reason` | Server accepts/rejects reconnect authentication (`reason: 'left_network'` signals graceful departure rather than revocation). |
| `state` | `MediaStateMessage` | `deviceId`, `deviceName`, `media` (`title`, `artist`, `status`, `positionMs`, `durationMs`, `updatedAtEpochMs`, optional `artworkBase64`, optional `volumePercent` `0..100`, `capabilities`) | Publishes a device's current media and volume snapshot when changed. |
| `command` | `MediaCommandMessage` | `action`, optional `targetDeviceId`, optional `positionMs` (required for `seek`) | Requests a playback or volume action on the remote peer. |
| `peer_introduce` | `PeerIntroduceMessage` | `introId`, `deviceId`, `deviceName`, `platform`, `certFingerprintSha256`, `sharedSecret`, `listenPort`, optional `host`, `alternateHosts`, `introducedBy`, `initiateDial` | Introduces two peers so they establish a direct link (2-step transitive mesh propagation). |
| `peer_introduce_ack` | `PeerIntroduceAckMessage` | `introId`, `accepted`, optional `reason` (`self`, `invalid`, `revoked`, `already_known`) | Listener confirms or rejects a transitive peer introduction. |
| `peer_left` | `PeerLeftMessage` | `deviceId`, optional `reason` | Announces that a peer is voluntarily leaving the mesh (distinct from revocation). |
| `revoked` | `RevokedMessage` | `reason` | Notifies a peer that pairing has been revoked before closing with `4001`. |
| `error` | `ErrorMessage` | `code` (`invalid_message`, `unauthorized`), `message` | Reports malformed payloads or unauthorized requests. |

### 4.3 Full-Mesh Network Node (`lib/core/network/zync_mesh_node.dart`)

`ZyncMeshNode` manages both server and client sides on every platform:

- **Server:** `_bindSecureWithRetry()` calls `HttpServer.bindSecure` on `anyIPv4:47832` (up to 4 retries spaced by `400ms`, then falling back to ephemeral port `0`), upgrading WebSocket requests on `/ws` or `/`.
- **Clients & timeouts:** Pinned outbound `wss://<host>:<port>/ws` connections with `connectTimeout = 10s` and `socket.pingInterval = Duration(seconds: 20)` on both inbound and outbound sockets.
- **Multi-endpoint dialing:** `_openFirstReachablePinnedSocket()` dials the primary host first and races `alternateHosts`/mDNS candidates immediately on primary failure or after a `2500ms` stagger. When mDNS reports a differing IP for an already-live peer, it is stashed into `alternateHosts`.
- **Dial staggering & link deduplication:**
  - Each peer compares UUID strings lexicographically: `localIdentity.deviceId.compareTo(peerId) < 0` prefers the **outbound** link.
  - On startup, the larger-ID peer delays outbound dialing by `largerIdDialDelay = 1200ms`.
  - `_PeerRuntime.inFlightDial` coalesces concurrent outbound dials to the same peer.
  - Dual connects resolve in `_registerAuthenticatedConnection`, setting `closedByDeduplication = true` on the loser and closing it with `wsCloseCodeDuplicate (4002)`.
- **Deferred payload buffering:** Outbound sockets set `authenticatingOutbound = true`. Any `state` or `command` frame arriving before `pair_response`/`auth_response` finishes is queued in `deferredPayloads` and replayed via `_drainDeferredPayloads()` so initial snapshots are never lost.
- **Reconnect backoff:** Exponential schedule `[1s, 2s, 4s, 8s, 10s]`, capped at `10s`. Close `4002` waits `largerIdDialDelay`. Close `4001` or `auth_response(accepted: false)` (except `reason == 'left_network'`) moves the peer to `PeerConnectionStatus.revoked` and stops reconnection.
- **2-step transitive full-mesh propagation:** Triggered after pairing and inbound/outbound authentication via `_introducePeerToMesh()`. The introducer deterministically picks `dialerId` (smaller `deviceId`) and `listenerId` (larger `deviceId`), mints a fresh `introId` and `sharedSecret`, and tracks `_inFlightIntroPairs` / `_pendingIntroductions` with a `10s` timeout. `introAuthGraceRetries` retries transient auth rejections after `1200ms` before falling back to `revoked`.

```mermaid
sequenceDiagram
    participant C as Peer C (Introducer)
    participant L as Peer L (Listener, larger ID)
    participant D as Peer D (Dialer, smaller ID)

    Note over C,L: Step 1 — Register shared secret on listener
    C->>L: peer_introduce (introId, D's cert fp + host + alternateHosts, sharedSecret, initiateDial: false)
    L->>L: Check self / invalid / revoked_peers.json / already_known
    L-->>C: peer_introduce_ack (introId, accepted: true)
    Note over L: Upsert D, set introAuthGraceRetries = 2, schedule 2500ms fallback dial

    Note over C,D: Step 2 — Tell dialer to connect directly
    C->>D: peer_introduce (introId, L's cert fp + host + alternateHosts, sharedSecret, initiateDial: true)
    D->>D: Upsert L, set introAuthGraceRetries = 1, dial immediately
    D->>L: wss:// auth (sharedSecret)
    L-->>D: auth_response (accepted: true)
    D-->>L: state (initial MediaStateMessage)
    L-->>D: state (initial MediaStateMessage)
```

- **`leaveMesh()` vs `revokePeer()`:**
  - **`leaveMesh()`** (voluntary departure): cancels active pairing/introductions, records non-revoked peers in in-memory `_leftPeerIds`, sends `PeerLeftMessage`, closes sockets gracefully with `wsCloseCodeLeft (4003)` (`socket.close()` + `socket.done.timeout(250ms)`), clears local peers, persists an empty `paired_peers.json`, and keeps the `wss://` server listening so the device can re-pair immediately. Peers receiving `peer_left` or close `4003` remove the sender cleanly without marking it revoked. If a departing node receives an inbound `auth` from a peer in `_leftPeerIds`, it replies `AuthResponseMessage(accepted: false, reason: 'left_network')` + close `4003`, which the dialer treats as a clean removal rather than revocation.
  - **`revokePeer()`** (explicit revocation): persists the peer ID into `revoked_peers.json`, sends `RevokedMessage`, and gracefully closes with `wsCloseCodeRevoked (4001)`. Revoked peers are rejected from future transitive introductions until explicitly re-paired.
- **Change-only broadcast & command routing:** `_handleLocalMedia` compares `state == _lastBroadcastState` before encoding once and broadcasting to all authenticated peers. `sendCommand` dispatches local device IDs directly to `_mediaController`; remote IDs route over the active WebSocket (auto-dialing on demand if offline).

### 4.4 Security & Trust Model (`lib/core/security/`)

- **Persistent identity (`tls_identity.dart`):**
  - `TlsIdentityManager.loadOrCreate` stores `<appSupport>/tls/server_cert.pem` and `server_key.pem` atomically (`.tmp` + rename).
  - Generates an **ECDSA P-256 (`prime256v1`)** PKCS#8 key with a 10-year self-signed X.509 certificate (`CN=<deviceName>, O=Zync`, SANs `localhost`, `127.0.0.1`). Validates the PEM against BoringSSL via `toServerSecurityContext()` and falls back to **RSA-2048** if EC fails validation.
- **Pinning & constant-time checks:**
  - Fingerprints are lowercase 64-char SHA-256 hex digests of cert DER (short display format: `ABCD-EF01-2345`).
  - Outbound `HttpClient` verifies peer certs in `badCertificateCallback` using `constantTimeEquals`.
  - Manual pairing uses `probePeerFingerprint(host, port)` to display the fingerprint before the user trusts and pairs.
- **Pairing sessions & URI (`pairing_payload.dart`):**
  - URI format: `zync://pair?v=1&h=<host>&p=<port>&c=<6digits>&fp=<64hex>&id=<serverId>&n=<serverName>&ah=<alt1,alt2>`.
  - `ah` carries comma-separated `alternateHosts` so peers behind multi-NIC or VM adapters can fall back automatically.
  - Pairing sessions expire after **3 minutes** and auto-cancel after **5 failed attempts**. Self-pairing is rejected.

### 4.5 Discovery & Local Storage

- **LAN IPv4 ranking & mDNS (`lib/core/discovery/mdns_service.dart`, `zync_mesh_node.dart`):**
  - `ZyncMeshNode.rankLocalIpv4Candidates()` deprioritizes cellular, VPN, and VM interfaces (`rmnet`, `tun`, `wg`, `tailscale`, `docker`, `vbox`, `wsl`, `hyper-v`, etc.) and prefers physical RFC1918 NICs.
  - `BonsoirMdnsService` advertises and discovers `_zync._tcp` with TXT records `id`, `name`, and `fp` (first 12 hex chars of SHA-256). `_pickBestAddress()` / `_rankIpv4Tier()` prefers physical LAN IPv4 addresses over VirtualBox (`192.168.56.*`), Docker (`172.17.0.1`), and CGNAT (`100.64–127.*`).
  - Matching discovered peers update `lastHost`/`port` (or append to `alternateHosts` if a connection is already live) and dial immediately when offline.
- **Storage (`lib/core/storage/zync_storage.dart`):**
  - `_writeAtomically()` serializes all writes through `_writeChain` to prevent `.tmp` rename races under `getApplicationSupportDirectory()`:
    - `identity.json`: `deviceId`, `deviceName`, `preferredNotificationVariant` (`"B"` | `"C"`), `preferredDesktopView` (`"carousel"` | `"list"`).
    - `paired_peers.json`: JSON array of `PairedPeerRecord` (`deviceId`, `deviceName`, `platform`, `certFingerprintSha256`, `sharedSecret`, `lastHost`, `port`, `pairedAtEpochMs`, `alternateHosts`).
    - `revoked_peers.json`: persistent list of explicitly revoked peer IDs (blocks transitive re-introduction until re-paired).
    - `tls/server_cert.pem` and `tls/server_key.pem`.

---

## 5. Platform Native Bridges, UI & Desktop Shell

All three OS `MediaController` implementations attach their `EventChannel` lazily on the first `stateStream` listener, pull initial state via `getState`, parse `volumePercent` (clamped `0..100`), and forward `volumeUp` / `volumeDown`.

### 5.1 Windows (GSMTC + Core Audio / C++WinRT)

- **Channels:** Method `dev.zync.zync/windows_media`, Event `dev.zync.zync/windows_media_events`.
- **Build:** `windows/runner/windows_gsmtc_bridge.cpp` compiles as a separate C++20 static library (`zync_winrt_media`) linked against `windowsapp.lib` and `ole32.lib`.
- **Threading & marshaling:** Dedicated WinRT MTA worker thread runs a task queue so `.get()` calls never block the UI/STA thread. Callbacks lock `pending_mutex_` and post `WM_APP + 101` to the runner `HWND` so `DrainPendingUpdates()` emits events on the Flutter UI thread.
- **Self-session filter:** `IsOwnZyncSession` checks lowercased `SourceAppUserModelId()` for `"zync"`. Session selection prefers an actively playing non-Zync session, then `GetCurrentSession()`, then the first non-Zync session.
- **System volume (Core Audio):** Uses `IMMDeviceEnumerator` -> `GetDefaultAudioEndpoint(eRender, eMultimedia)` -> `IAudioEndpointVolume` (`kVolumeStepScalar = 0.05f`, auto-unmutes when raising from mute, reports `0` when muted, `-1` when unavailable). `VolumeChangeCallback` pushes OS volume updates to the worker queue.
- **Artwork & playback sync hardening:**
  - Thumbnail cache (512 KB cap) is keyed by `app_id + title + artist` (`cached_artwork_key_`); reloads trigger on track change, missing art, or delayed retries (`400ms` and `1500ms`) via `EnqueueDelayedTask()`.
  - `Play()`/`Pause()` fall back to `TryTogglePlayPauseAsync()` when only toggle is enabled (guarded by current `PlaybackStatus`).
  - `SnapshotsEqual()` ignores `updated_at_epoch_ms` churn and compares `volume_percent`. Commands trigger an immediate refresh plus delayed syncs at `250ms` and `800ms`.
- **Wire map note:** Windows sends `status` as an integer enum index and **flat** capability keys (`canPlay`, `canPause`, `canNext`, `canPrevious`, `canSeek`), plus `"volumePercent"` (`null` when `< 0`).

### 5.2 Linux (MPRIS2 / D-Bus / PipeWire-PulseAudio)

- **Channels:** Method `dev.zync.zync/linux_media`, Event `dev.zync.zync/linux_media_events`.
- **Dedicated worker thread:** `zync::LinuxMprisBridge` runs all blocking D-Bus (`kDbusTimeoutMs = 400`) and volume subprocess work on `std::thread worker_`. GLib main-loop signal handlers (`NameOwnerChanged`, `PropertiesChanged`, `Seeked`) stay non-blocking and schedule coalesced refreshes (`40ms`, or `0ms` for `Seeked`).
- **Async channel marshaling:** `GetCurrentSnapshot()` returns cached state immediately; all control calls (`PlayAsync`, `PauseAsync`, `NextAsync`, `PreviousAsync`, `SeekAsync`, `VolumeUpAsync`, `VolumeDownAsync`) execute on the worker with a `250ms` follow-up refresh. `linux_media_channel.cc` marshals callbacks and replies back to the GTK/GLib main loop via `g_idle_add()` guarded by `std::shared_ptr<std::atomic<bool>> alive_`. `SnapshotsSemanticallyEqual()` tolerates `1500ms` position drift while playing.
- **Volume backend:** Prefers `wpctl` (`@DEFAULT_AUDIO_SINK@`, PipeWire/WirePlumber) over `pactl` (`@DEFAULT_SINK@`, PulseAudio), with `5%` steps, auto-unmute when raising from `0%`, and `2s` polling. Falls back to MPRIS `Player.Volume` if neither CLI is present.
- **Self-session filter & privacy:** Excludes `org.mpris.MediaPlayer2.*` names containing `"zync"`. Reads only local `file://` artwork URLs (cached, 512 KB cap; ignores `http(s)://`).
- **Window:** `my_application.cc` opens a Wayland-safe GTK window at `390×285` and sets the `"zync"` / `tray_icon.png` icon.

### 5.3 Android (Kotlin)

- **Engine persistence (`MainActivity.kt`):** Caches the `FlutterEngine` under `FlutterEngineCache("zync_main_engine")` and overrides `shouldDestroyEngineWithHost() = false`, keeping `ZyncMeshNode` alive after the Activity is swiped away while `ZyncRemoteService` runs.
- **Local media & volume (`dev/zync/zync/media/`):**
  - Channels: Method `dev.zync.zync/android_media` (includes `isNotificationAccessGranted` and `openNotificationAccessSettings`), Event `dev.zync.zync/android_media_events`.
  - `ZyncMediaListenerService` (`NotificationListenerService`) enables `MediaSessionManager.getActiveSessions`.
  - `ZyncAndroidMediaBridge` filters `it.packageName != context.packageName` (mandatory self-session filter), scales artwork to max `320px` JPEG quality 80 (256 KB cap, cached), listens to `android.media.VOLUME_CHANGED_ACTION` for `AudioManager.STREAM_MUSIC`, dispatches `volumeUp`/`volumeDown` via `adjustStreamVolume` with a 3s `PARTIAL_WAKE_LOCK`, and includes `"volumePercent"` in state maps.
- **Remote notification & foreground service (`dev/zync/zync/notification/`):**
  - Bidirectional `MethodChannel('dev.zync.zync/android_notification')`: Dart invokes `startOrUpdateNotification`, `stopNotification`, `getNotificationStatus`, `requestNotificationPermission`, `openBatteryOptimizationSettings`; Kotlin emits `onNotificationAction` (including `volumeUp`, `volumeDown`, and `dismissAndRevoke`).
  - `ZyncRemoteService` (`foregroundServiceType="mediaPlayback"`, `START_STICKY`, channel `zync_media_remote`, base ID `2001`, 5s `PARTIAL_WAKE_LOCK`) renders:
    - **Variant B (default):** Single `MediaSessionCompat("ZyncRemoteB")` + native `MediaStyle` restoring the draggable OS seek bar (`ACTION_SEEK_TO` when `canSeek && durationMs > 0L` with optimistic position update) and cached artwork. With multiple devices, notification actions are `[Prev device, Prev, Play/Pause, Next, Next device]` (compact `[0, 2, 4]`) and custom actions add device switching, `Vol-`, `Vol+`, and `Disconnect`. With a single device, notification actions are `[Vol-, Prev, Play/Pause, Next, Vol+]` (compact `[1, 2, 3]`).
    - **Variant C:** Up to `10` independent `MediaSessionCompat("ZyncRemoteC_$i")` notifications with `[Vol-, Prev, Play/Pause, Next, Vol+]` actions and `artistWithVolume()` (`"$artist · Vol $vol%"`).
  - **`X` / Disconnect button vs Leave Network:** The notification `X` button emits `dismissAndRevoke`, stops the foreground service, and in `AndroidRemoteScreen._handleDismissAndRevoke()` revokes all connected peers and removes revoked peers. The in-app **Leave network** button (`Icons.logout`) calls `ZyncMeshNode.leaveMesh()` and stops the notification cleanly without persisting revocations.

### 5.4 Unified Pairing UI & Desktop Shell

- **Pairing UI (`lib/features/pairing/mesh_pairing_dialog.dart`):** Shared 2-tab `MeshPairingView` (`Show my QR` with IP selector, `alternateHosts` in QR, and auto-rotating 6-digit code; `Pair with device` with Android QR scan, mDNS chips, and manual IP/port/code fingerprint probe-and-trust). Embedded inline on desktop (`WindowsHostScreen`) and wrapped in `MeshPairingDialog` on Android.
- **Desktop Shell (`lib/platform/desktop/desktop_shell_controller.dart`):** `DesktopTrayWindowController` integrates `window_manager`, `tray_manager`, and `launch_at_startup`.
  - Window sizes: minimum `340×240`; `390×285` (carousel), `390×390` (list), `410×520` (pairing), `410×490` (settings).
  - Hide-on-close intercepts `WindowCloseRequestedEvent` and calls `window.hide()` unless quitting via the tray menu.
  - System tray uses `assets/tray_icon.ico` (Windows) and `assets/tray_icon.png` (Linux).

---

## 6. Contributor Invariants & Pitfalls

Preserve these invariants when making changes:

1. **Self-session loop prevention on every OS:** Windows checks `SourceAppUserModelId` for `"zync"`, Linux checks D-Bus bus names for `"zync"`, and Android filters `packageName != context.packageName`.
2. **Windows ABI ordinal & schema asymmetry:** Do not reorder `PlaybackStatus` without updating `windows/runner/windows_gsmtc_bridge.h`. Windows sends integer `status` and flat keys (`canNext`/`canPrevious`), whereas Linux and Android send string `status` and nested `capabilities: {canSkipNext, canSkipPrevious}`.
3. **Mesh deduplication, propagation & `deferredPayloads`:** Both peers must compute opposite `preferOutbound` values (`localId.compareTo(peerId) < 0`). Keep `deferredPayloads` during outbound auth and `introAuthGraceRetries` during 2-step introductions to prevent lost snapshots or false revocations.
4. **`leave_network` (`4003`) vs `revoked` (`4001`):** Voluntary departures must stay distinguishable from revocations—never persist left peers into `revoked_peers.json`. Keep `ZyncStorage._writeChain` serialized.
5. **Android background survival:** Keep `FlutterEngineCache("zync_main_engine")` and `shouldDestroyEngineWithHost() = false` in `MainActivity.kt` so `ZyncMeshNode` survives Activity teardown.
6. **Strict local-only / offline policy:** Never add cloud relays, telemetry, or external HTTP fetches (e.g., keep Linux MPRIS limited to `file://` artwork URLs).
7. **Shared naming & live `prototype/`:** `WindowsHostScreen` powers both Windows and Linux; `lib/features/prototype/carousel_state.dart` is active production code.
8. **Linux non-blocking GLib thread:** Never call blocking D-Bus or subprocess APIs directly on the GTK/GLib main loop; dispatch through `worker_` and reply via `g_idle_add()` guarded by `alive_`.

---

## 7. Testing, CI, Release & Pages Pipelines

### Dependency Injection & Tests

`ZyncApp` accepts overrides (`mediaController`, `storage`, `mdnsService`, `desktopShell`, `meshNode`, `notificationBridge`, `platformTargetOverride`, `autoStartHostServices`) so widget and integration tests run deterministically without OS hardware or persistent directories.

Test coverage under `test/` (9 files):
- **Unit tests:** `media_models_test.dart`, `media_controller_test.dart`, `zync_protocol_test.dart`, `tls_identity_test.dart`, `carousel_and_simulated_test.dart`.
- **Loopback mesh integration:** `zync_mesh_node_test.dart` tests real `wss://` pairing, unauth rejection, dual-dial deduplication, 3-device transitive mesh propagation, `leaveMesh` / `left_network` vs `revokePeer` races, state & volume sync, commands, and revocation.
- **Platform channel mocks:** `android_media_controller_test.dart`, `linux_media_controller_test.dart`.
- **Widget tests:** `zync_app_test.dart` verifies routing and Windows/Linux/Android UI flows (including volume controls and leave-network actions).

### Verification Commands

```bash
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test -r expanded
```

### GitHub Actions Workflows

- [`.github/workflows/ci.yml`](.github/workflows/ci.yml): On pushes to `main` and pull requests, runs on `ubuntu-latest` with Flutter `3.50.3` and GTK/AppIndicator/Avahi dev libs to verify formatting, analysis, and tests.
- [`.github/workflows/release.yml`](.github/workflows/release.yml): Triggered on `v*` tags (or `workflow_dispatch`); runs `verify`, then builds Android APKs (universal + 3 split-ABI), Windows release folder (staged cleanly without `.lib` files and zipped once inside `publish-release` to avoid nested ZIPs), and Linux `.deb`/`.AppImage` (`packaging/linux/build_deb.sh`, `build_appimage.sh`) in parallel, generates `SHA256SUMS.txt`, and publishes the GitHub Release (`draft: false`).
- [`.github/workflows/pages.yml`](.github/workflows/pages.yml): On pushes to `main` (or `workflow_dispatch`), deploys `landing-page/` to GitHub Pages (`https://zahidzta.github.io/zync/`).
