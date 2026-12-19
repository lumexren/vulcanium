# Vulcanium

Chromium with native Wayland Vulkan rendering, Skia Graphite, native WebGPU, and Vulkan Video decoding & encoding.

[Latest Release](https://github.com/lumexren/vulcanium/releases/latest) · [Hardware Compatibility](https://vulcanium.lumexren.workers.dev) · [Wiki](https://github.com/lumexren/vulcanium/wiki) · [Patches](patches/README.md) · [Hardware Report](https://github.com/lumexren/vulcanium/issues/new?template=hardware_report.yml) · [License (BSD-3-Clause)](LICENSE)

> [!IMPORTANT]
> I maintain this project solo and build all three browsers locally on my own machine. Because of that, major Chromium version updates follow a monthly cadence and are released as soon as the first matching Ungoogled-Chromium and Helium versions are published. Bug fixes are exempt from this schedule and will be built and released on top of the current version as soon as they are resolved.

## Features

- **Native Wayland + Vulkan:** Out-of-process GPU rendering (`GaneshVulkan` + `ANGLE_VULKAN`) with DMA-BUF support and preserved window alpha.
- **Vulkan Video Decoding & Encoding:** Hardware-accelerated H.264, HEVC/H.265, VP9, and AV1 decoding (`VulkanVideoDecoder`, zero-copy DMA-BUF → `SharedImage`) and H.264/HEVC encoding (`VulkanVideoEncodeAccelerator`) via FFmpeg Vulkan.
- **Branding & Sensible Defaults:** Vulcanium / Helcanium branding and Wayland PWA window grouping, preconfigured Wayland/Vulkan flags, and automatic neutralization of conflicting VA-API flags.

## Requirements

- Linux on Wayland with a Vulkan-capable GPU and driver supporting `VK_KHR_video_decode_queue` / `VK_KHR_video_encode_queue`.
- Tested primarily on NVIDIA proprietary drivers; AMD (`RADV`) and Intel (`ANV`) users are welcome to share results via the [Hardware Compatibility report](https://github.com/lumexren/vulcanium/issues/new?template=hardware_report.yml).
- Custom user flags can be added to `~/.config/vulcanium-flags.conf` (or `~/.config/helcanium-flags.conf` for Helcanium); conflicting VA-API flags are stripped automatically by the launcher.

## Documentation

Full guides and reference pages are available on the [GitHub Wiki](https://github.com/lumexren/vulcanium/wiki):

- [`chrome://gpu` Guide](https://github.com/lumexren/vulcanium/wiki/Chrome-GPU-Guide) — Explanation of every Vulkan Video codec badge, queue, and zero-copy status row.
- [Configuration & Flags](https://github.com/lumexren/vulcanium/wiki/Configuration-and-Flags) — Default flags, user overrides, `SkiaGraphite`, Wayland explicit sync, and environment variables.
- [Architecture & Patches](https://github.com/lumexren/vulcanium/wiki/Architecture-and-Patches) — Overview of the decode, encode, and Wayland DMA-BUF pipelines.
- [Troubleshooting & Hardware](https://github.com/lumexren/vulcanium/wiki/Troubleshooting-and-Hardware) — Verifying `VulkanVideoDecoder`, vendor notes (NVIDIA, RADV, ANV), and common issues.
- [Building from Source](https://github.com/lumexren/vulcanium/wiki/Building-from-Source) — Arch `makepkg`, portable builds, and standalone `gn` + `ninja`.

## Install (Arch Linux / AUR)

Prebuilt portable `x86_64` binaries (`-bin`) and source packages are available on the AUR:

| Variant | Base | AUR Packages |
| :--- | :--- | :--- |
| **Vulcanium** | Chromium | [vulcanium](https://aur.archlinux.org/packages/vulcanium), [vulcanium-bin](https://aur.archlinux.org/packages/vulcanium-bin) |
| **Ungoogled Vulcanium** | ungoogled-chromium | [ungoogled-vulcanium](https://aur.archlinux.org/packages/ungoogled-vulcanium), [ungoogled-vulcanium-bin](https://aur.archlinux.org/packages/ungoogled-vulcanium-bin) |
| **Helcanium** | Helium | [helcanium](https://aur.archlinux.org/packages/helcanium), [helcanium-bin](https://aur.archlinux.org/packages/helcanium-bin) |

```bash
paru -S vulcanium-bin   # or ungoogled-vulcanium-bin / helcanium-bin
```

- `vulcanium` and `ungoogled-vulcanium` share `~/.config/chromium` and `~/.config/vulcanium-flags.conf`, and conflict with `chromium`, `ungoogled-chromium`, and each other.
- `helcanium` uses `~/.config/net.imput.helium` and `~/.config/helcanium-flags.conf`, conflicts with `helium-browser` (`helium-browser-bin`, `helium-browser-beta-bin`), and can be installed alongside `vulcanium` or `ungoogled-vulcanium`.

## Telemetry

Vulcanium sends a small hardware report once per browser or driver update (GPU vendor/device, driver version, Vulkan/codec capabilities, distro, and Wayland compositor) to help track Linux compatibility. A random local install ID (`~/.config/vulcanium/telemetry_id`, resettable by deleting the file) is used only to avoid duplicate rows; no IP addresses, user accounts, URLs, hardware serials, or cookies are collected or stored.

You can inspect the exact JSON payload at `chrome://gpu`, or disable it anytime via `chrome://flags/#vulcanium-telemetry` or `--disable-features=VulcaniumTelemetry`. Aggregated results are available on the [Hardware Compatibility](https://vulcanium.lumexren.workers.dev) dashboard, and the receiver source is in [vulcanium-telemetry](https://github.com/lumexren/vulcanium-telemetry).

## Build

See [Building from Source](https://github.com/lumexren/vulcanium/wiki/Building-from-Source) on the Wiki and [patches/README.md](patches/README.md) for the patch architecture and target files.

### Arch Linux (`makepkg`)

```bash
cd arch
makepkg -si
```

For portable `x86_64` binaries (strips `-march=native` to `-march=x86-64 -mtune=generic`):

```bash
VULCANIUM_PORTABLE=1 makepkg -si
```

### Standalone (`gn` + `ninja`)

```bash
./scripts/fetch-source.sh
./scripts/apply-patches.sh
./scripts/build.sh
```

## Screenshots

### Graphics Feature Status (`chrome://gpu`)

See the [`chrome://gpu` Guide](https://github.com/lumexren/vulcanium/wiki/Chrome-GPU-Guide) for a breakdown of each Vulkan Video codec, queue, and zero-copy status entry.

![Graphics Feature Status](docs/screenshots/chrome-gpu.png)

### Driver Information (`GaneshVulkan` + `ANGLE_VULKAN`)
![Driver Information](docs/screenshots/driver-info.png)

### Video Acceleration Information (Decode & Encode)
![Video Acceleration Information](docs/screenshots/video-acceleration.png)
