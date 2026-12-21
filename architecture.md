# Zync Architecture

This document describes the architecture, wire protocol, security model, native OS bridges, and contributor invariants of **Zync**. Reading this document is required before contributing code or documentation changes.

For end-user setup, permissions, firewalls, and release publishing, see [docs/INSTALL.md](docs/INSTALL.md).

---

## 1. Overview & Core Design Principles

Zync is a local-network, bidirectional media remote control built with Flutter. It observes and controls media playback from other applications (Spotify, web browsers, VLC, etc.) across paired **Android**, **Windows**, and **Linux** devices—without cloud relays, user accounts, or telemetry.

Core principles:

1. **Symmetric full-mesh peer-to-peer topology:** Every device (desktop or Android) runs its own TLS-encrypted WebSocket (`wss://`) server on TCP port `47832` with a persistent self-signed X.509 certificate and connects directly to all paired peers (`PC <-> Android`, `PC <-> PC`, `Android <-> Android`).
2. **Single codebase, native OS bridges:** UI and orchestration live in Dart/Flutter (`package:material_ui/material_ui.dart`), talking through a shared `MediaController` contract to platform-specific C++/WinRT (Windows), C++/GIO/D-Bus (Linux), and Kotlin (Android) bridges.
3. **Change-driven state sync + client-side interpolation:** Nodes broadcast a `state` message only when local media state actually changes. Clients compute live seek-bar progress using wall-clock extrapolation (`MediaState.estimatedPositionAt`) rather than polling over the network or IPC.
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
        PairUI["MeshPairingDialog & QrScannerScreen"]
        FallbackUI["HomeScreen (unsupported OS fallback)"]
    end

    subgraph Core["Core Layer (lib/core/)"]
        Mesh["ZyncMeshNode (full-mesh wss:// :47832)"]
        Proto["ZyncProtocol (JSON v1 messages)"]
        Sec["TlsIdentityManager & PairingPayload"]
        Mdns["BonsoirMdnsService (_zync._tcp)"]
        Store["ZyncStorage (atomic JSON files)"]
        MC["MediaController interface & MediaState"]
    end

    subgraph Platform["Platform Adapters & Native Bridges"]
        WinBridge["Windows: C++20 WinRT GSMTC (windows_gsmtc_bridge)"]
        LinBridge["Linux: C++ GIO/D-Bus MPRIS2 (linux_mpris_bridge)"]
        AndMedia["Android: ZyncMediaListenerService & ZyncAndroidMediaBridge"]
        AndNotif["Android: ZyncRemoteService & ZyncAndroidBridge"]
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
| `lib/core/media/` | Shared `MediaController` interface, `NoOpMediaController`, `PlaybackStatus`, `MediaCapabilities`, and `MediaState`. |
| `lib/core/protocol/` | Versioned JSON wire protocol (`zync_protocol.dart`), message classes, constants, and strict decoder. |
| `lib/core/network/` | `ZyncMeshNode` full-mesh `wss://` server/client, deduplication, reconnect backoff, pairing, revocation, and command routing. |
| `lib/core/security/` | `TlsIdentityManager` (ECDSA P-256 / RSA-2048 X.509 identity, SHA-256 pinning, CSPRNG helpers) and `PairingPayload` (`zync://pair` URI). |
| `lib/core/discovery/` | `BonsoirMdnsService` advertising and discovering `_zync._tcp` on the local network. |
| `lib/core/storage/` | `ZyncStorage` atomic `.tmp`-rename persistence for `identity.json` and `paired_peers.json`. |
| `lib/core/l10n/` | Centralized UI strings in `AppStrings` (`app_strings.dart`, currently English). |
| `lib/features/host/` | `WindowsHostScreen` — compact desktop UI (**shared by both Windows and Linux**). |
| `lib/features/desktop/` | `DesktopMediaCard` — compact notification-style media card used in carousel and list views. |
| `lib/features/remote/` | `AndroidRemoteScreen` and `RemoteDeviceCard` — vertical device list, permissions, and Variant B/C settings sheet. |
| `lib/features/pairing/` | Unified `MeshPairingDialog` (`Show my QR / Code` and `Pair with device` tabs) and `QrScannerScreen` (`mobile_scanner`, Android only). |
| `lib/features/prototype/` | **Production code** (not dead scaffolding): `NotificationVariant`, `DeviceCarouselState`, and `SimulatedDevicePool`. |
| `lib/features/home/` | Minimal fallback `HomeScreen` for unsupported platforms. |
| `lib/platform/` | `media_controller_factory.dart`, OS `MediaController` implementations (`android/`, `linux/`, `windows/`), `AndroidNotificationBridge`, and `DesktopTrayWindowController`. |
| `android/app/src/main/kotlin/dev/zync/zync/` | `MainActivity.kt` (engine caching), `media/` (`ZyncMediaListenerService`, `ZyncAndroidMediaBridge`), and `notification/` (`ZyncRemoteService`, `ZyncAndroidBridge`, `RemoteDevicePayload`). |
| `windows/runner/` | `windows_media_channel.*` and `windows_gsmtc_bridge.*` (compiled into `zync_winrt_media` static lib). |
| `linux/runner/` | `my_application.cc`, `linux_media_channel.*`, and `linux_mpris_bridge.*`. |
| `packaging/` | Packaging scripts for Windows `.zip`, Linux `.deb`, and Linux `.AppImage` plus `.desktop` entry. |
| `.github/workflows/` | `ci.yml` (format, analyze, test) and `release.yml` (multi-platform release builds on `v*` tags). |
| `test/` | Unit, loopback `wss://` mesh integration, mock platform-channel, and widget tests. |

### Notable Naming & Codebase Conventions

- **Shared desktop screen:** `WindowsHostScreen` (`lib/features/host/windows_host_screen.dart`) serves **both Windows and Linux** (`lib/app/zync_app.dart:110-120`).
- **Live `prototype/` directory:** `lib/features/prototype/carousel_state.dart` and `lib/features/prototype/simulated_devices.dart` hold active production types (`NotificationVariant`, `DeviceCarouselState`, and `SimulatedDevicePool`), referenced by desktop and Android UIs and persisted in `ZyncStorage`.
- **UI package & strings:** UI files import `package:material_ui/material_ui.dart` (not `flutter/material.dart`). User-facing text is centralized in `lib/core/l10n/app_strings.dart`.

---

## 4. Core Subsystems

### 4.1 Media Contract (`lib/core/media/`)

- `MediaController` (`media_controller.dart:6-67`) exposes:
  - `Stream<MediaState> get stateStream`
  - `MediaState get currentState`
  - `play()`, `pause()`, `next()`, `previous()`, `seek(Duration position)`, `dispose()`
  - `NoOpMediaController` provides a safe default for unsupported platforms and tests.
- `MediaState` (`media_models.dart`) stores `title`, `artist`, `status`, `position`, `duration`, `updatedAtUtc`, `capabilities` (`MediaCapabilities`: `canPlay`, `canPause`, `canSkipNext`, `canSkipPrevious`, `canSeek`), and optional `artworkBytes: Uint8List?`. Value equality compares `artworkBytes` byte-for-byte.
- `PlaybackStatus` enum order is: `stopped`, `playing`, `paused`, `buffering`, `unknown`. **This ordinal order is ABI-coupled to `ZyncPlaybackStatus` in `windows/runner/windows_gsmtc_bridge.h:12-18`.**
- `estimatedPositionAt(DateTime nowUtc)` (`media_models.dart:136-149`) interpolates position linearly while `status == PlaybackStatus.playing`, clamped to `[0, duration]`.

### 4.2 Versioned Wire Protocol (`lib/core/protocol/zync_protocol.dart`)

Constants:
- `zyncProtocolVersion = 1`
- `defaultZyncPort = 47832`
- `wsCloseCodeRevoked = 4001`
- `wsCloseCodeDuplicate = 4002`

`RemoteMediaAction` wire values: `play`, `pause`, `togglePlayPause`, `next`, `previous`, `seek`.

Every message is a JSON object requiring `v: 1` and `type`. `decodeZyncMessage(String)` strictly validates version and field types:

| `type` | Class | Key Payload Fields | Purpose |
| --- | --- | --- | --- |
| `pair_request` | `PairRequestMessage` | `pairingCode`, `deviceId`, `deviceName`, `platform`, `certFingerprintSha256`, `listenPort`, optional `host` | Client initiates pairing with the 6-digit code and its own certificate identity. |
| `pair_response` | `PairResponseMessage` | `accepted`, optional `serverId`, `serverName`, `platform`, `certFingerprintSha256`, `listenPort`, `authToken`, `reason` | Server accepts/rejects pairing and returns a 32-byte `sharedSecret` (`authToken`). |
| `auth` | `AuthMessage` | `deviceId`, `deviceName`, `authToken`, optional `listenPort` | Reconnect authentication using the stored `sharedSecret`. |
| `auth_response` | `AuthResponseMessage` | `accepted`, optional `serverId`, `serverName`, `reason` | Server accepts/rejects reconnect authentication. |
| `state` | `MediaStateMessage` | `deviceId`, `deviceName`, `media` (`title`, `artist`, `status`, `positionMs`, `durationMs`, `updatedAtEpochMs`, optional `artworkBase64`, `capabilities`) | Publishes a device's current media snapshot when changed. |
| `command` | `MediaCommandMessage` | `action`, optional `targetDeviceId`, optional `positionMs` (required for `seek`) | Requests a playback action on the remote peer. |
| `revoked` | `RevokedMessage` | `reason` | Notifies a peer that pairing has been revoked before closing with `4001`. |
| `error` | `ErrorMessage` | `code` (`invalid_message`, `unauthorized`), `message` | Reports malformed payloads or unauthorized requests. |

### 4.3 Full-Mesh Network Node (`lib/core/network/zync_mesh_node.dart`)

`ZyncMeshNode` manages both server and client sides on every platform:

- **Server:** `HttpServer.bindSecure` on `anyIPv4:47832` (up to 4 bind retries spaced by 400ms), upgrading WebSocket requests on `/ws` or `/`.
- **Clients:** Pinned outbound `wss://<host>:<port>/ws` connections with `socket.pingInterval = Duration(seconds: 20)` on both inbound and outbound sockets.
- **Dial staggering & link deduplication:**
  - Each peer compares UUID strings lexicographically: `localIdentity.deviceId.compareTo(peerId) < 0` prefers the **outbound** link.
  - On startup, the node with the larger `deviceId` delays its outbound dial by `largerIdDialDelay = 1200ms` so the smaller-ID peer connects first.
  - If both sides still connect simultaneously, `_registerAuthenticatedConnection` keeps the preferred direction (or newer socket on tie), sets `closedByDeduplication = true` on the loser, and closes it with `wsCloseCodeDuplicate (4002)`.
- **Deferred payload buffering:** Outbound sockets set `authenticatingOutbound = true`. Any `state` or `command` frame arriving before `pair_response`/`auth_response` finishes is queued in `deferredPayloads` and replayed via `_drainDeferredPayloads` so initial state snapshots are never lost.
- **Reconnect backoff:** Exponential schedule `[1s, 2s, 4s, 8s, 10s]`, capped at `10s`. Closing with `4002` waits `largerIdDialDelay`. Closing with `4001` or receiving `auth_response(accepted: false)` moves the peer to `PeerConnectionStatus.revoked` and stops reconnection.
- **Change-only broadcast:** `_handleLocalMedia` compares `state == _lastBroadcastState` before encoding once and broadcasting to all authenticated peers.
- **Command routing:** `sendCommand` dispatches local device IDs directly to `_mediaController`; remote IDs go over the active WebSocket (auto-dialing on demand if offline).

```mermaid
sequenceDiagram
    participant A as Peer A (Initiator)
    participant B as Peer B (Responder)

    Note over A,B: TLS handshake (SHA-256 cert fingerprint pinned via badCertificateCallback)
    A->>B: pair_request (6-digit code, deviceId, fp)
    B->>B: Verify code (constant-time, TTL 3m, max 5 attempts)
    B-->>A: pair_response (accepted: true, authToken, serverId, fp)
    Note over A,B: Both persist PairedPeerRecord in paired_peers.json
    B-->>A: state (initial MediaStateMessage)
    A->>B: state (initial MediaStateMessage)

    A->>B: command (action: "pause" / "seek")
    B->>B: Local MediaController executes action
    B-->>A: state (updated MediaStateMessage)

    Note over A,B: Revocation
    A->>B: revoked (reason) + WS close 4001
    B->>B: Mark peer PeerConnectionStatus.revoked & stop reconnect
```

### 4.4 Security & Trust Model (`lib/core/security/`)

- **Persistent identity (`tls_identity.dart`):**
  - `TlsIdentityManager.loadOrCreate` stores `<appSupport>/tls/server_cert.pem` and `server_key.pem` atomically (`.tmp` + rename).
  - Generates an **ECDSA P-256 (`prime256v1`)** PKCS#8 key with a 10-year self-signed X.509 certificate (`CN=<deviceName>, O=Zync`, SANs `localhost`, `127.0.0.1`). Validates the PEM against BoringSSL via `toServerSecurityContext()` and falls back to **RSA-2048** if EC fails validation (and regenerates corrupted stored files).
- **Pinning & constant-time checks:**
  - Fingerprints are lowercase 64-char SHA-256 hex digests of cert DER (short display format: `ABCD-EF01-2345`).
  - Outbound `HttpClient` verifies peer certs in `badCertificateCallback` using `constantTimeEquals`.
  - Manual pairing uses `probePeerFingerprint(host, port)` to show the certificate fingerprint before the user trusts and pairs.
- **Pairing sessions & URI (`pairing_payload.dart`):**
  - URI format: `zync://pair?v=1&h=<host>&p=<port>&c=<6digits>&fp=<64hex>&id=<serverId>&n=<serverName>`.
  - `PairingPayload.parse` strictly validates scheme, `v == 1`, port range `1..65535`, 6-digit code, 64-char hex fingerprint, and non-empty `serverId`.
  - Pairing sessions expire after **3 minutes** and auto-cancel after **5 failed attempts**. Self-pairing is rejected.

### 4.5 Discovery & Local Storage

- **mDNS (`lib/core/discovery/mdns_service.dart`):**
  - `BonsoirMdnsService` advertises and discovers `_zync._tcp` with TXT records `id`, `name`, and `fp` (first 12 hex chars of SHA-256).
  - Prefers non-loopback, non-link-local IPv4 addresses and swallows Avahi/multicast errors gracefully.
  - When a discovered peer's `fp` matches a pinned peer's fingerprint prefix, `ZyncMeshNode` updates `lastHost`/`port` in storage and dials immediately if offline.
- **Storage (`lib/core/storage/zync_storage.dart`):**
  - Persists atomically under `getApplicationSupportDirectory()`:
    - `identity.json`: `deviceId`, `deviceName`, `preferredNotificationVariant` (`"B"` | `"C"`), `preferredDesktopView` (`"carousel"` | `"list"`).
    - `paired_peers.json`: JSON array of `PairedPeerRecord` (`deviceId`, `deviceName`, `platform`, `certFingerprintSha256`, `sharedSecret`, `lastHost`, `port`, `pairedAtEpochMs`).
    - `tls/server_cert.pem` and `tls/server_key.pem`.

---

## 5. Platform Native Bridges & Desktop Shell

All three OS `MediaController` implementations attach their `EventChannel` lazily on the first `stateStream` listener and pull initial state via `getState`.

### 5.1 Windows (GSMTC / C++WinRT)

- **Channels:** Method `dev.zync.zync/windows_media`, Event `dev.zync.zync/windows_media_events`.
- **Build:** `windows/runner/windows_gsmtc_bridge.cpp` compiles as a separate C++20 static library (`zync_winrt_media`) linked against `windowsapp.lib` to isolate C++/WinRT flags from the Flutter runner.
- **Threading & marshaling:** Dedicated WinRT MTA worker thread runs a task queue so `.get()` calls never block the UI/STA thread. GSMTC callbacks lock `pending_mutex_` and post `WM_APP + 101` to the runner `HWND` so `DrainPendingUpdates()` emits events on the Flutter UI thread (`windows/runner/flutter_window.cpp`).
- **Self-session filter:** `IsOwnZyncSession` checks lowercased `SourceAppUserModelId()` for `"zync"`. Session selection prefers an actively playing non-Zync session, then `GetCurrentSession()`, then the first non-Zync session.
- **Media details:** Reads `Thumbnail()` up to 512 KB (`kMaxArtworkBytes = 524288`). Normalizes `Position - StartTime` and converts WinRT `DateTime` ticks to Unix epoch ms (adding `StartTime` back on `Seek`). Falls back to `TryTogglePlayPauseAsync` if discrete Play/Pause controls are unavailable.
- **Wire map note:** Windows sends `status` as an integer enum index and **flat** capability keys (`canPlay`, `canPause`, `canNext`, `canPrevious`, `canSeek`), unlike Linux and Android.

### 5.2 Linux (MPRIS2 / D-Bus / GIO)

- **Channels:** Method `dev.zync.zync/linux_media`, Event `dev.zync.zync/linux_media_events`.
- **Event loop:** `zync::LinuxMediaChannel` runs on the GLib main loop (`linux/runner/my_application.cc`), setting a Wayland-safe default GTK window size of `390x250` without forcing screen coordinates.
- **D-Bus bridge (`linux/runner/linux_mpris_bridge.cc`):** Connects to `G_BUS_TYPE_SESSION` with a `400ms` sync timeout and watches `NameOwnerChanged`, `PropertiesChanged` on `org.mpris.MediaPlayer2.Player`, and `Seeked`.
- **Self-session filter:** Scans `org.mpris.MediaPlayer2.*` bus names and excludes any name containing `"zync"`.
- **Player priority:** `playing` > `paused` or non-empty `xesam:title` > first available player.
- **Media details:** Reads only local `file://` artwork URLs (cached, 512 KB cap; ignores `http(s)://` to remain strictly offline). `Seek` uses `SetPosition(track_id, pos_us)` when `mpris:trackid` is a valid D-Bus object path, otherwise falls back to relative `Seek(delta_us)`.

### 5.3 Android (Kotlin)

- **Engine persistence (`MainActivity.kt`):** Caches the `FlutterEngine` under `FlutterEngineCache` key `"zync_main_engine"` and overrides `shouldDestroyEngineWithHost() = false`, keeping `ZyncMeshNode` alive after the Activity is swiped away while `ZyncRemoteService` runs.
- **Local media capture (`dev/zync/zync/media/`):**
  - Channels: Method `dev.zync.zync/android_media` (includes `isNotificationAccessGranted` and `openNotificationAccessSettings`), Event `dev.zync.zync/android_media_events`.
  - `ZyncMediaListenerService` (`NotificationListenerService`) enables `MediaSessionManager.getActiveSessions`.
  - `ZyncAndroidMediaBridge` filters `it.packageName != context.packageName` (mandatory self-session filter), scales artwork to max `320px` JPEG quality 80 (256 KB cap, cached), and holds a 3s `PARTIAL_WAKE_LOCK` (`zync:android_media_command`) when dispatching transport commands.
- **Remote notification & foreground service (`dev/zync/zync/notification/`):**
  - Bidirectional `MethodChannel('dev.zync.zync/android_notification')`: Dart invokes `startOrUpdateNotification`, `stopNotification`, `getNotificationStatus`, `requestNotificationPermission`, `openBatteryOptimizationSettings`; Kotlin emits `onNotificationAction`.
  - `ZyncRemoteService` (`foregroundServiceType="mediaPlayback"`, `START_STICKY`, channel `zync_media_remote`, base ID `2001`, 5s `PARTIAL_WAKE_LOCK`) renders:
    - **Variant B (default):** Single `MediaSessionCompat("ZyncRemoteB")` + `MediaStyle` with seek bar. With multiple devices, shows Prev/Next device chevrons as notification actions and `PlaybackStateCompat.CustomAction` plus `CUSTOM_DISMISS_REVOKE` (`X`).
    - **Variant C:** Up to `10` independent `MediaSessionCompat("ZyncRemoteC_$i")` notifications (OS media carousel on Android 11+, stacked cards on Android 10).
  - **`X` / Disconnect button:** Emits `dismissAndRevoke` to Dart, releases all `MediaSessionCompat` instances, cancels all notifications, and stops the foreground service. Dart (`android_remote_screen.dart:468-489`) **revokes/removes all paired peers** and disables simulated devices.
  - `RemoteDevicePayload.kt` performs wall-clock `estimatedPositionMs` and generates cached 192×192 monogram artwork when no album art is present.

### 5.4 Desktop Shell (`lib/platform/desktop/desktop_shell_controller.dart`)

`DesktopTrayWindowController` integrates `window_manager`, `tray_manager`, and `launch_at_startup`:
- **Dynamic window sizes:** Minimum `340×210`; initial `390×250` (carousel), `390×390` (list), `410×490` (pairing/settings).
- **Hide-on-close:** Intercepts `WindowCloseRequestedEvent` and calls `window.hide()` unless quitting via the tray menu.
- **System tray:** Uses `assets/tray_icon.ico` (Windows) and `assets/tray_icon.png` (Linux). Left-click toggles visibility, double-click shows/focuses, right-click opens `Show / Hide Zync`, `Add device`, and `Quit Zync` (which stops `ZyncMeshNode` before exiting).
- **Startup:** Registers `dev.zync.zync` (`Zync`) pointing to `Platform.resolvedExecutable`.

---

## 6. Contributor Invariants & Pitfalls

Preserve these invariants when making changes:

1. **Self-session loop prevention on every OS:** Windows checks `SourceAppUserModelId` for `"zync"`, Linux checks D-Bus bus names for `"zync"`, and Android filters `packageName != context.packageName`. Removing or weakening this causes infinite control feedback loops.
2. **Windows ABI ordinal & schema asymmetry:** Do not reorder `PlaybackStatus` without updating `windows/runner/windows_gsmtc_bridge.h:12-18`. Remember Windows sends integer `status` and flat keys (`canNext`/`canPrevious`), whereas Linux and Android send string `status` and nested `capabilities: {canSkipNext, canSkipPrevious}`.
3. **Mesh deduplication & `deferredPayloads`:** Both peers must compute opposite `preferOutbound` values (`localId.compareTo(peerId) < 0`) so dual connects converge to one socket. Do not drop `deferredPayloads` during outbound auth, or initial remote `state` messages are lost.
4. **Android background survival:** Keep `FlutterEngineCache("zync_main_engine")` and `shouldDestroyEngineWithHost() = false` in `MainActivity.kt` so `ZyncMeshNode` survives Activity teardown. Remember Android local media capture requires user-granted Notification Access.
5. **Strict local-only / offline policy:** Never add cloud relays, telemetry, or external HTTP fetches (e.g., keep Linux MPRIS limited to `file://` artwork URLs).
6. **Production status & shared naming:** `WindowsHostScreen` powers both Windows and Linux; `lib/features/prototype/` contains active production code (`NotificationVariant`, `DeviceCarouselState`, `SimulatedDevicePool`).
7. **Android `X` button semantics:** `dismissAndRevoke` intentionally revokes **all** paired peers and stops the foreground service—it is not merely a hide-notification button.

---

## 7. Testing, CI & Release Pipeline

### Dependency Injection & Tests

`ZyncApp` accepts overrides (`mediaController`, `storage`, `mdnsService`, `desktopShell`, `meshNode`, `notificationBridge`, `platformTargetOverride`, `autoStartHostServices`) so widget and integration tests run deterministically without OS hardware or persistent directories.

Test coverage under `test/` (9 files):
- **Unit tests:** `media_models_test.dart`, `media_controller_test.dart`, `zync_protocol_test.dart`, `tls_identity_test.dart`, `carousel_and_simulated_test.dart`.
- **Loopback mesh integration:** `zync_mesh_node_test.dart` tests real `wss://` pairing, unauth rejection, dual-dial deduplication on reconnect, state sync, commands, and revocation between two `ZyncMeshNode` instances.
- **Platform channel mocks:** `android_media_controller_test.dart`, `linux_media_controller_test.dart`.
- **Widget tests:** `zync_app_test.dart` verifies routing and Windows/Linux/Android UI flows.

### Verification Commands

```bash
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test -r expanded
```

### CI & Release Workflows

- [`.github/workflows/ci.yml`](.github/workflows/ci.yml): On pushes to `main` and pull requests, runs on `ubuntu-latest` with Flutter `3.50.3` and GTK/AppIndicator/Avahi dev libs to verify formatting, analysis, and tests.
- [`.github/workflows/release.yml`](.github/workflows/release.yml): Triggered on `v*` tags (or `workflow_dispatch`); runs `verify`, then builds Android APKs (universal + 3 split-ABI), Windows portable `.zip` (`packaging/windows/package_windows_zip.ps1`), and Linux `.deb`/`.AppImage` (`packaging/linux/build_deb.sh`, `build_appimage.sh`) in parallel, generates `SHA256SUMS.txt`, and creates a **draft** GitHub Release.
