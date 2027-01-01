#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="${CHROMIUM_VERSION:-160.0.8195.44}"
SERIES_FILE="${ROOT_DIR}/patches/series"
STATIC_ONLY=0
STRICT=0
TARGET_DIR=""

usage() {
  cat <<'EOF'
Usage: scripts/verify-patches.sh [--static-only] [--strict] [chromium-source-dir]

Verifies patches/series consistency, checks for orphan *.patch files,
applies every patch cumulatively against a temporary copy of touched files,
and asserts critical Vulcanium wiring invariants.

Options:
  --static-only   Only check patch metadata/symbols (do not apply to source)
  --strict        Apply patches with --fuzz=0 (default matches apply-patches.sh)
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --static-only)
      STATIC_ONLY=1
      shift
      ;;
    --strict)
      STRICT=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      TARGET_DIR="$1"
      shift
      ;;
  esac
done

if [[ ! -f "${SERIES_FILE}" ]]; then
  echo "Error: patches/series not found: ${SERIES_FILE}" >&2
  exit 1
fi

# Parse patches/series in order.
PATCHES=()
while IFS= read -r line || [[ -n "${line}" ]]; do
  patch_rel="${line%%#*}"
  patch_rel="${patch_rel//[[:space:]]/}"
  [[ -z "${patch_rel}" ]] && continue
  PATCHES+=("${patch_rel}")
done < "${SERIES_FILE}"

if [[ ${#PATCHES[@]} -eq 0 ]]; then
  echo "Error: no patches listed in ${SERIES_FILE}" >&2
  exit 1
fi

# Check every listed patch exists and collect set for orphan check.
declare -A LISTED=()
MISSING=0
for patch_rel in "${PATCHES[@]}"; do
  patch_file="${ROOT_DIR}/patches/${patch_rel}"
  if [[ ! -f "${patch_file}" ]]; then
    echo "Error: listed patch not found: ${patch_rel}" >&2
    MISSING=1
  fi
  LISTED["${patch_rel}"]=1
done

ORPHANS=0
while IFS= read -r found; do
  rel="${found#"${ROOT_DIR}/patches/"}"
  if [[ -z "${LISTED["${rel}"]+x}" ]]; then
    echo "Error: orphan patch not listed in patches/series: ${rel}" >&2
    ORPHANS=1
  fi
done < <(find "${ROOT_DIR}/patches" -type f -name '*.patch' | sort)

if [[ ${MISSING} -ne 0 || ${ORPHANS} -ne 0 ]]; then
  exit 1
fi

echo "==> Series check OK: ${#PATCHES[@]} patches listed, 0 missing, 0 orphans."

# Resolve Chromium source directory if not static-only.
if [[ ${STATIC_ONLY} -eq 0 && -z "${TARGET_DIR}" ]]; then
  if [[ -d "${ROOT_DIR}/build/shared/chromium-${VERSION}" ]]; then
    TARGET_DIR="${ROOT_DIR}/build/shared/chromium-${VERSION}"
  elif [[ -d "${ROOT_DIR}/src/chromium-${VERSION}" ]]; then
    TARGET_DIR="${ROOT_DIR}/src/chromium-${VERSION}"
  fi
fi

if [[ ${STATIC_ONLY} -eq 1 || -z "${TARGET_DIR}" || ! -d "${TARGET_DIR}" ]]; then
  if [[ ${STATIC_ONLY} -eq 0 ]]; then
    echo "Warning: Chromium source tree not found for ${VERSION}; running static checks only." >&2
  fi
  FAIL=0
  for patch_rel in "${PATCHES[@]}"; do
    patch_file="${ROOT_DIR}/patches/${patch_rel}"
    if ! grep -q '^@@ ' "${patch_file}"; then
      echo "Error: patch has no unified diff hunks: ${patch_rel}" >&2
      FAIL=1
    fi
  done
  check_patch_contains() {
    local patch_rel="$1"
    local symbol="$2"
    if ! grep -qF "${symbol}" "${ROOT_DIR}/patches/${patch_rel}"; then
      echo "Error: expected symbol '${symbol}' missing in ${patch_rel}" >&2
      FAIL=1
    fi
  }
  check_patch_contains "video-decode/0004-vulkan-video-decoder.patch" "VulkanVideoDecoder"
  check_patch_contains "video-decode/0004-vulkan-video-decoder.patch" "vulkan_video_decoder.cc"
  check_patch_contains "video-encode/0003-vulkan-video-encode-accelerator.patch" "vulkan_video_encode_accelerator.cc"
  check_patch_contains "video-encode/0003-vulkan-video-encode-accelerator.patch" "VulkanVideoEncodeAccelerator"
  check_patch_contains "diagnostics/0002-vulcanium-gpu-telemetry.patch" "kVulcaniumTelemetry"
  check_patch_contains "diagnostics/0002-vulcanium-gpu-telemetry.patch" "vulcaniumTelemetry"
  check_patch_contains "webgpu/0004-linux-webgpu-video-external-texture-zerocopy.patch" "SHARED_IMAGE_USAGE_WEBGPU_READ"
  check_patch_contains "graphite/0001-viz-skia-graphite-wayland-dmabuf.patch" "SkiaOutputDeviceBufferQueue"
  if [[ ${FAIL} -ne 0 ]]; then
    exit 1
  fi
  echo "==> Static patch checks passed."
  exit 0
fi

echo "==> Using Chromium source: ${TARGET_DIR}"

# Collect all existing target paths referenced by '--- a/<path>' across patches.
declare -A TARGET_FILES=()
for patch_rel in "${PATCHES[@]}"; do
  patch_file="${ROOT_DIR}/patches/${patch_rel}"
  while IFS= read -r line; do
    path="${line#--- a/}"
    path="${path%%$'\t'*}"
    [[ "${path}" == "/dev/null" || -z "${path}" ]] && continue
    TARGET_FILES["${path}"]=1
  done < <(grep '^--- a/' "${patch_file}" || true)
done

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/vulcanium-verify-patches.XXXXXX")"
trap 'rm -rf "${TMP_DIR}"' EXIT

COPIED=0
for rel_path in "${!TARGET_FILES[@]}"; do
  src_file="${TARGET_DIR}/${rel_path}"
  if [[ -f "${src_file}" ]]; then
    dst_file="${TMP_DIR}/${rel_path}"
    mkdir -p "$(dirname "${dst_file}")"
    cp --reflink=auto "${src_file}" "${dst_file}"
    COPIED=$((COPIED + 1))
  fi
done

echo "==> Staged ${COPIED} touched files into temporary directory."

# Apply every patch cumulatively (default fuzz=2 matching apply-patches.sh, or --fuzz=0 with --strict).
PATCH_ARGS=(-d "${TMP_DIR}" -Np1 --forward --batch)
if [[ ${STRICT} -eq 1 ]]; then
  PATCH_ARGS+=(--fuzz=0)
fi

FUZZ_PATCHES=0
for patch_rel in "${PATCHES[@]}"; do
  patch_file="${ROOT_DIR}/patches/${patch_rel}"
  patch_out=""
  if ! patch_out="$(patch "${PATCH_ARGS[@]}" < "${patch_file}" 2>&1)"; then
    echo "FAIL: patch failed cleanly: ${patch_rel}" >&2
    printf '%s\n' "${patch_out}" >&2
    exit 1
  fi
  if grep -q 'with fuzz' <<< "${patch_out}"; then
    FUZZ_PATCHES=$((FUZZ_PATCHES + 1))
    echo "WARN: fuzz used in ${patch_rel}:"
    grep -E '^(patching file|Hunk #[0-9]+ succeeded.*with fuzz)' <<< "${patch_out}" | sed 's/^/  /'
  fi
done

if find "${TMP_DIR}" -name '*.rej' | grep -q .; then
  echo "FAIL: reject files produced during patching:" >&2
  find "${TMP_DIR}" -name '*.rej' >&2
  exit 1
fi

if [[ ${STRICT} -eq 1 ]]; then
  echo "==> All ${#PATCHES[@]} patches applied cleanly with --fuzz=0."
elif [[ ${FUZZ_PATCHES} -gt 0 ]]; then
  echo "==> All ${#PATCHES[@]} patches applied cleanly (${FUZZ_PATCHES} used fuzz; run with --strict to require --fuzz=0)."
else
  echo "==> All ${#PATCHES[@]} patches applied cleanly with zero fuzz."
fi

# Verify critical Vulcanium wiring invariants on the patched tree.
check_invariant() {
  local rel_path="$1"
  local pattern="$2"
  local full_path="${TMP_DIR}/${rel_path}"
  if [[ ! -f "${full_path}" ]]; then
    echo "FAIL: invariant target file missing after patching: ${rel_path}" >&2
    exit 1
  fi
  if ! grep -qF "${pattern}" "${full_path}"; then
    echo "FAIL: missing '${pattern}' in ${rel_path}" >&2
    exit 1
  fi
}

check_invariant "media/mojo/services/gpu_mojo_media_client_linux.cc" "VulkanVideoDecoder"
check_invariant "media/gpu/BUILD.gn" "vulkan_video_decoder.cc"
check_invariant "media/gpu/BUILD.gn" "vulkan_video_encode_accelerator.cc"
check_invariant "media/gpu/gpu_video_encode_accelerator_factory.cc" "VulkanVideoEncodeAccelerator"
check_invariant "chrome/browser/about_flags.cc" "kVulcaniumTelemetry"
check_invariant "chrome/browser/resources/settings/about_page/about_page_action_rows.html.ts" "vulcaniumTelemetry"
check_invariant "media/gpu/chromeos/mailbox_video_frame_converter.cc" "SHARED_IMAGE_USAGE_WEBGPU_READ"
check_invariant "components/viz/service/display_embedder/skia_output_surface_impl_on_gpu.cc" "SkiaOutputDeviceBufferQueue"

echo "==> All critical wiring invariants verified."
