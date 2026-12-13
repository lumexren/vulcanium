# Vulcanium Project Guidelines

Vulcanium maintains three Arch Linux Chromium-based browser packages with native Wayland Vulkan rendering, Skia Graphite support, default Linux WebGPU, and Vulkan Video hardware decode/encode:

- `vulcanium` (stock Chromium base, PKGBUILD in `arch/PKGBUILD` and `aur/vulcanium/PKGBUILD`)
- `ungoogled-vulcanium` (ungoogled-chromium base, `aur/ungoogled-vulcanium/PKGBUILD`)
- `helcanium` (Helium Browser base, `aur/helcanium/PKGBUILD`)
- Prebuilt `-bin` counterparts in `aur/{vulcanium,ungoogled-vulcanium,helcanium}-bin/PKGBUILD`

## Repository Layout & Branching

- **`master`**: Stable release branch. AUR source PKGBUILDs pull `git+https://github.com/lumexren/vulcanium.git` (default `master`).
- **`next`**: Staging branch for new Chromium versions, patch rebases, and experimental optimizations.
- **`patches/`**: Shared patch series applied to all three variants in `patches/series` order (`vulkan/`, `wayland/`, `video-decode/`, `video-encode/`). Keep `patches/README.md` in sync when adding/removing patches.
- **`config/vulcanium-flags.conf`**: Default runtime flags installed to `/etc/{vulcanium,helcanium}/default-flags.conf`.
- **Wiki**: `git@github.com:lumexren/vulcanium.wiki.git` (keep `Chrome-GPU-Guide.md`, `Configuration-and-Flags.md`, `Architecture-and-Patches.md`, `Building-from-Source.md`, `Troubleshooting-and-Hardware.md` accurate).

## Branding & Desktop Identity Policy

- **No C++ branding patches**: Keep upstream Chromium/Helium logos, internal product names, profile directories, and PWA IDs untouched so upstream icons, PWAs, and updates work without friction.
- Package identity lives strictly in packaging: `.desktop` files, `/usr/share/icons/hicolor/*/apps/{vulcanium,helcanium}.{png,svg}`, `CHROME_DESKTOP` / `HELIUM_DESKTOP`, and `CHROME_VERSION_EXTRA`.

## Critical Technical Invariants

1. **Vulkan `SYNC_FD` Temporary Transference (`VK_EXTERNAL_FENCE_HANDLE_TYPE_SYNC_FD_BIT`):**
   - Calling `vkGetFenceFdKHR` transfers ownership and **resets the `VkFence` payload**. Never call `vkGetFenceStatus` or `vkWaitForFences` on a fence after exporting a `SYNC_FD`.
   - Always `dup()` the `base::ScopedFD` before passing ownership into `WatchSyncFdReadable` if the slot/cmd still polls or waits on `sync_fd`.
   - Treat `fd == -1` from `vkGetFenceFdKHR` as **already signaled** (do not wait/poll).
2. **DMA-BUF Modifier Validation (NVIDIA / Explicit Modifiers):**
   - Validate `IsExplicitDmabufImportCompatible` at both `coded_size` and `import_size` before allocating pooled `OutputSlot`s; probe block-linear modifiers individually and fall back to `DRM_FORMAT_MOD_LINEAR` (`0x0`) when `VkMemoryRequirements::size` is smaller than the UV plane end.
3. **Skia Graphite & ANGLE Fence Sync:**
   - Gate `SkiaGraphite` on `IsUsingVulkan()`, prioritize `DrmModifiersFilterDawn` in both `gpu_init_ozone.cc` and `gpu_init_legacy.cc`, and treat `VK_ERROR_FORMAT_NOT_SUPPORTED` as a validation error in Dawn `SharedTextureMemoryVk`.

## Build & Machine Constraints

- **Sequential builds only**: On 15 GiB RAM hosts, run **one** Chromium `ninja` build at a time (`ninja -j6` in PKGBUILDs). Never run two Chromium compiles in parallel.
- **Shared source cache**: Always pass `SRCDEST=/home/eren/Projects/vulcanium/src` to `makepkg` to avoid re-downloading multi-gigabyte tarballs. All three variants (`vulcanium`, `ungoogled-vulcanium`, `helcanium`) share the single official `chromium-<VER>-lite.tar.xz` tarball.
- **Mainline build directory & shared CoW base**: Use the single permanent `build/{shared,vulcanium,ungoogled-vulcanium,helcanium}` layout (with `build/patches` and `build/config` symlinks) instead of creating per-version `build-x` directories. `./scripts/vulcanium-ctl.sh prepare` extracts Chromium once into `build/shared/chromium-<VER>/` and clones it into each variant via `cp -a --reflink=auto` (0 extra disk bytes for unchanged files on CoW filesystems like Btrfs/XFS, graceful copy fallback on ext4), while symlinking shared `crubit`, `chromium-launcher`, `helium-dl-cache`, and the local repo (`VULCANIUM_LOCAL_REPO`).
- **Portable `.pkg.tar.zst` packages**:
  - Set `VULCANIUM_PORTABLE=1` for distributable/AUR `-bin` builds (replaces `-march=native` with `-march=x86-64 -mtune=generic`).
  - `/etc/makepkg.conf` may default to `.pkg.tar`; always pass `--config /tmp/makepkg-release.conf` with `PKGEXT='.pkg.tar.zst'` and `COMPRESSZST=(zstd -c -T0 -15 -)`.
- **Incremental `out/Release` builds**: When copying or overwriting `.cc`/`.h` files into an already-built `src/chromium-*/` tree, `touch` modified files if timestamps are older than `.o` outputs, then rebuild with `makepkg -e -f --noconfirm`.
- **Git hygiene**: Never commit `build/`, `src/`, `logs.txt`, `*.pkg.tar*`, or `.arch-chromium-upstream/`.
