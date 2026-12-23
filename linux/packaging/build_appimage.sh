#!/usr/bin/env bash
set -euo pipefail

# Universal AppImage builder for Tamalock (Linux x86_64 & aarch64).
# Usage:
#   ./linux/packaging/build_appimage.sh [--skip-build] [--version <ver>]

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"

SKIP_BUILD=0
VERSION=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --skip-build)
      SKIP_BUILD=1
      shift
      ;;
    --version)
      VERSION="${2:?Missing version value}"
      shift 2
      ;;
    -h|--help)
      echo "Usage: $0 [--skip-build] [--version <version>]"
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 1
      ;;
  esac
done

if [[ -z "${VERSION}" ]]; then
  VERSION="$(grep -E '^version:' "${REPO_ROOT}/pubspec.yaml" | head -n1 | awk '{print $2}' | cut -d'+' -f1)"
  VERSION="${VERSION:-1.0.0}"
fi

HOST_ARCH="$(uname -m)"
case "${HOST_ARCH}" in
  x86_64|amd64)
    FLUTTER_ARCH="x64"
    APPIMAGE_ARCH="x86_64"
    LDCONFIG_ARCH_REGEX="x86-64"
    ;;
  aarch64|arm64)
    FLUTTER_ARCH="arm64"
    APPIMAGE_ARCH="aarch64"
    LDCONFIG_ARCH_REGEX="AArch64"
    ;;
  *)
    echo "Unsupported Linux architecture: ${HOST_ARCH}" >&2
    exit 1
    ;;
esac

if [[ "${SKIP_BUILD}" -eq 0 ]]; then
  echo "==> Building Flutter Linux release bundle (${FLUTTER_ARCH})..."
  (cd "${REPO_ROOT}" && flutter build linux --release)
fi

BUNDLE_DIR="${REPO_ROOT}/build/linux/${FLUTTER_ARCH}/release/bundle"
if [[ ! -x "${BUNDLE_DIR}/tamalock" ]]; then
  echo "Error: Flutter release bundle not found at ${BUNDLE_DIR}" >&2
  exit 1
fi

BUILD_ROOT="${REPO_ROOT}/build/linux/appimage"
APPDIR="${BUILD_ROOT}/Tamalock.AppDir"
rm -rf "${APPDIR}"
mkdir -p \
  "${APPDIR}/usr/bin" \
  "${APPDIR}/usr/lib" \
  "${APPDIR}/usr/share/applications" \
  "${APPDIR}/usr/share/metainfo" \
  "${APPDIR}/usr/share/icons/hicolor/512x512/apps"

echo "==> Staging Flutter bundle into ${APPDIR}..."
cp -a "${BUNDLE_DIR}/tamalock" "${APPDIR}/usr/bin/"
cp -a "${BUNDLE_DIR}/data" "${APPDIR}/usr/bin/"
if [[ -d "${BUNDLE_DIR}/lib" ]]; then
  cp -a "${BUNDLE_DIR}/lib/." "${APPDIR}/usr/lib/"
fi
# Flutter Linux's engine resolves `<exe_dir>/lib/libapp.so` via dlopen;
# symlink usr/bin/lib -> ../lib so both $ORIGIN/lib and usr/lib resolve cleanly.
ln -sfn "../lib" "${APPDIR}/usr/bin/lib"

# Bundle runtime media/archive/crypto/secret libraries matching target arch.
bundle_lib() {
  local pattern="$1"
  local found
  found="$(ldconfig -p 2>/dev/null | awk -v pat="${pattern}" -v arch="${LDCONFIG_ARCH_REGEX}" \
    '$1 ~ pat && $0 ~ arch {print $NF; exit}' || true)"
  if [[ -n "${found}" && -f "${found}" ]]; then
    local real_lib
    real_lib="$(readlink -f "${found}")"
    local soname
    soname="$(basename "${found}")"
    cp -fL "${real_lib}" "${APPDIR}/usr/lib/${soname}"
  fi
}

bundle_lib '^libmpv\.so\.2$'
bundle_lib '^libarchive\.so\.13$'
bundle_lib '^libheif\.so\.1$'
bundle_lib '^libde265\.so\.0$'
bundle_lib '^libsecret-1\.so\.0$'

resize_icon_512() {
  local src="$1"
  local dst="$2"
  if command -v magick >/dev/null 2>&1; then
    magick "${src}" -resize 512x512 "${dst}"
  elif command -v convert >/dev/null 2>&1; then
    convert "${src}" -resize 512x512 "${dst}"
  elif python3 -c "import gi; gi.require_version('GdkPixbuf', '2.0'); from gi.repository import GdkPixbuf; import sys; pb = GdkPixbuf.Pixbuf.new_from_file_at_scale(sys.argv[1], 512, 512, True); pb.savev(sys.argv[2], 'png', [], [])" "${src}" "${dst}" 2>/dev/null; then
    true
  elif python3 -c "from PIL import Image; import sys; Image.open(sys.argv[1]).resize((512, 512)).save(sys.argv[2])" "${src}" "${dst}" 2>/dev/null; then
    true
  elif command -v ffmpeg >/dev/null 2>&1; then
    ffmpeg -y -loglevel error -i "${src}" -vf scale=512:512 "${dst}"
  else
    echo "Error: cannot resize icon to 512x512 (install ImageMagick, python3-gi/Pillow, or ffmpeg)." >&2
    exit 1
  fi
}

# Install desktop entry, AppStream metadata, and resized 512x512 icon.
cp "${SCRIPT_DIR}/com.aokazenozomi.tamalock.desktop" \
  "${APPDIR}/usr/share/applications/com.aokazenozomi.tamalock.desktop"
cp "${SCRIPT_DIR}/com.aokazenozomi.tamalock.desktop" \
  "${APPDIR}/com.aokazenozomi.tamalock.desktop"

cp "${SCRIPT_DIR}/com.aokazenozomi.tamalock.metainfo.xml" \
  "${APPDIR}/usr/share/metainfo/com.aokazenozomi.tamalock.metainfo.xml"

ICON_SRC="${REPO_ROOT}/assets/icon/app_icon_1024.png"
if [[ -f "${ICON_SRC}" ]]; then
  ICON_512="${APPDIR}/usr/share/icons/hicolor/512x512/apps/com.aokazenozomi.tamalock.png"
  resize_icon_512 "${ICON_SRC}" "${ICON_512}"
  cp "${ICON_512}" "${APPDIR}/com.aokazenozomi.tamalock.png"
  ln -sf "com.aokazenozomi.tamalock.png" "${APPDIR}/.DirIcon"
fi

# Create AppRun entrypoint preserving $ORIGIN/lib and bundled libs.
cat <<'EOF' > "${APPDIR}/AppRun"
#!/usr/bin/env bash
set -euo pipefail
HERE="$(dirname "$(readlink -f "${0}")")"
export LD_LIBRARY_PATH="${HERE}/usr/lib:${HERE}/usr/bin/lib${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"
export XDG_DATA_DIRS="${HERE}/usr/share${XDG_DATA_DIRS:+:${XDG_DATA_DIRS}}"
exec "${HERE}/usr/bin/tamalock" "$@"
EOF
chmod +x "${APPDIR}/AppRun"

OUT_IMAGE="${BUILD_ROOT}/Tamalock-${VERSION}-${APPIMAGE_ARCH}.AppImage"

if ! command -v appimagetool >/dev/null 2>&1; then
  echo "Warning: 'appimagetool' not found in PATH." >&2
  echo "AppDir staged at: ${APPDIR}" >&2
  echo "Install appimagetool and run:" >&2
  echo "  ARCH=${APPIMAGE_ARCH} appimagetool \"${APPDIR}\" \"${OUT_IMAGE}\"" >&2
  exit 1
fi

echo "==> Packaging ${OUT_IMAGE}..."
ARCH="${APPIMAGE_ARCH}" appimagetool "${APPDIR}" "${OUT_IMAGE}"
chmod +x "${OUT_IMAGE}"
echo "==> Built AppImage: ${OUT_IMAGE}"
