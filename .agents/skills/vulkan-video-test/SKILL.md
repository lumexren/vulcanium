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

Test both **GaneshVulkan** (default) and **SkiaGraphite** (`--enable-features=...,SkiaGraphite`) against a freshly built binary (e.g., `out/Release/chrome` or `vulcanium`):

1. Create `/tmp/vtest-suite.html` that:
   - Calls `navigator.gpu.requestAdapter()` and records `adapter.info`.
   - Encodes 30 `640x360` frames via `VideoEncoder` (`codec: 'avc1.42001f'`, `hardwareAcceleration: 'prefer-hardware'`, `avc: { format: 'annexb' }`), measuring elapsed ms.
   - Decodes all 30 chunks via `VideoDecoder` (`hardwareAcceleration: 'prefer-hardware'`), measuring elapsed ms.
   - Logs `VTEST_RESULT: PASS [WebGPU:ok(...), Encode:ok(30chunks,<ms>ms), Decode:ok(30frames,<ms>ms)]`.
2. Launch with default flags from `config/vulcanium-flags.conf` plus:
   `--disable-features=VaapiVideoDecoder,VaapiVideoEncoder,VaapiVideoDecodeLinuxGL,VaapiOnNvidiaGPUs,AcceleratedVideoDecodeLinuxGL`
   `--user-data-dir=/tmp/vtest-ganesh --no-first-run --enable-logging=stderr --vmodule='vulkan_video*=1'`
   under `timeout 15s` in the active Wayland session (`WAYLAND_DISPLAY`, `XDG_RUNTIME_DIR`).
3. Repeat with `,SkiaGraphite` appended to `--enable-features` and `--user-data-dir=/tmp/vtest-graphite`.

## 3. Pass Criteria

- `VTEST_RESULT: PASS` appears in both GaneshVulkan and SkiaGraphite logs.
- `VulkanVideoEncodeAccelerator: async zero-copy DMA-BUF GPU copy active (ring=4)` and `VulkanVideoDecoder: async pipelined GPU copy active (ring=6, sync_fd=1)` appear.
- 30-frame encode and decode each complete well under `1000ms` (expect ~30–150ms), and `VulkanVideoDecoder copy stats` shows `zero_wait >> waited` (no 5:1 `ring=6` 1-second `vkWaitForFences` stalls).
- Zero `GPU process exited unexpectedly` errors.
- Clean up `/tmp/vtest-*` after testing.
