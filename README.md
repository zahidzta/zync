<h1>
  <img src="landing-page/assets/zync.png" alt="Zync icon" width="40" align="absmiddle" />
  Zync
</h1>

Local-network bidirectional media remote control built with Flutter.

Zync lets paired devices on the same local network observe and control media playback and system volume across other apps (Spotify, web browsers, VLC, etc.) without cloud services, accounts, or telemetry.

<p align="center">
  <img src="landing-page/assets/example.gif" alt="Zync demo showing cross-device media control" width="760" />
</p>

- **Website:** [zahidzta.github.io/zync](https://zahidzta.github.io/zync/)
- **Downloads:** [GitHub Releases](https://github.com/zahidzta/zync/releases)
- **Installation guide:** [docs/INSTALL.md](docs/INSTALL.md) (permissions, firewall rules, GNOME tray extension, and troubleshooting)
- **Architecture:** [architecture.md](architecture.md) (required reading before contributing)

## Features

- **Full-mesh peer-to-peer topology:** every device runs its own encrypted WebSocket (`wss://`) server on TCP port `47832` with a persistent self-signed X.509 certificate and connects directly to all paired peers (`PC <-> Android`, `PC <-> PC`, `Android <-> Android`) with automatic 2-step transitive mesh propagation.
- **Bidirectional media & volume control:** play, pause, next track, previous track, seek bar with live progress interpolation, system volume up/down controls with current volume label (`Vol XX%`), title, artist, album artwork, playback state, duration, and per-player capabilities.
- **Discovery & pairing:** automatic mDNS discovery (`_zync._tcp`) with physical LAN IPv4 ranking, manual IP entry, QR code scanning with alternate host candidates, and 6-digit pairing codes with SHA-256 certificate fingerprint pinning.
- **Security & network controls:** mandatory pairing, pinned TLS connections, rejection of unpaired commands, instant peer revocation, and a voluntary **Leave network** action (`4003`) distinct from revocation (`4001`).
- **Self-session filtering:** each OS adapter ignores Zync's own session to prevent control loops.
- **Android UI & notifications:** vertical device list with per-device controls, persistent foreground notification with **Variant B** (default, native `MediaStyle` draggable seek bar + device switch arrows + volume controls) and **Variant C** (one `MediaSession` per device), and an **`X`** button to dismiss the notification and revoke paired devices.
- **Desktop UI (Windows & Linux):** compact rectangular window (`390x285`) with persisted **Carousel** and **Vertical List** views, unified inline pairing tabs, system tray hide-on-close, and optional launch at startup.

## Supported Platforms

| Platform | Requirements | Native Media & Volume Adapter | Package |
| --- | --- | --- | --- |
| **Android** | API 24+ (Android 7.0+) | `NotificationListenerService` + `MediaSessionManager` + `AudioManager` | `.apk` (universal or per-ABI) |
| **Windows** | Windows 10 / 11 (x64) | `GlobalSystemMediaTransportControlsSessionManager` + Core Audio | Portable `.zip` |
| **Linux** | x64 with GTK 3 & D-Bus | MPRIS2 over session D-Bus + `wpctl`/`pactl` (worker thread) | `.AppImage` and `.deb` |

## Project Layout

```text
.github/workflows/    CI, multi-platform Release, and GitHub Pages workflows
architecture.md       System architecture, wire protocol, and contributor invariants
assets/               Tray icon assets (Windows .ico, Linux .png)
docs/INSTALL.md       End-user installation and troubleshooting guide
landing-page/         Static project landing page with mesh demo & direct downloads
lib/
  app/                Root MaterialApp and platform routing
  core/
    discovery/        mDNS discovery and broadcast (Bonsoir)
    l10n/             Centralized UI strings (English)
    media/            Shared MediaController interface and state models
    network/          Full-mesh wss:// node, propagation, leave/revoke & reconnect
    protocol/         Versioned JSON v1 protocol
    security/         X.509 identity, SHA-256 pinning, and pairing payloads
    storage/          Serialized atomic JSON persistence for identity, peers & revocations
  features/
    desktop/          Compact desktop media & volume card (Carousel / Vertical List)
    host/             Desktop screen (Windows & Linux)
    pairing/          Unified MeshPairingView / MeshPairingDialog and QR scanner
    prototype/        Production carousel state and notification variant enums
    remote/           Android vertical device list and settings sheet
  platform/           Windows, Linux, Android, and desktop shell adapters
android/              Kotlin notification service, MediaSession, and AudioManager bridge
linux/                C++ MPRIS2 D-Bus and volume bridge (worker thread)
windows/              C++ GSMTC and Core Audio bridge
packaging/            Linux (.desktop, .deb, .AppImage) and Windows (.zip) scripts
test/                 Unit, loopback mesh integration, and widget tests
```

## Contributing

> **Before contributing to Zync, you must read [architecture.md](architecture.md).** It documents the symmetric full-mesh `wss://` topology, 2-step transitive propagation, JSON v1 protocol, `leave_network` vs `revoked` semantics, native OS media/volume bridges, and critical contributor invariants.

When submitting a pull request:

1. Read [architecture.md](architecture.md) to ensure your changes preserve existing security, protocol, threading, and platform-bridge invariants.
2. Keep UI strings centralized in `lib/core/l10n/app_strings.dart`, code comments and `.md` files in English, and avoid introducing cloud dependencies or telemetry.
3. Run the formatting, static analysis, and test checks listed below before opening a PR.

## Development Commands

```bash
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build windows --release
flutter build apk --release
flutter build apk --release --split-per-abi
flutter build linux --release
```

## Release Artifacts

Push a version tag (for example `v1.0.0`) to trigger [`.github/workflows/release.yml`](.github/workflows/release.yml), which verifies formatting, analysis, and tests, then builds and publishes the following assets to GitHub Releases:

- `zync-<version>-android-universal.apk`
- `zync-<version>-android-arm64-v8a.apk`
- `zync-<version>-android-armeabi-v7a.apk`
- `zync-<version>-android-x86_64.apk`
- `zync-<version>-windows-x64.zip` (single top-level folder with `zync.exe` and runtime files)
- `zync_<version>_amd64.deb`
- `Zync-<version>-x86_64.AppImage`
- `SHA256SUMS.txt`

See [docs/INSTALL.md](docs/INSTALL.md) for optional Android release signing secrets and installation instructions.
