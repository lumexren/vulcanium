---
name: build-packages
description: >-
  Build portable .pkg.tar.zst Arch packages for vulcanium, ungoogled-vulcanium,
  and helcanium sequentially, or perform fast incremental rebuilds after editing
  C++ sources in an existing build tree.
---

# Package Build & Incremental Rebuild Runbook

Use `./scripts/vulcanium-ctl.sh` for all staging, full builds, and incremental rebuilds.

## 1. Stage, Sync Shared Base & Prepare

```bash
./scripts/vulcanium-ctl.sh stage all        # creates build/{shared,vulcanium,ungoogled-vulcanium,helcanium}, symlinks & /tmp/makepkg-release.conf
./scripts/vulcanium-ctl.sh sync-shared      # extracts Chromium lite tarball, launcher & crubit once into build/shared/
./scripts/vulcanium-ctl.sh prepare all      # runs stage + sync-shared + makepkg -Co with CoW reflink cloning & local repo symlink
```

Optional disk maintenance:
```bash
./scripts/vulcanium-ctl.sh dedup                  # in-place Btrfs/CoW FIDEDUPERANGE dedup across build/{shared,*} (preserves out/Release mtimes)
./scripts/vulcanium-ctl.sh clean                  # removes build/*/pkg and /tmp/* temps
./scripts/vulcanium-ctl.sh clean --out helcanium  # removes out/ for a specific variant (or all)
./scripts/vulcanium-ctl.sh clean --old-shared     # prunes older build/shared/chromium-* versions
```

## 2. Sequential Full Build (One Variant at a Time)

Never run two Chromium `ninja` builds concurrently on 15 GiB RAM.

```bash
./scripts/vulcanium-ctl.sh build vulcanium
./scripts/vulcanium-ctl.sh build ungoogled-vulcanium
./scripts/vulcanium-ctl.sh build helcanium
# or all three sequentially:
./scripts/vulcanium-ctl.sh build all
```

*(Each full build takes ~60–90+ minutes with `ninja -j6`; use background execution with `NotificationTimeoutSeconds: 600`.)*

## 3. Fast Incremental Rebuild (After C++ Fixes)

1. Edit the `.cc`/`.h` files directly inside `build/<variant>/src/chromium-<VER>/` and sync the exact change back to `patches/`.
2. If files were copied with old mtimes, `touch` them so `ninja` detects the change.
3. Rebuild incrementally (`-e -f`):
   ```bash
   ./scripts/vulcanium-ctl.sh build vulcanium --incremental
   ```

## 5. Package Sanity Check

Verify the generated `.pkg.tar.zst` exists, inspect contents with `bsdtar -tf`, and check binary `--version`.
