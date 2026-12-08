---
name: release-and-aur
description: >-
  Publish a Vulcanium release: update all 6 AUR PKGBUILDs and .SRCINFO files,
  merge next into master, create a GitHub release with .pkg.tar.zst assets and
  categorized changelog, and push all 6 AUR repositories.
---

# GitHub Release & AUR Publish Runbook

## 1. Sync All 6 `aur/` Packages & `.SRCINFO`

1. Ensure `aur/ungoogled-vulcanium/PKGBUILD` and `aur/helcanium/PKGBUILD` point to `"git+https://github.com/lumexren/vulcanium.git"` (default `master`, not `#branch=next`) and `aur/vulcanium/PKGBUILD` matches `arch/PKGBUILD`.
2. Run `aur-sync` to compute `sha256sum`s from `build/{vulcanium,ungoogled-vulcanium,helcanium}/*-x86_64.pkg.tar.zst`, update all three `aur/*-bin/PKGBUILD` files, and regenerate `.SRCINFO` across all 6 `aur/*/` directories:
   ```bash
   ./scripts/vulcanium-ctl.sh aur-sync
   ```
3. Stage only `aur/*/PKGBUILD` and `aur/*/.SRCINFO` on `next`, commit, and push `origin next`.

## 3. Merge PR into `master`

```bash
gh pr ready <PR_NUM>
gh pr merge <PR_NUM> --merge
git fetch origin && git checkout master && git pull origin master
```

## 4. Create Categorized GitHub Release

Create the release on `master` with all three `.pkg.tar.zst` assets and categorized notes following these formatting rules:
- **Top line**: Use the plain Chromium version (`Chromium <VER> with ...`) — no `-<REL>` suffix and no `(vulcanium, ungoogled-vulcanium, and helcanium)` parenthetical.
- **Categories**: `Base & Packaging`, `chrome://gpu Dashboard`, `Skia Graphite & WebGPU`, `Vulkan Video Decode`, `Vulkan Video Encode`, `Wayland & Vulkan`, `Documentation & Tooling`.
- **Bullets**: Cover all changes with **one short, direct bullet per change** (e.g. `Updated to Chromium <VER>.`, `Dropped C++ branding patches.`) — no trailing explanatory clauses, no AUR package counts, and no SHA256 section unless explicitly requested.

```bash
gh release create "v<VER>-<REL>" --target master --title "<VER>-<REL>" --notes-file - \
  <path/to/vulcanium.pkg.tar.zst> \
  <path/to/ungoogled-vulcanium.pkg.tar.zst> \
  <path/to/helcanium.pkg.tar.zst>
```

## 5. Push All 6 AUR Repositories & Verify

```bash
./scripts/vulcanium-ctl.sh aur-push
```

Verify final GitHub release state:
- `gh release view "v<VER>-<REL>" --json tagName,isPrerelease,assets`
