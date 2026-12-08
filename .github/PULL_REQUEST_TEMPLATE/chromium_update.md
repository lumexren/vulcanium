This PR updates Vulcanium to Chromium `<new_version>` (expected stable: `<date>`).

### Patch & Upstream Notes
<!-- List patches updated, dropped, or rebased for this Chromium version with upstream CL links -->
-

### Build & Packaging Notes
<!-- Toolchain, GN, Rust, system Clang (`use_alloc_token`), or unbundle changes -->
-

### Vulcanium Changes
<!-- Categorize new features or fixes introduced in this cycle -->
#### Vulkan, Skia Graphite & WebGPU
-
#### Vulkan Video Decode
-
#### Vulkan Video Encode
-
#### Wayland / Ozone
-
#### Tooling
-

### Pre-release Builds
<!-- Links to pre-release GitHub tags -->
-

### Upstream Changelog
- [Chromium `<old_version>..<new_version>`](https://chromium.googlesource.com/chromium/src/+log/<old_version>..<new_version>?pretty=fuller&n=10000)

### Merge & Release Checklist
- [ ] Rebase/update `pkgver` to Chromium `<new_version>` Stable and reset `pkgrel=1`
- [ ] Verify full release build & runtime smoke tests (`./scripts/smoke-test.sh`, Vulkan, Graphite, WebGPU, Vulkan Video Decode/Encode)
- [ ] Publish stable GitHub release and sync AUR packages
