#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC_DIR="${SRCDEST:-${ROOT_DIR}/src}"
BUILD_ROOT="${ROOT_DIR}/build"
SHARED_DIR="${BUILD_ROOT}/shared"
RELEASE_CONF="/tmp/makepkg-release.conf"
ALL_VARIANTS=(vulcanium ungoogled-vulcanium helcanium)
ALL_AUR_PKGS=(vulcanium vulcanium-bin ungoogled-vulcanium ungoogled-vulcanium-bin helcanium helcanium-bin)

usage() {
  cat <<'EOF'
Usage: scripts/vulcanium-ctl.sh <command> [args]

Commands:
  stage [variant|all]                    Stage build/{variant}/ dirs, symlinks, PKGBUILDs & makepkg-release.conf
  sync-shared                            Populate build/shared/ once (Chromium, launcher, crubit, helium-dl-cache)
  prepare [variant|all]                  Stage, sync-shared, and run `makepkg -Co --noconfirm` (CoW reflink + patches)
  build [variant|all] [--incremental]    Sequential portable .pkg.tar.zst build (`-e`, or `-e -f` with --incremental)
  verify [variant|all]                   Verify patch hunk integrity, .pkg.tar.zst contents, args.gn portability, and ldd
  dedup                                  Deduplicate identical source files across build/{shared,*} via Btrfs FIDEDUPERANGE
  test [--ganesh|--graphite|--both] [bin]
                                         Run 30-frame WebGPU + WebCodecs H.264 HW encode/decode test under Wayland
  aur-sync                               Update aur/*-bin PKGBUILDs with built .pkg.tar.zst sha256sums & regen .SRCINFO
  aur-push [commit-msg]                  Push all 6 AUR repos and verify live versions via AUR RPC v5
  check-upstream                         Query upstream Chromium/ungoogled-chromium/Helium revisions
  clean [--out [variant|all] | --old-shared]
                                         Default: remove build/*/pkg & temps; --out removes out/; --old-shared prunes old shared Chromium trees

Variants: vulcanium | ungoogled-vulcanium | helcanium | all
EOF
}

resolve_variants() {
  local target="${1:-all}"
  case "$target" in
    all) printf '%s\n' "${ALL_VARIANTS[@]}" ;;
    vulcanium|ungoogled-vulcanium|helcanium) printf '%s\n' "$target" ;;
    *)
      echo "Unknown variant: $target" >&2
      exit 1
      ;;
  esac
}

ensure_release_conf() {
  cp /etc/makepkg.conf "$RELEASE_CONF"
  cat >> "$RELEASE_CONF" <<'EOF'
PKGEXT='.pkg.tar.zst'
COMPRESSZST=(zstd -c -T0 -15 -)
EOF
}

pkgbuild_for_variant() {
  case "$1" in
    vulcanium) echo "${ROOT_DIR}/aur/vulcanium/PKGBUILD" ;;
    ungoogled-vulcanium) echo "${ROOT_DIR}/aur/ungoogled-vulcanium/PKGBUILD" ;;
    helcanium) echo "${ROOT_DIR}/aur/helcanium/PKGBUILD" ;;
  esac
}

cmd_stage() {
  local target="${1:-all}"
  mkdir -p "$SRC_DIR" "$BUILD_ROOT" "$SHARED_DIR"
  ln -sfn "${ROOT_DIR}/patches" "${BUILD_ROOT}/patches"
  ln -sfn "${ROOT_DIR}/config" "${BUILD_ROOT}/config"
  ensure_release_conf

  local v
  while IFS= read -r v; do
    mkdir -p "${BUILD_ROOT}/${v}"
    cp "$(pkgbuild_for_variant "$v")" "${BUILD_ROOT}/${v}/PKGBUILD"
    if [[ -d "${BUILD_ROOT}/${v}/src" ]]; then
      if [[ ! -e "${BUILD_ROOT}/${v}/src/vulcanium" || -L "${BUILD_ROOT}/${v}/src/vulcanium" ]]; then
        ln -sfn "$ROOT_DIR" "${BUILD_ROOT}/${v}/src/vulcanium"
      fi
    fi
    echo "Staged ${BUILD_ROOT}/${v}"
  done < <(resolve_variants "$target")
}

cmd_sync_shared() {
  local base_pkgbuild="${ROOT_DIR}/aur/vulcanium/PKGBUILD"
  local pkgver launcher_ver crubit_rev
  pkgver="$(sed -n 's/^pkgver=//p' "$base_pkgbuild" | head -n1)"
  launcher_ver="$(sed -n 's/^_launcher_ver=//p' "$base_pkgbuild" | head -n1)"
  crubit_rev="$(sed -n 's/^_crubit_rev=//p' "$base_pkgbuild" | head -n1)"

  mkdir -p "$SRC_DIR" "$SHARED_DIR" "${SHARED_DIR}/helium-dl-cache"

  local lite_tar="${SRC_DIR}/chromium-${pkgver}-lite.tar.xz"
  local launcher_tar="${SRC_DIR}/chromium-launcher-${launcher_ver}.tar.gz"
  if [[ ( ! -d "${SHARED_DIR}/chromium-${pkgver}" && ! -f "$lite_tar" ) || ( ! -d "${SHARED_DIR}/chromium-launcher-${launcher_ver}" && ! -f "$launcher_tar" ) || ! -d "${SRC_DIR}/crubit" ]]; then
    cmd_stage vulcanium >/dev/null
    echo "==> Fetching/verifying shared source archives into ${SRC_DIR}..."
    (cd "${BUILD_ROOT}/vulcanium" && SRCDEST="$SRC_DIR" makepkg --verifysource --noconfirm)
  fi

  if [[ ! -d "${SHARED_DIR}/chromium-${pkgver}" ]]; then
    echo "==> Extracting shared Chromium ${pkgver} source..."
    rm -rf "${SHARED_DIR}/.extract-chromium"
    mkdir -p "${SHARED_DIR}/.extract-chromium"
    bsdtar -xf "$lite_tar" -C "${SHARED_DIR}/.extract-chromium"
    mv "${SHARED_DIR}/.extract-chromium/chromium-${pkgver}" "${SHARED_DIR}/chromium-${pkgver}"
    rmdir "${SHARED_DIR}/.extract-chromium"
  else
    echo "Shared Chromium ${pkgver} ready: ${SHARED_DIR}/chromium-${pkgver}"
  fi

  if [[ ! -d "${SHARED_DIR}/chromium-launcher-${launcher_ver}" ]]; then
    echo "==> Extracting shared chromium-launcher-${launcher_ver}..."
    rm -rf "${SHARED_DIR}/.extract-launcher"
    mkdir -p "${SHARED_DIR}/.extract-launcher"
    bsdtar -xf "$launcher_tar" -C "${SHARED_DIR}/.extract-launcher"
    mv "${SHARED_DIR}/.extract-launcher/chromium-launcher-${launcher_ver}" "${SHARED_DIR}/chromium-launcher-${launcher_ver}"
    rmdir "${SHARED_DIR}/.extract-launcher"
  else
    echo "Shared chromium-launcher-${launcher_ver} ready: ${SHARED_DIR}/chromium-launcher-${launcher_ver}"
  fi

  local current_crubit=""
  if [[ -d "${SHARED_DIR}/crubit/.git" || -f "${SHARED_DIR}/crubit/.git" ]]; then
    current_crubit="$(git -C "${SHARED_DIR}/crubit" rev-parse HEAD 2>/dev/null || true)"
  fi
  if [[ "$current_crubit" != "$crubit_rev" ]]; then
    echo "==> Syncing shared crubit @ ${crubit_rev:0:12}..."
    if ! git -C "${SRC_DIR}/crubit" cat-file -e "${crubit_rev}^{commit}" 2>/dev/null; then
      if [[ -d "${SRC_DIR}/crubit" ]]; then
        git -C "${SRC_DIR}/crubit" fetch --all --tags
      else
        git clone --mirror "https://chromium.googlesource.com/external/github.com/google/crubit.git" "${SRC_DIR}/crubit"
      fi
    fi
    if [[ ! -d "${SHARED_DIR}/crubit/.git" ]]; then
      rm -rf "${SHARED_DIR}/crubit"
      git clone --no-checkout "${SRC_DIR}/crubit" "${SHARED_DIR}/crubit"
    else
      git -C "${SHARED_DIR}/crubit" fetch --tags --force "${SRC_DIR}/crubit" '+refs/heads/*:refs/remotes/origin/*'
    fi
    git -C "${SHARED_DIR}/crubit" checkout -f "$crubit_rev"
    (cd "${SHARED_DIR}/crubit" && cargo fetch --locked --target host-tuple)
  else
    echo "Shared crubit ready @ ${crubit_rev:0:12}: ${SHARED_DIR}/crubit"
  fi
}

cmd_prepare() {
  local target="${1:-all}"
  cmd_stage "$target"
  cmd_sync_shared
  local v
  while IFS= read -r v; do
    echo "==> Preparing ${v}..."
    (cd "${BUILD_ROOT}/${v}" && \
      SRCDEST="$SRC_DIR" \
      VULCANIUM_SHARED_SRC="$SHARED_DIR" \
      VULCANIUM_LOCAL_REPO="$ROOT_DIR" \
      makepkg -Co --noconfirm)
  done < <(resolve_variants "$target")
}

cmd_build() {
  local target="all"
  local incremental=0
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --incremental|-i) incremental=1 ;;
      *) target="$1" ;;
    esac
    shift
  done

  ensure_release_conf
  local secret_env="${HOME}/.config/vulcanium/build-secret.env"
  if [[ -f "$secret_env" ]]; then
    set -a
    # shellcheck source=/dev/null
    source "$secret_env"
    set +a
  fi
  local flags=(-e --noconfirm)
  if (( incremental )); then
    flags=(-e -f --noconfirm)
  fi

  local v
  while IFS= read -r v; do
    echo "==> Building ${v} (portable=${VULCANIUM_PORTABLE:-1}, flags=${flags[*]})..."
    (cd "${BUILD_ROOT}/${v}" && \
      VULCANIUM_PORTABLE="${VULCANIUM_PORTABLE:-1}" \
      SRCDEST="$SRC_DIR" \
      VULCANIUM_SHARED_SRC="$SHARED_DIR" \
      VULCANIUM_LOCAL_REPO="$ROOT_DIR" \
      makepkg --config "$RELEASE_CONF" "${flags[@]}")
  done < <(resolve_variants "$target")
}

cmd_dedup() {
  local pkgver
  pkgver="$(sed -n 's/^pkgver=//p' "${ROOT_DIR}/aur/vulcanium/PKGBUILD" | head -n1)"
  python3 - "$BUILD_ROOT" "$SHARED_DIR" "$pkgver" "${ALL_VARIANTS[@]}" <<'PY'
import errno
import fcntl
import os
import stat
import struct
import sys

build_root = sys.argv[1]
shared_dir = sys.argv[2]
pkgver = sys.argv[3]
variants = sys.argv[4:]

FIDEDUPERANGE = 0xC0189436
CHUNK_SIZE = 16 * 1024 * 1024
MIN_SIZE = 4096

shared_tree = os.path.join(shared_dir, f"chromium-{pkgver}")
if os.path.isdir(shared_tree):
    ref_root = shared_tree
    dst_variants = variants
else:
    ref_root = os.path.join(build_root, "vulcanium", "src", f"chromium-{pkgver}")
    dst_variants = [v for v in variants if v != "vulcanium"]

if not os.path.isdir(ref_root):
    print(f"Reference tree not found: {ref_root}", file=sys.stderr)
    sys.exit(1)

print(f"Deduplicating against reference tree: {ref_root}")
total_files = 0
total_bytes = 0
unsupported = False

for v in dst_variants:
    dst_root = os.path.join(build_root, v, "src", f"chromium-{pkgver}")
    if not os.path.isdir(dst_root):
        print(f"Skipping missing variant tree: {dst_root}")
        continue

    v_files = 0
    v_bytes = 0
    for root, dirs, files in os.walk(dst_root):
        rel_dir = os.path.relpath(root, dst_root)
        if rel_dir == "out" or rel_dir.startswith("out/"):
            dirs[:] = []
            continue
        if "out" in dirs and rel_dir == ".":
            dirs.remove("out")
        for fn in files:
            dst_path = os.path.join(root, fn)
            try:
                dst_st = os.lstat(dst_path)
            except OSError:
                continue
            if not stat.S_ISREG(dst_st.st_mode) or dst_st.st_size < MIN_SIZE:
                continue
            rel = os.path.relpath(dst_path, dst_root)
            src_path = os.path.join(ref_root, rel)
            try:
                src_st = os.lstat(src_path)
            except OSError:
                continue
            if not stat.S_ISREG(src_st.st_mode) or src_st.st_size != dst_st.st_size:
                continue
            if src_st.st_dev == dst_st.st_dev and src_st.st_ino == dst_st.st_ino:
                continue

            try:
                with open(src_path, "rb") as sf, open(dst_path, "r+b") as df:
                    if sf.read(4096) != df.read(4096):
                        continue
                    src_fd = sf.fileno()
                    dst_fd = df.fileno()
                    size = src_st.st_size
                    offset = 0
                    file_deduped = 0
                    while offset < size:
                        chunk_len = min(CHUNK_SIZE, size - offset)
                        buf = bytearray(struct.pack("=QQHHIqQQiI", offset, chunk_len, 1, 0, 0, dst_fd, offset, 0, 0, 0))
                        fcntl.ioctl(src_fd, FIDEDUPERANGE, buf, True)
                        bytes_deduped = struct.unpack_from("=Q", buf, 40)[0]
                        status = struct.unpack_from("=i", buf, 48)[0]
                        if status == 0:
                            file_deduped += bytes_deduped
                        elif status < 0:
                            if -status in (errno.EOPNOTSUPP, errno.ENOTTY, errno.EPERM):
                                unsupported = True
                            break
                        else:
                            break
                        offset += chunk_len
                    if file_deduped > 0:
                        v_files += 1
                        v_bytes += file_deduped
            except OSError as e:
                if e.errno in (errno.EOPNOTSUPP, errno.ENOTTY):
                    unsupported = True
                    break
                continue
        if unsupported:
            break

    total_files += v_files
    total_bytes += v_bytes
    print(f"  {v}: {v_files} files deduplicated ({v_bytes / (1024**3):.2f} GiB)")
    if unsupported:
        print("FIDEDUPERANGE is not supported on this filesystem.", file=sys.stderr)
        sys.exit(1)

print(f"Total deduplicated: {total_files} files ({total_bytes / (1024**3):.2f} GiB)")
PY
}

write_vtest_html() {
  cat > /tmp/vtest-suite.html <<'EOF'
<!doctype html>
<html>
<head><meta charset="utf-8"><title>VTest</title></head>
<body>
<script>
(async () => {
  const results = [];
  try {
    if (!navigator.gpu) throw new Error('navigator.gpu is undefined');
    const adapter = await navigator.gpu.requestAdapter();
    if (!adapter) throw new Error('requestAdapter() returned null');
    const info = adapter.info || {};
    results.push(`WebGPU:ok(${info.vendor || ''}/${info.architecture || ''})`);

    const width = 640, height = 360, numFrames = 30;
    const encCfg = {
      codec: 'avc1.42001f',
      width, height,
      bitrate: 1_000_000,
      framerate: 30,
      hardwareAcceleration: 'prefer-hardware',
      avc: { format: 'annexb' }
    };
    const encSup = await VideoEncoder.isConfigSupported(encCfg);
    if (!encSup.supported) throw new Error('VideoEncoder config not supported');

    const chunks = [];
    let encError = null;
    const encoder = new VideoEncoder({
      output: (chunk) => chunks.push(chunk),
      error: (e) => { encError = e; }
    });
    encoder.configure(encCfg);

    const canvas = new OffscreenCanvas(width, height);
    const ctx = canvas.getContext('2d');
    const tEnc0 = performance.now();
    for (let i = 0; i < numFrames; i++) {
      ctx.fillStyle = `rgb(${(i * 8) % 255}, 100, 200)`;
      ctx.fillRect(0, 0, width, height);
      const frame = new VideoFrame(canvas, { timestamp: i * 33333 });
      encoder.encode(frame, { keyFrame: i === 0 });
      frame.close();
    }
    await encoder.flush();
    const encMs = Math.round(performance.now() - tEnc0);
    encoder.close();
    if (encError) throw encError;
    if (chunks.length !== numFrames) throw new Error(`Encoded ${chunks.length} != ${numFrames}`);
    results.push(`Encode:ok(${chunks.length}chunks,${encMs}ms)`);

    const decCfg = {
      codec: 'avc1.42001f',
      codedWidth: width,
      codedHeight: height,
      hardwareAcceleration: 'prefer-hardware'
    };
    const decSup = await VideoDecoder.isConfigSupported(decCfg);
    if (!decSup.supported) throw new Error('VideoDecoder config not supported');

    let decodedFrames = 0;
    let decError = null;
    const decoder = new VideoDecoder({
      output: (frame) => { decodedFrames++; frame.close(); },
      error: (e) => { decError = e; }
    });
    decoder.configure(decCfg);
    const tDec0 = performance.now();
    for (const c of chunks) decoder.decode(c);
    await decoder.flush();
    const decMs = Math.round(performance.now() - tDec0);
    decoder.close();
    if (decError) throw decError;
    if (decodedFrames !== chunks.length) throw new Error(`Decoded ${decodedFrames} != ${chunks.length}`);
    results.push(`Decode:ok(${decodedFrames}frames,${decMs}ms)`);

    const msg = `VTEST_RESULT: PASS [${results.join(', ')}]`;
    console.log(msg);
    document.title = msg;
  } catch (err) {
    const msg = `VTEST_RESULT: FAIL: ${err && err.stack ? err.stack : err}`;
    console.error(msg);
    document.title = msg;
  }
})();
</script>
</body>
</html>
EOF
}

run_vtest_mode() {
  local mode="$1"
  local bin="$2"
  local log="/tmp/vtest-${mode}.log"
  local udir="/tmp/vtest-${mode}"
  rm -rf "$udir" "$log"

  local -a flags=()
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%%#*}"
    [[ -n "${line//[[:space:]]/}" ]] || continue
    for tok in $line; do
      if [[ "$mode" == "graphite" && "$tok" == --enable-features=* ]]; then
        tok="${tok},SkiaGraphite"
      fi
      flags+=("$tok")
    done
  done < "${ROOT_DIR}/config/vulcanium-flags.conf"

  flags+=(
    "--disable-features=VaapiVideoDecoder,VaapiVideoEncoder,VaapiVideoDecodeLinuxGL,VaapiOnNvidiaGPUs,AcceleratedVideoDecodeLinuxGL"
    "--user-data-dir=${udir}"
    "--no-first-run"
    "--enable-logging=stderr"
    "--vmodule=vulkan_video*=1"
    "file:///tmp/vtest-suite.html"
  )

  echo "==> Running ${mode} test on ${bin}..."
  WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-1}" \
  XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" \
    timeout 15s "$bin" "${flags[@]}" >"$log" 2>&1 || true

  grep -E "VTEST_RESULT|VulkanVideoDecoder copy stats|VulkanVideoEncodeAccelerator: async|VulkanVideoDecoder: async|GPU process exited" "$log" || true

  if grep -q "GPU process exited unexpectedly" "$log"; then
    echo "FAIL (${mode}): GPU process crashed!" >&2
    return 1
  fi
  if ! grep -q "VTEST_RESULT: PASS" "$log"; then
    echo "FAIL (${mode}): VTEST_RESULT: PASS not found in ${log}" >&2
    return 1
  fi
}

cmd_test() {
  local mode="both"
  local bin=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --ganesh) mode="ganesh" ;;
      --graphite) mode="graphite" ;;
      --both) mode="both" ;;
      *) bin="$1" ;;
    esac
    shift
  done

  if [[ -z "$bin" ]]; then
    local pkgver
    pkgver="$(sed -n 's/^pkgver=//p' "${ROOT_DIR}/arch/PKGBUILD" | head -n1)"
    bin="${BUILD_ROOT}/vulcanium/src/chromium-${pkgver}/out/Release/chrome"
  fi
  if [[ ! -x "$bin" ]]; then
    echo "Binary not executable: $bin" >&2
    exit 1
  fi

  write_vtest_html
  local rc=0
  case "$mode" in
    ganesh) run_vtest_mode ganesh "$bin" || rc=1 ;;
    graphite) run_vtest_mode graphite "$bin" || rc=1 ;;
    both)
      run_vtest_mode ganesh "$bin" || rc=1
      run_vtest_mode graphite "$bin" || rc=1
      ;;
  esac
  rm -rf /tmp/vtest-ganesh /tmp/vtest-graphite /tmp/vtest-suite.html
  return "$rc"
}

cmd_aur_sync() {
  local pkgver pkgrel
  pkgver="$(sed -n 's/^pkgver=//p' "${ROOT_DIR}/arch/PKGBUILD" | head -n1)"
  pkgrel="$(sed -n 's/^pkgrel=//p' "${ROOT_DIR}/arch/PKGBUILD" | head -n1)"

  local v pkgfile sum bin_pkgbuild
  for v in "${ALL_VARIANTS[@]}"; do
    pkgfile="${BUILD_ROOT}/${v}/${v}-${pkgver}-${pkgrel}-x86_64.pkg.tar.zst"
    if [[ ! -f "$pkgfile" ]]; then
      echo "Missing built package: $pkgfile" >&2
      exit 1
    fi
    sum="$(sha256sum "$pkgfile" | awk '{print $1}')"
    bin_pkgbuild="${ROOT_DIR}/aur/${v}-bin/PKGBUILD"
    sed -i -E \
      -e "s/^pkgver=.*/pkgver=${pkgver}/" \
      -e "s/^pkgrel=.*/pkgrel=${pkgrel}/" \
      -e "s/^sha256sums=.*/sha256sums=('${sum}')/" \
      "$bin_pkgbuild"
    echo "Updated ${v}-bin (${pkgver}-${pkgrel}, sha256=${sum:0:12}...)"
  done

  local d
  for d in "${ALL_AUR_PKGS[@]}"; do
    (cd "${ROOT_DIR}/aur/${d}" && makepkg --printsrcinfo > .SRCINFO)
    echo "Regenerated aur/${d}/.SRCINFO"
  done
}

cmd_aur_push() {
  local pkgver pkgrel msg
  pkgver="$(sed -n 's/^pkgver=//p' "${ROOT_DIR}/arch/PKGBUILD" | head -n1)"
  pkgrel="$(sed -n 's/^pkgrel=//p' "${ROOT_DIR}/arch/PKGBUILD" | head -n1)"
  msg="${1:-Update to ${pkgver}-${pkgrel}}"

  rm -rf /tmp/aur-push && mkdir -p /tmp/aur-push
  local pkg
  for pkg in "${ALL_AUR_PKGS[@]}"; do
    echo "=== Pushing ${pkg} ==="
    git clone "ssh://aur@aur.archlinux.org/${pkg}.git" "/tmp/aur-push/${pkg}"
    cp "${ROOT_DIR}/aur/${pkg}/PKGBUILD" "${ROOT_DIR}/aur/${pkg}/.SRCINFO" "/tmp/aur-push/${pkg}/"
    (
      cd "/tmp/aur-push/${pkg}"
      git add PKGBUILD .SRCINFO
      if git diff --cached --quiet; then
        echo "No changes for ${pkg}"
      else
        git commit -m "$msg"
        git push
      fi
    )
  done
  rm -rf /tmp/aur-push

  echo "=== AUR RPC v5 Check ==="
  curl -s "https://aur.archlinux.org/rpc/v5/info?arg[]=vulcanium&arg[]=vulcanium-bin&arg[]=ungoogled-vulcanium&arg[]=ungoogled-vulcanium-bin&arg[]=helcanium&arg[]=helcanium-bin" | \
    python3 -c "import sys,json; [print(r['Name'], r['Version']) for r in json.load(sys.stdin).get('results',[])]"
}

cmd_check_upstream() {
  python3 - <<'PY'
import json, urllib.request

def get_json(url):
    req = urllib.request.Request(url, headers={"User-Agent": "vulcanium-ctl"})
    with urllib.request.urlopen(req, timeout=15) as r:
        return json.load(r)

def get_text(url):
    req = urllib.request.Request(url, headers={"User-Agent": "vulcanium-ctl"})
    with urllib.request.urlopen(req, timeout=15) as r:
        return r.read().decode().strip()

print("=== ungoogled-chromium ===")
tags = get_json("https://api.github.com/repos/ungoogled-software/ungoogled-chromium/tags?per_page=3")
for t in tags:
    print("  tag:", t["name"], t["commit"]["sha"][:10])
prs = get_json("https://api.github.com/repos/ungoogled-software/ungoogled-chromium/pulls?state=open&per_page=5")
for p in prs:
    if "chromium" in p["title"].lower() or "update" in p["title"].lower():
        print(f"  PR #{p['number']}: {p['title']} ({p['head']['repo']['full_name']} @ {p['head']['sha'][:10]})")

print("=== helium ===")
print("  chromium_version.txt:", get_text("https://raw.githubusercontent.com/imputnet/helium/main/chromium_version.txt"))
hm = get_json("https://api.github.com/repos/imputnet/helium/commits/main")
print("  main:", hm["sha"][:10], hm["commit"]["message"].splitlines()[0])

print("=== helium-linux ===")
hlm = get_json("https://api.github.com/repos/imputnet/helium-linux/commits/main")
print("  main:", hlm["sha"][:10], hlm["commit"]["message"].splitlines()[0])
hlt = get_json("https://api.github.com/repos/imputnet/helium-linux/tags?per_page=2")
for t in hlt:
    print("  tag:", t["name"], t["commit"]["sha"][:10])
PY
}

cmd_clean() {
  if [[ $# -eq 0 ]]; then
    rm -rf "${BUILD_ROOT}"/*/pkg /tmp/vtest-* /tmp/vulcanium-pkg-check /tmp/aur-push
    echo "Cleaned build/*/pkg and temporary /tmp directories."
    return 0
  fi

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --out)
        local target="all"
        if [[ -n "${2:-}" && "${2:-}" != --* ]]; then
          target="$2"
          shift
        fi
        local v
        while IFS= read -r v; do
          rm -rf "${BUILD_ROOT}/${v}"/src/chromium-*/out
          echo "Cleaned out/ for ${v}."
        done < <(resolve_variants "$target")
        ;;
      --old-shared)
        local pkgver d
        pkgver="$(sed -n 's/^pkgver=//p' "${ROOT_DIR}/aur/vulcanium/PKGBUILD" | head -n1)"
        for d in "${SHARED_DIR}"/chromium-*; do
          [[ -d "$d" ]] || continue
          case "$(basename "$d")" in
            "chromium-${pkgver}"|chromium-launcher-*) continue ;;
          esac
          rm -rf "$d"
          echo "Removed old shared tree: $d"
        done
        ;;
      *)
        echo "Unknown clean option: $1" >&2
        exit 1
        ;;
    esac
    shift
  done
}

cmd_verify() {
  local target="${1:-all}"
  local fail=0

  echo "==> [1/4] Checking patch series hunk integrity..."
  if ! python3 - "$ROOT_DIR" <<'PY'
import os, re, sys
root = sys.argv[1]
series = os.path.join(root, "patches", "series")
hunk_re = re.compile(r"^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@")
ok = True
count = 0
with open(series, "r", encoding="utf-8") as f:
    for raw in f:
        rel = raw.strip()
        if not rel or rel.startswith("#"):
            continue
        count += 1
        path = os.path.join(root, "patches", rel)
        if not os.path.isfile(path):
            print(f"MISSING PATCH: {rel}")
            ok = False
            continue
        lines = open(path, "r", encoding="utf-8").read().splitlines()
        i = 0
        while i < len(lines):
            m = hunk_re.match(lines[i])
            if m:
                old_exp = int(m.group(2)) if m.group(2) is not None else 1
                new_exp = int(m.group(4)) if m.group(4) is not None else 1
                old_got = new_got = 0
                j = i + 1
                while j < len(lines):
                    ln = lines[j]
                    if ln.startswith("@@ ") or ln.startswith("--- ") or ln.startswith("+++ ") or ln.startswith("diff --git "):
                        break
                    if ln.startswith("+"):
                        new_got += 1
                    elif ln.startswith("-"):
                        old_got += 1
                    elif ln.startswith(" ") or ln == "":
                        old_got += 1
                        new_got += 1
                    elif ln.startswith("\\"):
                        pass
                    else:
                        break
                    j += 1
                if old_got != old_exp or new_got != new_exp:
                    print(f"MISMATCH {rel}:{i+1}: header -{old_exp}/+{new_exp}, got -{old_got}/+{new_got}")
                    ok = False
                i = j
            else:
                i += 1
if not ok:
    sys.exit(1)
print(f"    OK ({count} patches in patches/series)")
PY
  then
    fail=1
  fi

  local v
  while IFS= read -r v; do
    local bdir="${BUILD_ROOT}/${v}"
    echo "==> Verifying variant: ${v}"

    # 2. Package archive sanity
    local pkg
    pkg="$(find "$bdir" -maxdepth 1 -type f -name "${v}-*.pkg.tar.zst" 2>/dev/null | sort -V | tail -n1 || true)"
    if [[ -n "$pkg" ]]; then
      echo "  [2/4] Package archive: $(basename "$pkg")"
      local toc
      toc="$(bsdtar -tf "$pkg" 2>/dev/null || true)"
      local expected_cfg="etc/vulcanium/default-flags.conf"
      [[ "$v" == "helcanium" ]] && expected_cfg="etc/helcanium/default-flags.conf"
      for req in "usr/bin/vulcanium-diag" "$expected_cfg"; do
        if [[ "$toc" != *"$req"* ]]; then
          echo "    [FAIL] Missing $req in package archive" >&2
          fail=1
        fi
      done
      if ! printf '%s\n' "$toc" | grep -qE '^usr/share/applications/.*\.desktop$'; then
        echo "    [FAIL] Missing .desktop file in package archive" >&2
        fail=1
      fi
      if ! printf '%s\n' "$toc" | grep -qE '^usr/share/icons/hicolor/.*/apps/.*\.png$'; then
        echo "    [FAIL] Missing hicolor PNG icon in package archive" >&2
        fail=1
      fi
      echo "    OK (required files present)"
    else
      echo "  [2/4] Package archive: (none found in $bdir, skipping)"
    fi

    # 3. Portable build check (args.gn)
    local src_tree
    src_tree="$(find "${bdir}/src" -maxdepth 1 -type d -name 'chromium-*' 2>/dev/null | sort -V | tail -n1 || true)"
    if [[ -n "$src_tree" && -f "${src_tree}/out/Release/args.gn" ]]; then
      echo "  [3/4] Checking args.gn portability..."
      if [[ "${VULCANIUM_PORTABLE:-1}" == "1" ]] && grep -q 'march=native' "${src_tree}/out/Release/args.gn"; then
        echo "    [FAIL] args.gn contains march=native while VULCANIUM_PORTABLE=1" >&2
        fail=1
      else
        echo "    OK (no march=native leak)"
      fi
    else
      echo "  [3/4] Checking args.gn portability: (no out/Release/args.gn, skipping)"
    fi

    # 4. ldd check on built binary
    local bin=""
    if [[ -n "$src_tree" ]]; then
      if [[ -x "${src_tree}/out/Release/helium" ]]; then
        bin="${src_tree}/out/Release/helium"
      elif [[ -x "${src_tree}/out/Release/chrome" ]]; then
        bin="${src_tree}/out/Release/chrome"
      fi
    fi
    if [[ -n "$bin" ]]; then
      echo "  [4/4] Checking shared libraries (ldd $(basename "$bin"))..."
      local missing
      missing="$(ldd "$bin" 2>/dev/null | grep 'not found' || true)"
      if [[ -n "$missing" ]]; then
        echo "    [FAIL] Missing shared libraries:" >&2
        printf '%s\n' "$missing" >&2
        fail=1
      else
        echo "    OK (all shared libraries resolved)"
      fi
    else
      echo "  [4/4] Checking shared libraries: (no built binary, skipping)"
    fi
  done < <(resolve_variants "$target")

  if (( fail != 0 )); then
    echo "==> VERIFY FAILED" >&2
    exit 1
  fi
  echo "==> VERIFY PASSED"
}

cmd="${1:-}"
if [[ -z "$cmd" || "$cmd" == "-h" || "$cmd" == "--help" ]]; then
  usage
  exit 0
fi
shift

case "$cmd" in
  stage) cmd_stage "$@" ;;
  sync-shared) cmd_sync_shared "$@" ;;
  prepare) cmd_prepare "$@" ;;
  build) cmd_build "$@" ;;
  verify) cmd_verify "$@" ;;
  dedup) cmd_dedup "$@" ;;
  test) cmd_test "$@" ;;
  aur-sync) cmd_aur_sync "$@" ;;
  aur-push) cmd_aur_push "$@" ;;
  check-upstream) cmd_check_upstream "$@" ;;
  clean) cmd_clean "$@" ;;
  *)
    echo "Unknown command: $cmd" >&2
    usage
    exit 1
    ;;
esac
