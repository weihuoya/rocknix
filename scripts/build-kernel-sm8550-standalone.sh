#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Build Linux 7.4 for SM8550 directly from upstream tarball + repo patches/DTS/config.
# Bypasses the ROCKNIX package build system; runs natively on an x86_64 Ubuntu runner.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KERNEL_VERSION="${KERNEL_VERSION:-7.4}"
KERNEL_SHA256="${KERNEL_SHA256:-59e4a4492710120c2bbbb4308a230137d40e5c3addfda656ef443153f02c5db6}"
RUST_VERSION="${RUST_VERSION:-1.101.0}"
BINDGEN_VERSION="${BINDGEN_VERSION:-0.72.1}"
BASE_KERNEL_REPO="${BASE_KERNEL_REPO:-weihuoya/rocknix}"
BASE_KERNEL_ASSET="${BASE_KERNEL_ASSET:-kernel-SM8550-7.3.11.tar.zst}"
WORK_ROOT="${WORK_ROOT:-${RUNNER_TEMP:-/tmp}/sm8550-standalone-kernel}"
RUST_HOME="${RUST_HOME:-${RUNNER_TEMP:-/tmp}/kernel-rust}"
BINDGEN_HOME="${BINDGEN_HOME:-${RUNNER_TEMP:-/tmp}/kernel-bindgen}"
export CCACHE_DIR="${CCACHE_DIR:-${RUNNER_TEMP:-/tmp}/ccache-sm8550}"
export CCACHE_MAXSIZE="${CCACHE_MAXSIZE:-2G}"
export CCACHE_SLOPPINESS="${CCACHE_SLOPPINESS:-pch_defines,time_macros,include_file_mtime,include_file_ctime}"
OUT_DIR="${OUT_DIR:-${ROOT}/standalone-kernel-out}"
TOOLCHAIN_RELEASE_TAG="${TOOLCHAIN_RELEASE_TAG:-toolchain-aarch64-SM8550}"
TOOLCHAIN_ASSET="${TOOLCHAIN_ASSET:-toolchain-aarch64-SM8550-e389816a1bf7a28f.tar.zst}"
TOOLCHAIN_DIR="${TOOLCHAIN_DIR:-/work/rocknix/build.ROCKNIX-SM8550.aarch64/toolchain}"
CROSS_TARGET="${CROSS_TARGET:-aarch64-rocknix-linux-gnu}"
BASE_CACHE_DIR="${BASE_CACHE_DIR:-${WORK_ROOT}/base-cache}"

SUDO=""
if [ "${EUID}" -ne 0 ]; then SUDO="sudo"; fi

if [ "${SKIP_DEPS:-0}" != "1" ] && command -v apt-get >/dev/null 2>&1; then
  ${SUDO} apt-get update
  DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a ${SUDO} apt-get install -y --no-install-recommends \
    make flex bison bc \
    libssl-dev libelf-dev zlib1g-dev dwarves kmod cpio zstd xz-utils ccache \
    curl ca-certificates python3 libclang-19-dev libclang-common-19-dev
fi

# Rocknix toolchain wrapper scripts hardcode ${TOOLCHAIN}=/work/rocknix/build... paths.
if [ "${EUID}" -ne 0 ]; then
  sudo mkdir -p /work
  sudo ln -sfnT "${ROOT}" /work/rocknix
else
  mkdir -p /work
  ln -sfnT "${ROOT}" /work/rocknix
fi

if [ ! -x "${TOOLCHAIN_DIR}/bin/${CROSS_TARGET}-gcc" ]; then
  echo "==> Downloading prebuilt toolchain ${TOOLCHAIN_ASSET}"
  mkdir -p "${WORK_ROOT}/tc-dl"
  (
    cd "${WORK_ROOT}/tc-dl"
    ASSET="${TOOLCHAIN_ASSET}"
    URL_BASE="https://github.com/weihuoya/rocknix/releases/download/${TOOLCHAIN_RELEASE_TAG}"
    curl -L --fail --silent --show-error "${URL_BASE}/${ASSET}.aa" -o "${ASSET}.aa"
    curl -L --fail --silent --show-error "${URL_BASE}/${ASSET}.ab" -o "${ASSET}.ab"
    cat "${ASSET}.aa" "${ASSET}.ab" > "${ASSET}"
    rm -f "${ASSET}.aa" "${ASSET}.ab"
    tar --zstd -xf "${ASSET}" -C "${ROOT}"
    rm -f "${ASSET}"
  )
  rm -rf "${WORK_ROOT}/tc-dl"
fi

if [ ! -x "${TOOLCHAIN_DIR}/bin/${CROSS_TARGET}-gcc" ]; then
  GCC_BIN="$(find "${ROOT}" -maxdepth 5 -type f -path "*/toolchain/bin/${CROSS_TARGET}-gcc" 2>/dev/null | head -1 || true)"
  [ -n "${GCC_BIN}" ] || { echo "ERROR: cross gcc not found after extracting toolchain" >&2; exit 1; }
  TOOLCHAIN_DIR="$(cd "$(dirname "${GCC_BIN}")/.." && pwd)"
  TOOLCHAIN_DIR="${TOOLCHAIN_DIR/#${ROOT}/\/work\/rocknix}"
fi

CROSS_COMPILE="${TOOLCHAIN_DIR}/bin/${CROSS_TARGET}-"
if ! "${CROSS_COMPILE}gcc" --version >/dev/null 2>&1; then
  export LD_LIBRARY_PATH="${TOOLCHAIN_DIR}/lib:${TOOLCHAIN_DIR}/lib64:${LD_LIBRARY_PATH:-}"
fi
"${CROSS_COMPILE}gcc" --version

LIBCLANG_SO="$(find /usr/lib/llvm-19 /usr/lib/x86_64-linux-gnu -maxdepth 4 -name 'libclang.so' 2>/dev/null | head -1 || true)"
if [ -n "${LIBCLANG_SO}" ]; then
  export LIBCLANG_PATH="$(dirname "${LIBCLANG_SO}")"
else
  LIBCLANG_SO="$(find /usr/lib -name 'libclang*.so*' 2>/dev/null | head -1 || true)"
  [ -n "${LIBCLANG_SO}" ] || { echo "ERROR: libclang shared library not found" >&2; exit 1; }
  export LIBCLANG_PATH="$(dirname "${LIBCLANG_SO}")"
fi
export LIBCLANG_PATH

if [ ! -x "${RUST_HOME}/bin/rustc" ]; then
  echo "==> Installing official prebuilt Rust ${RUST_VERSION}"
  mkdir -p "${WORK_ROOT}/rust-dl" "${RUST_HOME}"
  for name in \
    "rustc-${RUST_VERSION}-x86_64-unknown-linux-gnu.tar.xz" \
    "cargo-${RUST_VERSION}-x86_64-unknown-linux-gnu.tar.xz" \
    "rust-std-${RUST_VERSION}-x86_64-unknown-linux-gnu.tar.xz" \
    "rust-src-${RUST_VERSION}.tar.xz"; do
    f="${WORK_ROOT}/rust-dl/${name}"
    [ -f "${f}" ] || curl -fL --retry 3 -o "${f}" "https://static.rust-lang.org/dist/${name}"
  done
  if [ "${RUST_VERSION}" = "1.101.0" ]; then
    (cd "${WORK_ROOT}/rust-dl" && sha256sum -c - <<'EOF'
e4b015cbd2cc8abd44ab79e97f813e9f6053069ef1cb3093829d2f25e1a6baed  rustc-1.101.0-x86_64-unknown-linux-gnu.tar.xz
3e345d27736d3fd84da125f6d9023c493bceaa3a8a6d5007cb3988a28fbca20e  cargo-1.101.0-x86_64-unknown-linux-gnu.tar.xz
6114df92459b012144a6cdefd7779549344a115cb145d55541a51cba7719b3b4  rust-std-1.101.0-x86_64-unknown-linux-gnu.tar.xz
3b07a7dead424a5f21ed8a09e5b6547180db934f1236b89ad3cd72a2df677256  rust-src-1.101.0.tar.xz
EOF
    )
  fi
  rm -rf "${WORK_ROOT}/rust-pkg"
  mkdir -p "${WORK_ROOT}/rust-pkg"
  for name in \
    "rustc-${RUST_VERSION}-x86_64-unknown-linux-gnu" \
    "cargo-${RUST_VERSION}-x86_64-unknown-linux-gnu" \
    "rust-std-${RUST_VERSION}-x86_64-unknown-linux-gnu" \
    "rust-src-${RUST_VERSION}"; do
    tar -xf "${WORK_ROOT}/rust-dl/${name}.tar.xz" -C "${WORK_ROOT}/rust-pkg"
    (cd "${WORK_ROOT}/rust-pkg/${name}" && ./install.sh --prefix="${RUST_HOME}" --disable-ldconfig >/dev/null)
  done
fi

export PATH="${RUST_HOME}/bin:${BINDGEN_HOME}/bin:${PATH}"
rustc --version

if [ ! -x "${BINDGEN_HOME}/bin/bindgen" ]; then
  echo "==> Installing bindgen-cli ${BINDGEN_VERSION} with official prebuilt cargo"
  CARGO_HOME="${WORK_ROOT}/cargo-home" cargo install --locked bindgen-cli \
    --version "${BINDGEN_VERSION}" --root "${BINDGEN_HOME}"
fi
bindgen --version

TARBALL="${WORK_ROOT}/linux-${KERNEL_VERSION}.tar.xz"
if [ ! -f "${TARBALL}" ]; then
  curl -fL --retry 3 -o "${TARBALL}" \
    "https://cdn.kernel.org/pub/linux/kernel/v${KERNEL_VERSION%%.*}.x/linux-${KERNEL_VERSION}.tar.xz"
fi
if [ -n "${KERNEL_SHA256}" ]; then
  echo "${KERNEL_SHA256}  ${TARBALL}" | sha256sum -c -
fi

SRC_PARENT="${WORK_ROOT}/src"
SRC_DIR="${SRC_PARENT}/linux-${KERNEL_VERSION}"
rm -rf "${SRC_DIR}"
mkdir -p "${SRC_PARENT}"
tar -xf "${TARBALL}" -C "${SRC_PARENT}"

SERIES="${ROOT}/projects/ROCKNIX/devices/SM8550/patches/linux-7.4/series"
echo "==> Running kernel scripts/rust_is_available.sh"
(cd "${SRC_DIR}" && RUSTC=rustc BINDGEN=bindgen CC="${CROSS_COMPILE}gcc" ./scripts/rust_is_available.sh) || {
  echo "ERROR: kernel rust_is_available.sh failed (check rustc, bindgen, libclang, rust-src)" >&2
  exit 1
}

echo "==> Applying patch series: ${SERIES}"
while IFS= read -r p; do
  case "${p}" in ''|'#'*) continue ;; esac
  [ -f "${ROOT}/${p}" ] || { echo "ERROR: patch missing: ${p}" >&2; exit 1; }
  sed -e "s#@TARGET_CPU@#cortex-x3#g" -e "s#@DEVICE@#SM8550#g" "${ROOT}/${p}" \
    | patch -d "${SRC_DIR}" -p1 --batch --forward --no-backup-if-mismatch >/dev/null \
    || { echo "ERROR: failed applying ${p}" >&2; exit 1; }
done < "${SERIES}"

echo "==> Copying ROCKNIX SM8550 DTS files"
cp -a "${ROOT}/projects/ROCKNIX/devices/SM8550/linux/dts/." "${SRC_DIR}/arch/arm64/boot/dts/"
for dp in "${ROOT}"/projects/ROCKNIX/devices/SM8550/patches/linux-7.4/dts-*.patch; do
  [ -e "${dp}" ] || continue
  echo "==> Applying DTS patch $(basename "${dp}")"
  patch -d "${SRC_DIR}" -p1 -F0 --batch --forward < "${dp}"
done

if [ ! -s "${BASE_CACHE_DIR}/initramfs.cpio.gz" ] || [ ! -s "${BASE_CACHE_DIR}/firmware.tar.zst" ]; then
  echo "==> Fetching base release asset ${BASE_KERNEL_ASSET} for initramfs and firmware"
  BASE_TMP="${WORK_ROOT}/base-dl"
  rm -rf "${BASE_TMP}"; mkdir -p "${BASE_TMP}"
  curl -fL --retry 3 -o "${BASE_TMP}/${BASE_KERNEL_ASSET}" \
    "https://github.com/${BASE_KERNEL_REPO}/releases/download/kernel-SM8550/${BASE_KERNEL_ASSET}"
  tar --zstd -xf "${BASE_TMP}/${BASE_KERNEL_ASSET}" -C "${BASE_TMP}" \
    kernel-artifacts/KERNEL kernel-artifacts/firmware.tar.zst
  mkdir -p "${BASE_CACHE_DIR}"
  cp -f "${BASE_TMP}/kernel-artifacts/firmware.tar.zst" "${BASE_CACHE_DIR}/firmware.tar.zst"
  python3 - "${BASE_TMP}/kernel-artifacts/KERNEL" "${BASE_CACHE_DIR}/initramfs.cpio.gz" "${SRC_DIR}/scripts/extract-vmlinux" <<'PYEOF'
import gzip, subprocess, sys, zlib

kernel_path, out_path, extract_script = sys.argv[1:4]

def find_initrd(buf):
    pos = 0
    while True:
        i = buf.find(b"\x1f\x8b\x08", pos)
        if i < 0:
            return None
        pos = i + 1
        try:
            d = zlib.decompressobj(31)
            out = d.decompress(buf[i:])
            if d.eof and len(out) > 1000000 and out[:6] in (b"070701", b"070702"):
                n = len(buf) - i - len(d.unused_data)
                gz = buf[i:i + n]
                assert gzip.decompress(gz) == out
                return gz
        except Exception:
            pass
    return None

raw = open(kernel_path, "rb").read()
gz = find_initrd(raw)
if gz is None:
    vmlinux = subprocess.run(["bash", extract_script, kernel_path], check=True, capture_output=True).stdout
    gz = find_initrd(vmlinux)
if gz is None:
    sys.exit("ERROR: embedded initramfs not found in base KERNEL")
open(out_path, "wb").write(gz)
print(f"Extracted embedded initramfs: {len(gz)} compressed bytes")
PYEOF
  rm -rf "${BASE_TMP}"
fi

echo "==> Preparing kernel config"
cp "${ROOT}/projects/ROCKNIX/devices/SM8550/linux/linux.aarch64.conf" "${SRC_DIR}/.config"
cd "${SRC_DIR}"
./scripts/config --file .config \
  --set-str INITRAMFS_SOURCE "${BASE_CACHE_DIR}/initramfs.cpio.gz" \
  --disable ANDROID_BINDER_IPC \
  --disable ANDROID_BINDERFS \
  --enable RUST \
  --enable ANDROID_BINDER_IPC_RUST \
  --set-str ANDROID_BINDER_DEVICES "binder,hwbinder,vndbinder"

HOSTCC_BIN="${HOSTCC:-/usr/bin/gcc}"
HOSTCXX_BIN="${HOSTCXX:-/usr/bin/g++}"
[ -x "${HOSTCC_BIN}" ] && [ -x "${HOSTCXX_BIN}" ] || { echo "ERROR: runner host gcc/g++ missing" >&2; exit 1; }
MAKE_ARGS=(ARCH=arm64 "CROSS_COMPILE=${CROSS_COMPILE}" "HOSTCC=${HOSTCC_BIN}" "HOSTCXX=${HOSTCXX_BIN}" "CC=ccache ${CROSS_COMPILE}gcc")
make "${MAKE_ARGS[@]}" olddefconfig

grep -q '^CONFIG_RUST=y$' .config || { echo "ERROR: CONFIG_RUST=y not selected"; exit 1; }
grep -q '^CONFIG_ANDROID_BINDER_IPC_RUST=y$' .config || { echo "ERROR: CONFIG_ANDROID_BINDER_IPC_RUST=y not selected"; exit 1; }
if grep -q '^CONFIG_ANDROID_BINDER_IPC=y$' .config; then
  echo "ERROR: legacy C binder still enabled"; exit 1
fi
grep -q "^CONFIG_INITRAMFS_SOURCE=\"${BASE_CACHE_DIR}/initramfs.cpio.gz\"$" .config || {
  echo "ERROR: CONFIG_INITRAMFS_SOURCE mismatch:"; grep '^CONFIG_INITRAMFS_SOURCE=' .config; exit 1;
}

DTB_PREFIX="$(python3 -c 'import sys,xml.etree.ElementTree as ET; print(next(e.attrib.get("dtb_prefix","qcom") for e in ET.parse(sys.argv[1]).getroot().iter("SM8550")))' "${ROOT}/projects/ROCKNIX/config.xml")"
mapfile -t DTB_NAMES < <(python3 - "${ROOT}/projects/ROCKNIX/config.xml" <<'PYEOF'
import sys, xml.etree.ElementTree as ET
root = ET.parse(sys.argv[1]).getroot()
for el in root.iter("SM8550"):
    for f in el.iter("file"):
        print(f.text)
PYEOF
)
[ "${#DTB_NAMES[@]}" -gt 0 ] || { echo "ERROR: no SM8550 dtbs found in config.xml"; exit 1; }
DTB_TARGETS=()
for d in "${DTB_NAMES[@]}"; do DTB_TARGETS+=("${DTB_PREFIX}/${d}.dtb"); done

echo "==> Building Image, ${#DTB_TARGETS[@]} dtbs and modules (KVER=$(make -s "${MAKE_ARGS[@]}" kernelrelease))"
make "${MAKE_ARGS[@]}" DTC_FLAGS=-@ -j"$(nproc)" Image "${DTB_TARGETS[@]}" modules

KVER="$(make -s "${MAKE_ARGS[@]}" kernelrelease)"
[ "$(head -c 2 arch/arm64/boot/Image)" = "MZ" ] || { echo "ERROR: built Image is not a bare EFI MZ image"; exit 1; }

PKGROOT="${WORK_ROOT}/pkgroot"
rm -rf "${PKGROOT}"
make "${MAKE_ARGS[@]}" DEPMOD="$(command -v depmod)" \
  INSTALL_MOD_PATH="${PKGROOT}/usr/lib/kernel-overlays/base" modules_install

MOD_DIR="${PKGROOT}/usr/lib/kernel-overlays/base/lib/modules/${KVER}"
[ -d "${MOD_DIR}" ] || { echo "ERROR: modules dir missing: ${MOD_DIR}"; exit 1; }
rm -f "${MOD_DIR}/build" "${MOD_DIR}/source"
find "${MOD_DIR}" -name '*.ko' -print0 | xargs -0 -r "${CROSS_COMPILE}strip" \
  --strip-debug --keep-section=.BTF --keep-section=.BTF_ids

STAGE="${WORK_ROOT}/stage"
rm -rf "${STAGE}"
mkdir -p "${STAGE}/kernel-artifacts/dtbs"
cp arch/arm64/boot/Image "${STAGE}/kernel-artifacts/KERNEL"
cp System.map "${STAGE}/kernel-artifacts/System.map"
cp .config "${STAGE}/kernel-artifacts/kernel.config"
cp Module.symvers "${STAGE}/kernel-artifacts/Module.symvers"
for d in "${DTB_NAMES[@]}"; do
  cp "arch/arm64/boot/dts/${DTB_PREFIX}/${d}.dtb" "${STAGE}/kernel-artifacts/dtbs/"
done

tar --zstd -cf "${STAGE}/kernel-artifacts/modules.tar.zst" \
  -C "${PKGROOT}/usr/lib/kernel-overlays/base/lib/modules" "${KVER}"
cp "${BASE_CACHE_DIR}/firmware.tar.zst" "${STAGE}/kernel-artifacts/firmware.tar.zst"

mkdir -p "${OUT_DIR}"
ASSET_NAME="kernel-SM8550-${KVER}.tar.zst"
ASSET_PATH="${OUT_DIR}/${ASSET_NAME}"
rm -f "${ASSET_PATH}"
tar --zstd -cf "${ASSET_PATH}" -C "${STAGE}" kernel-artifacts

echo "==> Produced ${ASSET_PATH} ($(du -h "${ASSET_PATH}" | cut -f1))"
if [ -n "${GITHUB_OUTPUT:-}" ]; then
  {
    echo "asset_name=${ASSET_NAME}"
    echo "asset_path=${ASSET_PATH}"
    echo "kver=${KVER}"
  } >> "${GITHUB_OUTPUT}"
fi
