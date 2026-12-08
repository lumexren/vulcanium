---
name: vulkan-video-test
description: >-
  Run automated runtime verification for Vulcanium's Vulkan rendering, Skia
  Graphite, WebGPU, and Vulkan Video H.264/HEVC/AV1 hardware decode and encode
  pipelines on Wayland.
---

# Vulkan Video & Renderer Verification Runbook

## 1. Repo & Host Capability Check

Run the built-in smoke script to verify `patches/series` integrity and host `vulkaninfo` extensions (`VK_KHR_video_decode_*`, `VK_KHR_video_encode_*`, `VK_EXT_image_drm_format_modifier`, `VK_KHR_external_fence_fd`):

```bash
./scripts/smoke-test.sh
```

## 2. Automated 30-Frame WebGPU + WebCodecs Timing Test

Run both **GaneshVulkan** and **SkiaGraphite** (`--enable-features=...,SkiaGraphite`) with one command (defaults to `build/vulcanium/src/chromium-<VER>/out/Release/chrome`, or pass a custom binary path):

```bash
./scripts/vulcanium-ctl.sh test --both
# or single mode / custom binary:
./scripts/vulcanium-ctl.sh test --ganesh /path/to/chrome
```

## 3. Pass Criteria

- `VTEST_RESULT: PASS` appears in both GaneshVulkan and SkiaGraphite logs.
- `VulkanVideoEncodeAccelerator: async zero-copy DMA-BUF GPU copy active (ring=4)` and `VulkanVideoDecoder: async pipelined GPU copy active (ring=6, sync_fd=1)` appear.
- 30-frame encode and decode each complete well under `1000ms` (expect ~30–150ms), and `VulkanVideoDecoder copy stats` shows `zero_wait >> waited` (no 5:1 `ring=6` 1-second `vkWaitForFences` stalls).
- Zero `GPU process exited unexpectedly` errors.
- Clean up `/tmp/vtest-*` after testing.
