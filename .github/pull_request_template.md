### Summary
<!-- Describe what changed and why -->

### Area
- [ ] Vulkan / ANGLE
- [ ] Skia Graphite / Dawn
- [ ] Wayland / Ozone
- [ ] Vulkan Video Decode
- [ ] Vulkan Video Encode
- [ ] Packaging / Arch PKGBUILD
- [ ] Branding / Tooling / Docs

### Hardware & Runtime Verification
- **GPU & Driver:** <!-- e.g., NVIDIA RTX 3060 (620.85.02) / AMD RX 7800 XT (Mesa 26.x) -->
- **Compositor / Session:** <!-- e.g., KDE Plasma 6 (KWin Wayland) -->
- **Smoke Test:** <!-- Result of `./scripts/smoke-test.sh` -->
- **Runtime Checks:** <!-- e.g., `chrome://gpu`, `chrome://media-internals`, WebGPU, WebCodecs -->

### Checklist
- [ ] `patches/series` updated if any patch was added, removed, or renamed
- [ ] All affected patches apply cleanly against the target Chromium tree
- [ ] No unrelated files, local build artifacts, or logs are included
