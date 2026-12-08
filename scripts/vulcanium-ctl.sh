#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC_DIR="${SRCDEST:-${ROOT_DIR}/src}"
BUILD_ROOT="${ROOT_DIR}/build"
RELEASE_CONF="/tmp/makepkg-release.conf"
ALL_VARIANTS=(vulcanium ungoogled-vulcanium helcanium)
ALL_AUR_PKGS=(vulcanium vulcanium-bin ungoogled-vulcanium ungoogled-vulcanium-bin helcanium helcanium-bin)

usage() {
  cat <<'EOF'
Usage: scripts/vulcanium-ctl.sh <command> [args]

Commands:
  stage [variant|all]                    Stage build/{variant}/ dirs, symlinks, PKGBUILDs & makepkg-release.conf
  prepare [variant|all]                  Stage and run `makepkg -Co --noconfirm` (extract & patch check)
  build [variant|all] [--incremental]    Sequential portable .pkg.tar.zst build (`-e`, or `-e -f` with --incremental)
  test [--ganesh|--graphite|--both] [bin]
                                         Run 30-frame WebGPU + WebCodecs H.264 HW encode/decode test under Wayland
  aur-sync                               Update aur/*-bin PKGBUILDs with built .pkg.tar.zst sha256sums & regen .SRCINFO
  aur-push [commit-msg]                  Push all 6 AUR repos and verify live versions via AUR RPC v5
  check-upstream                         Query upstream Chromium/ungoogled-chromium/Helium revisions
  clean                                  Remove build/*/pkg staging dirs and /tmp/{vtest-*,vulcanium-pkg-check,aur-push}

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
    vulcanium) echo "${ROOT_DIR}/arch/PKGBUILD" ;;
    ungoogled-vulcanium) echo "${ROOT_DIR}/aur/ungoogled-vulcanium/PKGBUILD" ;;
    helcanium) echo "${ROOT_DIR}/aur/helcanium/PKGBUILD" ;;
  esac
}

cmd_stage() {
  local target="${1:-all}"
  mkdir -p "$SRC_DIR" "$BUILD_ROOT"
  ln -sfn "${ROOT_DIR}/patches" "${BUILD_ROOT}/patches"
  ln -sfn "${ROOT_DIR}/config" "${BUILD_ROOT}/config"
  ensure_release_conf

  local v
  while IFS= read -r v; do
    mkdir -p "${BUILD_ROOT}/${v}"
    cp "$(pkgbuild_for_variant "$v")" "${BUILD_ROOT}/${v}/PKGBUILD"
    echo "Staged ${BUILD_ROOT}/${v}"
  done < <(resolve_variants "$target")
}

cmd_prepare() {
  local target="${1:-all}"
  cmd_stage "$target"
  local v
  while IFS= read -r v; do
    echo "==> Preparing ${v}..."
    (cd "${BUILD_ROOT}/${v}" && SRCDEST="$SRC_DIR" makepkg -Co --noconfirm)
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
      makepkg --config "$RELEASE_CONF" "${flags[@]}")
  done < <(resolve_variants "$target")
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
  rm -rf "${BUILD_ROOT}"/*/pkg /tmp/vtest-* /tmp/vulcanium-pkg-check /tmp/aur-push
  echo "Cleaned build/*/pkg and temporary /tmp directories."
}

cmd="${1:-}"
if [[ -z "$cmd" || "$cmd" == "-h" || "$cmd" == "--help" ]]; then
  usage
  exit 0
fi
shift

case "$cmd" in
  stage) cmd_stage "$@" ;;
  prepare) cmd_prepare "$@" ;;
  build) cmd_build "$@" ;;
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
