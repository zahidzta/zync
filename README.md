# Zync

Local-network bidirectional media remote control built with Flutter.

Zync lets paired devices on the same local network observe and control media playback from other apps (Spotify, web browsers, desktop players, etc.) without cloud services, accounts, or telemetry.

- **Downloads:** [GitHub Releases](https://github.com/zahidzta/zync/releases)
- **Installation guide:** [docs/INSTALL.md](docs/INSTALL.md) (permissions, firewall rules, GNOME tray extension, and troubleshooting)
- **Architecture:** [architecture.md](architecture.md) (required reading before contributing)

## Features

- **Full-mesh peer-to-peer topology:** every device runs its own encrypted WebSocket (`wss://`) server on TCP port `47832` with a persistent self-signed X.509 certificate and connects directly to all paired peers (`PC <-> Android`, `PC <-> PC`, `Android <-> Android`).
- **Bidirectional control:** play, pause, next track, previous track, and seek bar with live progress interpolation, plus title, artist, album artwork, playback state, duration, and per-player capabilities.
- **Discovery & pairing:** automatic mDNS discovery (`_zync._tcp`) with manual IP entry, QR code scanning, and 6-digit pairing codes with certificate fingerprint pinning.
- **Security:** mandatory pairing, pinned TLS connections, rejection of unpaired commands, and instant device revocation.
- **Self-session filtering:** each OS adapter ignores Zync's own session to prevent control loops.
- **Android UI & notifications:** vertical device list with per-device controls, persistent foreground notification with **Variant B** (default, `MediaStyle` + seek bar + custom device switch actions) and **Variant C** (one `MediaSession` per device), disconnect alerts, and an **`X`** button to dismiss the notification and revoke paired devices.
- **Desktop UI (Windows & Linux):** compact rectangular window (`390x250`) with persisted **Carousel** and **Vertical List** views, system tray hide-on-close, and optional launch at startup.

## Supported Platforms

| Platform | Requirements | Native Media Adapter | Package |
| --- | --- | --- | --- |
| **Android** | API 24+ (Android 7.0+) | `NotificationListenerService` + `MediaSessionManager` | `.apk` (per-ABI or universal) |
| **Windows** | Windows 10 / 11 (x64) | `GlobalSystemMediaTransportControlsSessionManager` | Portable `.zip` |
| **Linux** | x64 with GTK 3 & D-Bus | MPRIS2 over session D-Bus | `.deb` and `.AppImage` |

## Project Layout

```text
.github/workflows/    CI and multi-platform Release workflows
architecture.md       System architecture, wire protocol, and contributor invariants
assets/               Tray icon assets (Windows .ico, Linux .png)
docs/INSTALL.md       End-user installation and troubleshooting guide
landing-page/         Static project landing page with interactive mesh demo
lib/
  app/                Root MaterialApp and platform routing
  core/
    discovery/        mDNS discovery and broadcast (Bonsoir)
    l10n/             Centralized UI strings (English)
    media/            Shared MediaController interface and state models
    network/          Full-mesh wss:// node with deduplication & reconnect
    protocol/         Versioned JSON protocol
    security/         X.509 identity, SHA-256 pinning, and pairing payloads
    storage/          Local JSON persistence for identity and paired peers
  features/
    desktop/          Compact desktop media card (Carousel / Vertical List)
    host/             Desktop screen (Windows & Linux)
    pairing/          Universal mesh pairing dialog and QR scanner
    remote/           Android vertical device list and settings sheet
  platform/           Windows, Linux, Android, and desktop shell adapters
android/              Kotlin notification service and MediaSession bridge
linux/                C++ MPRIS2 D-Bus bridge and channel
windows/              C++ GSMTC bridge and channel
packaging/            Linux (.desktop, .deb, .AppImage) and Windows (.zip) scripts
test/                 Unit, mesh integration, and widget tests
```

## Contributing

> **Before contributing to Zync, please read [architecture.md](architecture.md).** It documents the symmetric full-mesh `wss://` topology, JSON v1 protocol, native OS media bridges, and critical contributor invariants (such as self-session loop prevention, Windows ABI coupling, and Android foreground service survival).

When submitting a pull request:

1. Read [architecture.md](architecture.md) to ensure your changes preserve existing security, protocol, and platform-bridge invariants.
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

Push a version tag (for example `v0.1.0`) to trigger [`.github/workflows/release.yml`](.github/workflows/release.yml), which verifies formatting, analysis, and tests, then builds and uploads the following assets to a **draft** GitHub Release for you to review and publish manually:

- `zync-<version>-android-arm64-v8a.apk`
- `zync-<version>-android-armeabi-v7a.apk`
- `zync-<version>-android-x86_64.apk`
- `zync-<version>-android-universal.apk`
- `zync-<version>-windows-x64.zip`
- `zync_<version>_amd64.deb`
- `Zync-<version>-x86_64.AppImage`
- `SHA256SUMS.txt`

See [docs/INSTALL.md](docs/INSTALL.md) for optional Android release signing secrets and installation instructions.
