#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PKG_FILE=""
OUT_DIR=""
BUILD_APPIMAGE=0

usage() {
  cat <<'EOF'
Usage: scripts/package-portable.sh <pkg.tar.zst> [--out-dir DIR] [--appimage]

Extracts a Vulcanium Arch package (.pkg.tar.zst) and repackages it as a
distro-agnostic portable tarball (<variant>-<version>-linux-x86_64-portable.tar.zst)
with a self-contained run.sh launcher.

Options:
  --out-dir DIR   Output directory (defaults to the directory containing pkg.tar.zst)
  --appimage      Also build an .AppImage (requires appimagetool on PATH)
  -h, --help      Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --out-dir)
      if [[ $# -lt 2 ]]; then
        echo "Error: --out-dir requires a directory argument" >&2
        exit 1
      fi
      OUT_DIR="$2"
      shift 2
      ;;
    --appimage)
      BUILD_APPIMAGE=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    -*)
      echo "Error: unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
    *)
      if [[ -n "${PKG_FILE}" ]]; then
        echo "Error: unexpected extra argument: $1" >&2
        usage >&2
        exit 1
      fi
      PKG_FILE="$1"
      shift
      ;;
  esac
done

if [[ -z "${PKG_FILE}" ]]; then
  usage >&2
  exit 1
fi

if [[ ! -f "${PKG_FILE}" ]]; then
  echo "Error: package file not found: ${PKG_FILE}" >&2
  exit 1
fi

PKG_FILE="$(realpath "${PKG_FILE}")"
if [[ -z "${OUT_DIR}" ]]; then
  OUT_DIR="$(dirname "${PKG_FILE}")"
fi
mkdir -p "${OUT_DIR}"
OUT_DIR="$(realpath "${OUT_DIR}")"

if [[ ${BUILD_APPIMAGE} -eq 1 ]] && ! command -v appimagetool >/dev/null 2>&1; then
  echo "Error: appimagetool not found on PATH." >&2
  echo "Install appimagetool (https://github.com/AppImage/appimagetool) or run without --appimage." >&2
  exit 1
fi

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/vulcanium-portable.XXXXXX")"
trap 'rm -rf "${TMP_DIR}"' EXIT

EXTRACT_DIR="${TMP_DIR}/extract"
mkdir -p "${EXTRACT_DIR}"

echo "==> Extracting $(basename "${PKG_FILE}")..."
bsdtar -xf "${PKG_FILE}" -C "${EXTRACT_DIR}"

# Auto-detect variant and binary from extracted /usr/lib/<dir> or filename.
PKG_BASE="$(basename "${PKG_FILE}")"
VARIANT=""
VERSION=""
if [[ "${PKG_BASE}" =~ ^(ungoogled-vulcanium|vulcanium|helcanium)-([0-9][^-]*-[0-9]+) ]]; then
  VARIANT="${BASH_REMATCH[1]}"
  VERSION="${BASH_REMATCH[2]}"
fi

APP_SRC=""
BINARY_NAME=""
FLAGS_CONF_NAME="vulcanium-flags.conf"
if [[ -d "${EXTRACT_DIR}/usr/lib/helcanium" ]]; then
  APP_SRC="${EXTRACT_DIR}/usr/lib/helcanium"
  BINARY_NAME="helcanium"
  VARIANT="${VARIANT:-helcanium}"
  FLAGS_CONF_NAME="helcanium-flags.conf"
elif [[ -d "${EXTRACT_DIR}/usr/lib/vulcanium" ]]; then
  APP_SRC="${EXTRACT_DIR}/usr/lib/vulcanium"
  BINARY_NAME="vulcanium"
  VARIANT="${VARIANT:-vulcanium}"
elif [[ -d "${EXTRACT_DIR}/usr/lib/ungoogled-vulcanium" ]]; then
  APP_SRC="${EXTRACT_DIR}/usr/lib/ungoogled-vulcanium"
  BINARY_NAME="ungoogled-vulcanium"
  VARIANT="${VARIANT:-ungoogled-vulcanium}"
elif [[ -d "${EXTRACT_DIR}/usr/lib/chromium" ]]; then
  APP_SRC="${EXTRACT_DIR}/usr/lib/chromium"
  BINARY_NAME="chrome"
  if [[ -z "${VARIANT}" ]]; then
    if [[ "${PKG_BASE}" == ungoogled-* ]]; then
      VARIANT="ungoogled-vulcanium"
    else
      VARIANT="vulcanium"
    fi
  fi
else
  echo "Error: could not locate browser directory under /usr/lib/ inside package." >&2
  exit 1
fi

if [[ ! -x "${APP_SRC}/${BINARY_NAME}" && -x "${APP_SRC}/chrome" ]]; then
  BINARY_NAME="chrome"
fi

if [[ -z "${VERSION}" && -f "${EXTRACT_DIR}/.PKGINFO" ]]; then
  VERSION="$(sed -n 's/^pkgver = //p' "${EXTRACT_DIR}/.PKGINFO" | head -n1)"
fi
VERSION="${VERSION:-unknown}"

if [[ ! -x "${APP_SRC}/${BINARY_NAME}" ]]; then
  echo "Error: expected executable not found: ${APP_SRC#"${EXTRACT_DIR}"}/${BINARY_NAME}" >&2
  exit 1
fi

BUNDLE_NAME="${VARIANT}-${VERSION}-linux-x86_64-portable"
BUNDLE_DIR="${TMP_DIR}/${BUNDLE_NAME}"
mkdir -p "${BUNDLE_DIR}/share"

echo "==> Assembling ${BUNDLE_NAME} (binary: ${BINARY_NAME})..."
cp -a "${APP_SRC}/." "${BUNDLE_DIR}/"

if [[ -f "${ROOT_DIR}/config/vulcanium-flags.conf" ]]; then
  cp "${ROOT_DIR}/config/vulcanium-flags.conf" "${BUNDLE_DIR}/vulcanium-flags.conf"
fi

# Copy desktop file and icons if present.
if [[ -d "${EXTRACT_DIR}/usr/share/applications" ]]; then
  cp -a "${EXTRACT_DIR}/usr/share/applications/." "${BUNDLE_DIR}/share/"
fi
if [[ -d "${EXTRACT_DIR}/usr/share/icons" ]]; then
  mkdir -p "${BUNDLE_DIR}/share/icons"
  cp -a "${EXTRACT_DIR}/usr/share/icons/." "${BUNDLE_DIR}/share/icons/"
fi

# Write self-contained launcher.
cat > "${BUNDLE_DIR}/run.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail

HERE="\$(cd "\$(dirname "\${BASH_SOURCE[0]}")" && pwd)"
BINARY="\${HERE}/${BINARY_NAME}"
DEFAULT_CONF="\${HERE}/vulcanium-flags.conf"
XDG_CONF="\${XDG_CONFIG_HOME:-\${HOME}/.config}"
USER_CONF="\${XDG_CONF}/${FLAGS_CONF_NAME}"

read_flags() {
  local file="\$1"
  [[ -f "\${file}" ]] || return 0
  local line
  while IFS= read -r line || [[ -n "\${line}" ]]; do
    # Trim leading/trailing whitespace and skip comments/empty lines.
    line="\${line#"\${line%%[![:space:]]*}"}"
    line="\${line%"\${line##*[![:space:]]}"}"
    [[ -z "\${line}" || "\${line}" == \#* ]] && continue
    printf '%s\n' "\${line}"
  done < "\${file}"
}

FILTERED_FLAGS=()
add_flag() {
  local flag="\$1"
  case "\${flag}" in
    --enable-features=*)
      local vals="\${flag#--enable-features=}"
      local cleaned=""
      local item
      IFS=',' read -ra items <<< "\${vals}"
      for item in "\${items[@]}"; do
        case "\${item}" in
          *Vaapi*|*VAAPI*|*vaapi*) continue ;;
          "") continue ;;
        esac
        cleaned="\${cleaned:+\${cleaned},}\${item}"
      done
      [[ -n "\${cleaned}" ]] && FILTERED_FLAGS+=("--enable-features=\${cleaned}")
      ;;
    --use-gl=vaapi|--enable-vaapi*)
      return 0
      ;;
    *)
      FILTERED_FLAGS+=("\${flag}")
      ;;
  esac
}

while IFS= read -r f; do
  add_flag "\${f}"
done < <(read_flags "\${DEFAULT_CONF}")

while IFS= read -r f; do
  add_flag "\${f}"
done < <(read_flags "\${USER_CONF}")

exec "\${BINARY}" "\${FILTERED_FLAGS[@]}" "\$@"
EOF
chmod +x "${BUNDLE_DIR}/run.sh"

OUT_TAR="${OUT_DIR}/${BUNDLE_NAME}.tar.zst"
echo "==> Creating portable archive: ${OUT_TAR}"
if tar --help 2>&1 | grep -q -- '--zstd'; then
  tar --zstd -cf "${OUT_TAR}" -C "${TMP_DIR}" "${BUNDLE_NAME}"
else
  bsdtar --zstd -cf "${OUT_TAR}" -C "${TMP_DIR}" "${BUNDLE_NAME}"
fi
echo "==> Created: ${OUT_TAR} ($(du -h "${OUT_TAR}" | cut -f1))"

if [[ ${BUILD_APPIMAGE} -eq 1 ]]; then
  APPDIR="${TMP_DIR}/${VARIANT}.AppDir"
  mkdir -p "${APPDIR}/usr/bin"
  cp -a "${BUNDLE_DIR}/." "${APPDIR}/usr/bin/"

  ln -s "usr/bin/run.sh" "${APPDIR}/AppRun"

  DESKTOP_SRC="$(find "${BUNDLE_DIR}/share" -maxdepth 2 -name '*.desktop' | head -n1 || true)"
  if [[ -n "${DESKTOP_SRC}" ]]; then
    sed -E "s|^Exec=.*|Exec=run.sh %U|g" "${DESKTOP_SRC}" > "${APPDIR}/${VARIANT}.desktop"
  else
    cat > "${APPDIR}/${VARIANT}.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=${VARIANT}
Exec=run.sh %U
Icon=${VARIANT}
Categories=Network;WebBrowser;
EOF
  fi

  ICON_SRC="$(find "${BUNDLE_DIR}/share/icons" -type f -name '*.png' | sort | tail -n1 || true)"
  if [[ -n "${ICON_SRC}" ]]; then
    ICON_NAME="$(sed -n 's/^Icon=//p' "${APPDIR}/${VARIANT}.desktop" | head -n1)"
    ICON_NAME="${ICON_NAME:-${VARIANT}}"
    cp "${ICON_SRC}" "${APPDIR}/${ICON_NAME}.png"
  fi

  OUT_APPIMAGE="${OUT_DIR}/${VARIANT}-${VERSION}-x86_64.AppImage"
  echo "==> Building AppImage: ${OUT_APPIMAGE}"
  ARCH=x86_64 appimagetool "${APPDIR}" "${OUT_APPIMAGE}"
  echo "==> Created: ${OUT_APPIMAGE} ($(du -h "${OUT_APPIMAGE}" | cut -f1))"
fi
