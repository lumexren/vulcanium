---
name: release-and-aur
description: >-
  Publish a Vulcanium release: update all 6 AUR PKGBUILDs and .SRCINFO files,
  merge next into master, create a GitHub release with .pkg.tar.zst assets and
  categorized changelog, and push all 6 AUR repositories.
---

# GitHub Release & AUR Publish Runbook

## 1. Compute Package Checksums

Compute `sha256sum` for all three built packages:
- `vulcanium-<VER>-<REL>-x86_64.pkg.tar.zst`
- `ungoogled-vulcanium-<VER>-<REL>-x86_64.pkg.tar.zst`
- `helcanium-<VER>-<REL>-x86_64.pkg.tar.zst`

## 2. Update All 6 `aur/` Packages & `.SRCINFO`

1. Update `aur/vulcanium/PKGBUILD`, `aur/ungoogled-vulcanium/PKGBUILD`, and `aur/helcanium/PKGBUILD` to the target `pkgver` / `pkgrel`.
2. **Important**: Ensure `aur/ungoogled-vulcanium/PKGBUILD` and `aur/helcanium/PKGBUILD` point to `"git+https://github.com/lumexren/vulcanium.git"` (default `master`, not `#branch=next`) before merging.
3. Update `aur/{vulcanium,ungoogled-vulcanium,helcanium}-bin/PKGBUILD` with `pkgver`, `pkgrel`, and the newly computed `sha256sums`.
4. Regenerate `.SRCINFO` in all 6 directories:
   ```bash
   for d in vulcanium vulcanium-bin ungoogled-vulcanium ungoogled-vulcanium-bin helcanium helcanium-bin; do
     (cd "aur/$d" && makepkg --printsrcinfo > .SRCINFO)
   done
   ```
5. Stage only `aur/*/PKGBUILD` and `aur/*/.SRCINFO` on `next`, commit, and push `origin next`.

## 3. Merge PR into `master`

```bash
gh pr ready <PR_NUM>
gh pr merge <PR_NUM> --merge
git fetch origin && git checkout master && git pull origin master
```

## 4. Create Categorized GitHub Release

Create the release on `master` with all three `.pkg.tar.zst` assets and concise categorized notes (`Base & Packaging`, `chrome://gpu Dashboard`, `Skia Graphite & WebGPU`, `Vulkan Video Decode`, `Vulkan Video Encode`, `Wayland & Vulkan Core`, `Documentation & Tooling` — omit SHA256 sections unless requested):

```bash
gh release create "v<VER>-<REL>" --target master --title "<VER>-<REL>" --notes-file - \
  <path/to/vulcanium.pkg.tar.zst> \
  <path/to/ungoogled-vulcanium.pkg.tar.zst> \
  <path/to/helcanium.pkg.tar.zst>
```

## 5. Push All 6 AUR Repositories & Verify

```bash
rm -rf /tmp/aur-push && mkdir -p /tmp/aur-push
for pkg in vulcanium vulcanium-bin ungoogled-vulcanium ungoogled-vulcanium-bin helcanium helcanium-bin; do
  git clone "ssh://aur@aur.archlinux.org/${pkg}.git" "/tmp/aur-push/${pkg}"
  cp "aur/${pkg}/PKGBUILD" "aur/${pkg}/.SRCINFO" "/tmp/aur-push/${pkg}/"
  (cd "/tmp/aur-push/${pkg}" && git add PKGBUILD .SRCINFO && git commit -m "Update to <VER>-<REL>" && git push)
done
rm -rf /tmp/aur-push
```

Verify final state:
- `gh release view "v<VER>-<REL>" --json tagName,isPrerelease,assets`
- `curl -s "https://aur.archlinux.org/rpc/v5/info?arg[]=vulcanium&arg[]=vulcanium-bin&arg[]=ungoogled-vulcanium&arg[]=ungoogled-vulcanium-bin&arg[]=helcanium&arg[]=helcanium-bin"`
