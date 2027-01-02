# Vulcanium Patch Architecture

All `.patch` files are applied in the order listed in `patches/series` against Chromium `160.0.8195.44`.

## Patch Categories

### 1. `vulkan/`
- Core ANGLE DMA-BUF fallback (`0001`), read-only-preserving `VK_IMAGE_LAYOUT_GENERAL` transitions on Ozone Vulkan SharedImages (`0002`), drop `VkExportMemoryAllocateInfo` on DMA-BUF import (`0003`), YCbCr-compatible usage + cached exportable modifier list (`0004`), and NVIDIA PCI-ID `disable_rgb_to_yuv_conversion` matching (`0005`).

### 2. `graphite/`
- Experimental Linux Wayland Skia Graphite + Dawn Vulkan support (`0001`): `SkiaOutputDeviceBufferQueue` in `InitializeForDawn`, `kSkiaGraphiteUsePersistentCache`, per-plane multi-planar sampling, `CollectVulkanInfoFromDawn`, `DrmModifiersFilterDawn`, and Dawn Vulkan `DRM_FORMAT_P010` / `DRM_FORMAT_XBGR2101010` import.

### 3. `webgpu/`
- Hides the `--enable-unsafe-webgpu` startup banner (`0001`).
- Routes Linux multi-planar DMA-BUF WebGL uploads through `CopyVideoFrameTexturesToGLTextureViaIntermediateSI` (`0002`).
- Enables native Linux WebGPU by default (`0003`).
- Enables zero-copy WebGPU `importExternalTexture(video)` for `NV12` and `P010` via `SHARED_IMAGE_USAGE_WEBGPU_READ` and `OzoneImageBackingFactory` (`0004`).

### 4. `wayland/`
- Enables Vulkan on Wayland (`0001`), tiled-first implicit GBM modifier fallback before `DRM_FORMAT_MOD_LINEAR` (`0002`), automatic `wp_linux_drm_syncobj_manager_v1` gating on NVIDIA `<570` + Vulkan and NVIDIA + SkiaGraphite (`0003`), and tiled-first Vulkan DMA-BUF pixmap fallback (`0004`).

### 5. `diagnostics/`
- `chrome://gpu` Vulkan Video status dashboard, active GPU / decode fallback reason summary, and Wayland HDR readiness logging (`0001`).
- Flag-controlled, default-ON anonymous GPU/driver/Vulkan telemetry (`kVulcaniumTelemetry`, `0002`) with UI-thread-safe `ThreadPool` I/O and cached Linux environment detection.

### 6. `video-decode/`
- `VulkanVideoDecode` feature flag and Linux client wiring (`0001`), FFmpeg Vulkan hwaccel config (`0002`).
- Shared GPU-process `VulkanVideoDevice` singleton (`0003`): capability probing, transfer queue preference, NV12/P010 modifier probing, persistent `VkPipelineCache`, VRAM budget admission, and `sync_fd` epoll watcher.
- `VulkanVideoDecoder` (`0004`): async 6-slot copy ring, event-driven `GpuSlotSync`, `OutputSlot` pooling, `WrapExternalYuvData` CPU fallback, and ABR copy-cmd preservation.

### 7. `video-encode/`
- FFmpeg Vulkan encode config with dynamic rate/framerate control (`0001`).
- Precompiled GLSL 450 SPIR-V compute shaders (`vulkan_video_encode_shaders.h`, `0002`): RGBA/RGB→NV12/P010 and YUV bilinear scaling shaders.
- `VulkanVideoEncodeAccelerator` (`0003`): async 4-slot DMA-BUF copy/compute ring (`CopyDmabufToVkFrame`, `ScaleYuvDmabufToVkFrame`, `ConvertRgbDmabufToVkFrame`), `L1T1`/`L1T2`/`L1T3` temporal SVC profile advertisement, shared `EnsureComputePipelineImpl` / `GetOrCreateDstViews` helpers, `Mailbox` + DMA-BUF inode import caching, `shm_mapping_cache_`, pipeline preservation across resizes, HDR metadata, and CPU fallback.
