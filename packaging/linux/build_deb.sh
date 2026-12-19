#!/usr/bin/env bash
set -euo pipefail

# Packages the Flutter Linux release bundle into a Debian (.deb) package.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PUBSPEC_VERSION="$(grep -m1 '^version:' "${ROOT_DIR}/pubspec.yaml" | awk '{print $2}' | cut -d'+' -f1)"
VERSION="${1:-${PUBSPEC_VERSION}}"
OUT_DIR="${2:-${ROOT_DIR}/dist}"
BUNDLE_DIR="${ROOT_DIR}/build/linux/x64/release/bundle"

if [[ ! -d "${BUNDLE_DIR}" ]]; then
  echo "Error: Linux release bundle not found at ${BUNDLE_DIR}" >&2
  echo "Run 'flutter build linux --release' first." >&2
  exit 1
fi

mkdir -p "${OUT_DIR}"

STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "${STAGE_DIR}"' EXIT

PKG_ROOT="${STAGE_DIR}/zync_${VERSION}_amd64"
mkdir -p \
  "${PKG_ROOT}/DEBIAN" \
  "${PKG_ROOT}/opt/zync" \
  "${PKG_ROOT}/usr/bin" \
  "${PKG_ROOT}/usr/share/applications" \
  "${PKG_ROOT}/usr/share/icons/hicolor/256x256/apps"

cp -a "${BUNDLE_DIR}/." "${PKG_ROOT}/opt/zync/"
chmod +x "${PKG_ROOT}/opt/zync/zync"
ln -s /opt/zync/zync "${PKG_ROOT}/usr/bin/zync"

cp "${ROOT_DIR}/packaging/linux/dev.zync.zync.desktop" \
  "${PKG_ROOT}/usr/share/applications/dev.zync.zync.desktop"
cp "${ROOT_DIR}/assets/tray_icon.png" \
  "${PKG_ROOT}/usr/share/icons/hicolor/256x256/apps/zync.png"

cat > "${PKG_ROOT}/DEBIAN/control" <<EOF
Package: zync
Version: ${VERSION}
Section: sound
Priority: optional
Architecture: amd64
Maintainer: zahidzta <https://github.com/zahidzta/zync>
Depends: libgtk-3-0, libayatana-appindicator3-1 | libappindicator3-1, libavahi-client3
Homepage: https://github.com/zahidzta/zync
Description: Local-network bidirectional media remote control
 Zync lets paired devices on the same local network observe and control media
 playback across Android, Windows, and Linux without cloud services or accounts.
EOF

OUT_DEB="${OUT_DIR}/zync_${VERSION}_amd64.deb"
rm -f "${OUT_DEB}"
dpkg-deb --build --root-owner-group "${PKG_ROOT}" "${OUT_DEB}"
echo "Built ${OUT_DEB}"
