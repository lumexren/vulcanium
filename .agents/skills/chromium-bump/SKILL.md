---
name: chromium-bump
description: >-
  Bump Vulcanium, ungoogled-vulcanium, and helcanium to a new Chromium version.
  Use when updating PKGBUILDs, fetching upstream Chromium/ungoogled/Helium sources,
  syncing Arch build patches, or rebasing patches/series on a new Chromium release.
---

# Chromium Version Bump Runbook

Use this skill when updating the project to a new Chromium release (typically on `next`).

## 1. Gather Upstream Revisions

Run the helper script to inspect `ungoogled-chromium`, `helium`, and `helium-linux` heads/PRs:

```bash
./scripts/vulcanium-ctl.sh check-upstream
```

Also verify:
- **Chromium official lite tarball**: `https://commondatastorage.googleapis.com/chromium-browser-official/chromium-<VER>-lite.tar.xz` (shared by all three variants: `vulcanium`, `ungoogled-vulcanium`, and `helcanium`).
- **`crubit` revision**: `CRUBIT_REVISION` in Chromium's `tools/rust/update_rust.py` (or Arch's `chromium` PKGBUILD `_crubit_rev`).
- **Helium**: `imputnet/helium` and `imputnet/helium-linux` revisions (note: since `0.23.0.1`, Linux patches live in `helium/patches`, not `helium-linux/patches`, and `helcanium` uses the shared `chromium-<VER>-lite.tar.xz` tarball — do NOT add `chromium-153-hermetic-python.patch` to `helcanium` since Helium's own `use-system-python3.patch` patches `.gn`).

## 2. Download Sources & Compute SHA256

Download into `/home/eren/Projects/vulcanium/src/` (shared `SRCDEST`) and compute `sha256sum` for each tarball before editing PKGBUILDs.

## 3. Update PKGBUILDs & Fetch Script

1. Update `scripts/fetch-source.sh` default version.
2. Update `arch/PKGBUILD` and `aur/vulcanium/PKGBUILD` (`pkgver`, `pkgrel=1`, `_crubit_rev`, `sha256sums[0]`).
3. Update `aur/ungoogled-vulcanium/PKGBUILD` and `aur/helcanium/PKGBUILD`:
   - Set `pkgver`, `pkgrel=1`, `_crubit_rev`, upstream commit/tag, and `sha256sums[0]` (matching the shared `chromium-<VER>-lite.tar.xz`).
   - Local `./scripts/vulcanium-ctl.sh prepare` sets `VULCANIUM_LOCAL_REPO` to symlink `$srcdir/vulcanium` directly to the local working tree (so there is no need to temporarily rewrite `vulcanium.git` to `#branch=next` during local testing).
   - Keep Arch unbundle fixes in sync with `arch/PKGBUILD` (e.g., `zstd.gn` `group("headers")`, `use_alloc_token=false` for system Clang).

## 4. Verify Patch Application (`prepare`)

```bash
./scripts/vulcanium-ctl.sh prepare vulcanium
```

- If a `patches/` hunk fails, inspect the `.rej` file against `build/vulcanium/src/chromium-<VER>/`, update the patch in `patches/`, re-run `./scripts/vulcanium-ctl.sh prepare vulcanium` until `==> Sources are ready.`, and commit the rebased patch on `next`.
- Repeat `./scripts/vulcanium-ctl.sh prepare ungoogled-vulcanium` and `prepare helcanium` before compiling.
