#!/usr/bin/env bash
set -euo pipefail

# Packages the Flutter Linux release bundle into an x86_64 AppImage.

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

APPDIR="${STAGE_DIR}/Zync.AppDir"
mkdir -p "${APPDIR}/usr/lib/zync"
cp -a "${BUNDLE_DIR}/." "${APPDIR}/usr/lib/zync/"
chmod +x "${APPDIR}/usr/lib/zync/zync"

cat > "${APPDIR}/AppRun" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
HERE="$(dirname "$(readlink -f "$0")")"
exec "$HERE/usr/lib/zync/zync" "$@"
EOF
chmod +x "${APPDIR}/AppRun"

cp "${ROOT_DIR}/packaging/linux/dev.zync.zync.desktop" \
  "${APPDIR}/dev.zync.zync.desktop"
cp "${ROOT_DIR}/assets/tray_icon.png" "${APPDIR}/zync.png"
ln -s zync.png "${APPDIR}/.DirIcon"

APPIMAGETOOL_BIN="${APPIMAGETOOL:-}"
if [[ -z "${APPIMAGETOOL_BIN}" ]]; then
  if command -v appimagetool >/dev/null 2>&1; then
    APPIMAGETOOL_BIN="$(command -v appimagetool)"
  else
    APPIMAGETOOL_BIN="${STAGE_DIR}/appimagetool-x86_64.AppImage"
    curl -fsSL \
      "https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage" \
      -o "${APPIMAGETOOL_BIN}"
    chmod +x "${APPIMAGETOOL_BIN}"
  fi
fi

OUT_APPIMAGE="${OUT_DIR}/Zync-${VERSION}-x86_64.AppImage"
rm -f "${OUT_APPIMAGE}"
ARCH=x86_64 "${APPIMAGETOOL_BIN}" --appimage-extract-and-run "${APPDIR}" "${OUT_APPIMAGE}"
chmod +x "${OUT_APPIMAGE}"
echo "Built ${OUT_APPIMAGE}"
