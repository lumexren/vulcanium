#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SERIES_FILE="${ROOT_DIR}/patches/series"

echo "=== Vulcanium Smoke Test & Feature Check ==="
echo "Repo: ${ROOT_DIR}"
echo ""

# 1. Patch series integrity
echo "[1/4] Checking patches/series..."
missing=0
while IFS= read -r line; do
  [[ -z "${line}" || "${line}" == \#* ]] && continue
  if [[ ! -f "${ROOT_DIR}/patches/${line}" ]]; then
    echo "  MISSING: patches/${line}"
    missing=1
  fi
done < "${SERIES_FILE}"
if [[ "${missing}" -ne 0 ]]; then
  echo "  FAIL: one or more patches in patches/series are missing."
  exit 1
fi
echo "  OK: all entries in patches/series exist."
echo ""

# 2. Installed binary check
echo "[2/4] Checking installed browser binary..."
BIN=""
for candidate in vulcanium helcanium chromium; do
  if command -v "${candidate}" >/dev/null 2>&1; then
    BIN="$(command -v "${candidate}")"
    break
  fi
done
if [[ -n "${BIN}" ]]; then
  echo "  Found: ${BIN}"
  "${BIN}" --version || true
else
  echo "  Not installed in PATH (vulcanium/helcanium/chromium)."
fi
echo ""

# 3. Vulkan & Video capabilities check via vulkaninfo
echo "[3/4] Checking Vulkan ICD & Video extensions..."
if command -v vulkaninfo >/dev/null 2>&1; then
  VINFO="$(vulkaninfo --summary 2>/dev/null || true)"
  echo "${VINFO}" | grep -E "deviceName|driverName|driverInfo|apiVersion" | head -n 12 || true
  EXTS="$(vulkaninfo 2>/dev/null || true)"
  for ext in \
    VK_KHR_video_decode_queue \
    VK_KHR_video_decode_h264 \
    VK_KHR_video_decode_h265 \
    VK_KHR_video_decode_vp9 \
    VK_KHR_video_decode_av1 \
    VK_KHR_video_encode_queue \
    VK_KHR_video_encode_h264 \
    VK_KHR_video_encode_h265 \
    VK_KHR_video_encode_av1 \
    VK_EXT_image_drm_format_modifier \
    VK_KHR_external_fence_fd; do
    if grep -q -- "${ext}" <<< "${EXTS}"; then
      echo "  [OK]   ${ext}"
    else
      echo "  [MISS] ${ext}"
    fi
  done
else
  echo "  vulkaninfo not installed (install vulkan-tools to inspect extensions)."
fi
echo ""

# 4. Interactive test matrix
echo "[4/4] Manual runtime test commands:"
cat <<'EOF'
  - Default Vulkan + Native WebGPU + Video Decode/Encode:
      vulcanium --enable-logging=stderr --vmodule='vulkan_video*=1' chrome://gpu
  - Skia Graphite (Dawn Vulkan):
      vulcanium --enable-features=SkiaGraphite chrome://gpu
  - Wayland Overlay Delegation (subsurface / direct scanout):
      vulcanium --enable-features=WaylandOverlayDelegation
  - Wayland HDR (Plasma 6 / KWin / Hyprland with wp-color-management-v1):
      Verify 10-bit YouTube HDR playback in chrome://media-internals (VulkanVideoDecoder)
EOF
