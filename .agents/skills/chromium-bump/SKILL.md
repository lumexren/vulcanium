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
- **Chromium official lite tarball**: `https://commondatastorage.googleapis.com/chromium-browser-official/chromium-<VER>-lite.tar.xz`
- **`crubit` revision**: `CRUBIT_REVISION` in Chromium's `tools/rust/update_rust.py` (or Arch's `chromium` PKGBUILD `_crubit_rev`).
- **Helium tarballs**: `https://tarballs.imput.net/chromium-<VER>/chromium-<VER>-{base,linux-x64}.tar.zst` (note: since `0.23.0.1`, Linux patches live in `helium/patches`, not `helium-linux/patches`).

## 2. Download Sources & Compute SHA256

Download into `/home/eren/Projects/vulcanium/src/` (shared `SRCDEST`) and compute `sha256sum` for each tarball before editing PKGBUILDs.

## 3. Update PKGBUILDs & Fetch Script

1. Update `scripts/fetch-source.sh` default version.
2. Update `arch/PKGBUILD` (`pkgver`, `pkgrel=1`, `_crubit_rev`, `sha256sums[0]`).
3. Update `aur/ungoogled-vulcanium/PKGBUILD` and `aur/helcanium/PKGBUILD`:
   - Set `pkgver`, `pkgrel=1`, `_crubit_rev`, upstream commit/tag, and `sha256sums`.
   - Point `vulcanium.git` to `#branch=next` temporarily while testing on `next` (switch back to default `master` before merging PR!).
   - Keep Arch unbundle fixes in sync with `arch/PKGBUILD` (e.g., `zstd.gn` `group("headers")`, `use_alloc_token=false` for system Clang).

## 4. Verify Patch Application (`prepare`)

```bash
./scripts/vulcanium-ctl.sh prepare vulcanium
```

- If a `patches/` hunk fails, inspect the `.rej` file against `build/vulcanium/src/chromium-<VER>/`, update the patch in `patches/`, re-run `./scripts/vulcanium-ctl.sh prepare vulcanium` until `==> Sources are ready.`, and commit the rebased patch on `next`.
- Repeat `./scripts/vulcanium-ctl.sh prepare ungoogled-vulcanium` and `prepare helcanium` before compiling.
