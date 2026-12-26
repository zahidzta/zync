# Zync Installation Guide

This guide covers installing, permitting, configuring firewalls for, and pairing Zync on **Android**, **Windows**, and **Linux**.

All downloads are published on the [Zync Releases page](https://github.com/zahidzta/zync/releases).

## Verify Downloads (Optional)

Each release includes `SHA256SUMS.txt`. You can verify downloaded files before installing:

```bash
# Linux / Git Bash
sha256sum -c SHA256SUMS.txt --ignore-missing
```

```powershell
# Windows PowerShell
Get-FileHash .\zync-0.1.0-windows-x64.zip -Algorithm SHA256
```

---

## Android (API 24+)

### 1. Download and install the APK

- For almost all modern phones, download `zync-<version>-android-arm64-v8a.apk` (smallest size).
- For older 32-bit devices, use `zync-<version>-android-armeabi-v7a.apk`.
- If unsure, download `zync-<version>-android-universal.apk`.

Open the APK on your phone. If prompted, allow **Install unknown apps** for your browser or file manager.

### 2. Required permissions

| Permission | Why it is needed | How to enable |
| --- | --- | --- |
| **Notifications** (`POST_NOTIFICATIONS`, Android 13+) | Displays the persistent media remote notification and keeps the background mesh node alive. | Tap **Grant notification permission** inside Zync. |
| **Camera** | Scans pairing QR codes from other devices. (Not required if pairing with a 6-digit code.) | Allow when prompted the first time you tap **Scan QR**. |
| **Notification Access** (*Zync Media Access*) | Allows paired PCs/devices to read and control media playing in other apps on the phone (Spotify, browser, etc.). | Tap **Enable access** in Zync (or **Settings > Apps > Special app access > Notification access > Zync Media Access**). |
| **Battery optimization exemption** | Prevents Android Doze from pausing background connections when the screen is locked. | Open the gear icon in Zync and tap **Battery settings**, then choose **Don't optimize** / **Unrestricted** for Zync. |

### 3. Notification options & disconnect

- Open the gear icon (**Settings & Devices**) to switch between:
  - **Variant B (default):** single `MediaStyle` notification with draggable seek bar and custom arrows when multiple devices are connected.
  - **Variant C:** one `MediaSession` notification per device (OS carousel on Android 11+, stacked cards on Android 10).
- Tap the **`X`** icon on the notification to immediately dismiss it and **revoke** paired devices.

---

## Windows 10 / 11 (x64)

### 1. Extract and run

1. Download `zync-<version>-windows-x64.zip`.
2. Right-click the ZIP and choose **Extract All...** to a permanent folder (for example `C:\Tools\Zync`).
3. Run `zync.exe`.

> **SmartScreen warning:** Because community release binaries are not EV code-signed, Windows SmartScreen may show *Windows protected your PC*. Click **More info** and then **Run anyway**.

### 2. Windows Defender Firewall

Zync communicates over **TCP port `47832`** (`wss://`) and uses **UDP port `5353`** for mDNS auto-discovery on your local network.

When Windows Firewall prompts you on first launch, check **Private networks** and click **Allow access**.

If you dismissed the prompt or devices cannot connect, add the inbound rule manually via **PowerShell (Run as Administrator)**:

```powershell
New-NetFirewallRule `
  -DisplayName "Zync Local Media (TCP 47832)" `
  -Direction Inbound `
  -Protocol TCP `
  -LocalPort 47832 `
  -Profile Private `
  -Action Allow

New-NetFirewallRule `
  -DisplayName "Zync mDNS Discovery (UDP 5353)" `
  -Direction Inbound `
  -Protocol UDP `
  -LocalPort 5353 `
  -Profile Private `
  -Action Allow
```

Make sure your Wi-Fi or Ethernet profile is set to **Private** (not *Public*) in **Windows Settings > Network & internet**.

### 3. System tray & startup

- Closing the window hides Zync to the **system tray** while keeping connections active.
- Right-click the tray icon to **Show / Hide Zync**, **Add device**, or **Quit Zync**.
- Enable **Launch at startup** inside **Settings & Devices** if you want Zync to start automatically when you sign in.

---

## Linux (x64)

### 1. Install dependencies

Zync uses GTK 3, AppIndicator for the system tray, Avahi for mDNS discovery, and D-Bus MPRIS2 for media control.

**Debian / Ubuntu / Linux Mint / Pop!_OS:**

```bash
sudo apt update
sudo apt install -y libgtk-3-0 libayatana-appindicator3-1 libavahi-client3
```

**Fedora:**

```bash
sudo dnf install -y gtk3 libayatana-appindicator-gtk3 avahi-libs
```

**Arch Linux / Manjaro:**

```bash
sudo pacman -S --needed gtk3 libayatana-appindicator avahi
```

> **AppImage note (Ubuntu 22.04+ / Debian 12+):** If running the AppImage fails with a `libfuse.so.2` error, install `libfuse2` (Ubuntu 22.04) or `libfuse2t64` (Ubuntu 24.04+), or launch it with `./Zync-<version>-x86_64.AppImage --appimage-extract-and-run`.

### 2. Install Zync

**Option A: `.deb` package (Debian/Ubuntu-based distros)**

```bash
sudo apt install ./zync_<version>_amd64.deb
```

**Option B: `.AppImage` (any x64 Linux distro)**

```bash
chmod +x ./Zync-<version>-x86_64.AppImage
./Zync-<version>-x86_64.AppImage
```

### 3. GNOME system tray extension (required on stock GNOME)

Stock GNOME disables legacy/AppIndicator system tray icons by default. Without this extension, closing Zync hides the window with no visible tray icon to bring it back.

1. Install the extension:
   - **Ubuntu/Debian:** `sudo apt install gnome-shell-extension-appindicator`
   - **Fedora:** `sudo dnf install gnome-shell-extension-appindicator`
   - **Arch:** `sudo pacman -S gnome-shell-extension-appindicator`
   - Or search for **AppIndicator and KStatusNotifierItem Support** in **Extension Manager**.
2. Log out and log back in (or restart GNOME Shell on X11).
3. Enable **AppIndicator and KStatusNotifierItem Support** in **Extensions** / **Extension Manager** (or run `gnome-extensions enable appindicatorsupport@rgcjonas.gmail.com`).

> **Wayland note:** Under Wayland, applications cannot position their own windows next to the tray icon. Zync opens as a compact `390x250` window whose placement is managed by your compositor.

### 4. Firewall configuration

Allow TCP `47832` (Zync `wss://` server) and UDP `5353` (mDNS discovery) on your local network.

**UFW (Ubuntu / Debian):**

```bash
sudo ufw allow 47832/tcp
sudo ufw allow 5353/udp
```

**firewalld (Fedora / openSUSE / RHEL):**

```bash
sudo firewall-cmd --permanent --add-port=47832/tcp
sudo firewall-cmd --permanent --add-service=mdns
sudo firewall-cmd --reload
```

### 5. MPRIS2 media players

Zync automatically detects any media player exposing `org.mpris.MediaPlayer2.*` on the session D-Bus (Firefox, Chromium, VLC, Spotify, MPV with `mpv-mpris`, etc.). Zync ignores its own sessions to avoid feedback loops.

---

## Pairing Devices

1. Make sure all devices are on the **same local Wi-Fi/LAN** (AP/client isolation disabled on the router).
2. On any device (PC or Android), tap **Add device** and open the **Show my QR / Code** tab.
3. On the second device, open **Pair with device**:
   - **Mobile to any device:** tap **Scan QR code** and scan the QR code.
   - **PC to PC (or manual fallback):** pick a discovered host via mDNS or enter the IP address, port (`47832`), and 6-digit pairing code, then probe and confirm the certificate fingerprint.
4. Once paired, devices reconnect automatically whenever they are on the same network.
5. Use **Revoke** on any device (or the **`X`** button on the Android notification) to immediately terminate access.

---

## Troubleshooting

- **Device is stuck on Connecting / Reconnecting:** verify both devices are on the same subnet, router client isolation is off, and TCP port `47832` is allowed in the firewall of *both* devices.
- **No media metadata appears from Android:** confirm **Zync Media Access** is enabled under *Notification Access* settings and a media app is actively playing or paused.
- **Android stops updating while locked:** disable battery optimization for Zync and confirm the persistent Zync notification is running.
- **No tray icon on Linux:** verify `libayatana-appindicator3` is installed and, on GNOME, that **AppIndicator and KStatusNotifierItem Support** is enabled.
- **Re-pairing after a reinstall or revoke:** remove/revoke the old entry on both devices and pair again so the new TLS certificate fingerprint is pinned.

---

## Maintainer Guide: Publishing a Release

### Triggering a GitHub Release

1. Bump `version:` in `pubspec.yaml` (for example `1.0.0+1`).
2. Commit and push to `main`:
   ```bash
   git push origin main
   ```
3. Create and push a matching `v*` tag:
   ```bash
   git tag -a v1.0.0 -m "Release v1.0.0"
   git push origin v1.0.0
   ```
4. GitHub Actions ([`release.yml`](../.github/workflows/release.yml)) automatically runs format/analyze/test, builds Android APKs, the Windows portable `.zip` (single top-level folder, no nested ZIP), Linux `.deb` and `.AppImage`, generates `SHA256SUMS.txt`, and publishes the GitHub Release directly.
5. Open the [Releases page](https://github.com/zahidzta/zync/releases) to verify all uploaded artifacts and release notes.

### Optional Android Release Signing

If these GitHub repository secrets are not configured, `release.yml` automatically falls back to debug signing so releases still build. To sign APKs with your own permanent release keystore (recommended so users can upgrade seamlessly without reinstalling), configure these repository secrets:

| Secret | Description |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | Base64-encoded `.jks` keystore (`base64 -w0 zync-release.jks`) |
| `ANDROID_KEYSTORE_PASSWORD` | Keystore password |
| `ANDROID_KEY_ALIAS` | Key alias inside the keystore |
| `ANDROID_KEY_PASSWORD` | Key password |

For local signed builds, create `android/key.properties` (already ignored by `.gitignore`) with `storeFile`, `storePassword`, `keyAlias`, and `keyPassword`.
