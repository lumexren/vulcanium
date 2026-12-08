---
name: build-packages
description: >-
  Build portable .pkg.tar.zst Arch packages for vulcanium, ungoogled-vulcanium,
  and helcanium sequentially, or perform fast incremental rebuilds after editing
  C++ sources in an existing build tree.
---

# Package Build & Incremental Rebuild Runbook

## 1. Prepare Release `makepkg` Config

Ensure `/tmp/makepkg-release.conf` forces `.pkg.tar.zst` output:

```bash
cp /etc/makepkg.conf /tmp/makepkg-release.conf
cat >> /tmp/makepkg-release.conf <<'EOF'
PKGEXT='.pkg.tar.zst'
COMPRESSZST=(zstd -c -T0 -15 -)
EOF
```

## 2. Stage Mainline `build/` Directory

Use the single permanent `build/` directory (never create per-version `build-x` folders). Link `patches` and `config` in `build/` (because `arch/PKGBUILD` references `$startdir/../patches` and `$startdir/../config`):

```bash
mkdir -p build/vulcanium build/ungoogled-vulcanium build/helcanium
ln -sfn /home/eren/Projects/vulcanium/patches build/patches
ln -sfn /home/eren/Projects/vulcanium/config build/config
cp arch/PKGBUILD build/vulcanium/PKGBUILD
cp aur/ungoogled-vulcanium/PKGBUILD build/ungoogled-vulcanium/PKGBUILD
cp aur/helcanium/PKGBUILD build/helcanium/PKGBUILD
```

## 3. Sequential Full Build (One Variant at a Time)

Never run two Chromium `ninja` builds concurrently on 15 GiB RAM.

1. Extract & patch (`prepare()`):
   ```bash
   SRCDEST=/home/eren/Projects/vulcanium/src makepkg -Co --noconfirm
   ```
2. Compile & package (`build()` + `package()`), skipping `prepare()`:
   ```bash
   VULCANIUM_PORTABLE=1 SRCDEST=/home/eren/Projects/vulcanium/src \
     makepkg --config /tmp/makepkg-release.conf -e --noconfirm
   ```
   *(Each full build takes ~60–90+ minutes with `ninja -j6`; use background execution with `NotificationTimeoutSeconds: 600`.)*

## 4. Fast Incremental Rebuild (After C++ Fixes)

When fixing a C++ bug without wiping `out/Release`:

1. Edit the `.cc`/`.h` files directly inside `build/<variant>/src/chromium-<VER>/`.
2. Sync the exact change back to `patches/` so `git` and clean builds match.
3. If files were copied with old mtimes, `touch` them so `ninja` detects the change.
4. Rebuild incrementally (`-e` skips `prepare()`, `-f` overwrites existing `.pkg.tar.zst`):
   ```bash
   VULCANIUM_PORTABLE=1 SRCDEST=/home/eren/Projects/vulcanium/src \
     makepkg --config /tmp/makepkg-release.conf -e -f --noconfirm
   ```

## 5. Package Sanity Check

Verify the generated `.pkg.tar.zst` exists, inspect contents with `bsdtar -tf`, and check binary `--version`.
