#!/usr/bin/env bash
# build-concord.sh — cross-build concord (Rust Clash-compatible core) for aarch64 musl.
# Host: Linux or WSL2 on x86_64. No root needed.
# Usage: ./build-concord.sh [out-dir] [concord-ref]
set -euo pipefail

OUT_DIR=${1:-$PWD/out}
CONCORD_TAG=${2:-main}
WORK=${WORK:-$HOME/.cache/openwrt-concord}
mkdir -p "$OUT_DIR" "$WORK"

# ---- Rust (concord's rust-toolchain.toml pins 1.100.0) ----
export PATH="$HOME/.cargo/bin:$PATH"
if ! command -v rustup >/dev/null 2>&1; then
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs -o /tmp/rustup-init.sh
  sh /tmp/rustup-init.sh -y --default-toolchain stable --profile minimal
fi
rustup toolchain install 1.100.0 --profile minimal >/dev/null
rustup target add aarch64-unknown-linux-musl --toolchain 1.100.0 >/dev/null

# ---- musl-cross toolchain (cross-tools/musl-cross 20261001) ----
MUSL_SHA=7bf54ef24ecbca3f418e6b74ddc055e3a23b2cbf31ffc0b9a25775189df344ad
MUSL_DIR="$WORK/aarch64-unknown-linux-musl"
if [ ! -d "$MUSL_DIR" ]; then
  echo "== fetching musl-cross toolchain =="
  curl -fsSL -o "$WORK/musl-cross.tar.xz" \
    https://github.com/cross-tools/musl-cross/releases/download/20261001/aarch64-unknown-linux-musl.tar.xz
  echo "$MUSL_SHA  $WORK/musl-cross.tar.xz" | sha256sum -c -
  tar -xf "$WORK/musl-cross.tar.xz" -C "$WORK"
fi
export PATH="$MUSL_DIR/bin:$PATH"
export CC_aarch64_unknown_linux_musl=aarch64-unknown-linux-musl-gcc
export CXX_aarch64_unknown_linux_musl=aarch64-unknown-linux-musl-g++
export AR_aarch64_unknown_linux_musl=aarch64-unknown-linux-musl-ar
export CARGO_TARGET_AARCH64_UNKNOWN_LINUX_MUSL_LINKER=aarch64-unknown-linux-musl-gcc
export BINDGEN_EXTRA_CLANG_ARGS_aarch64_unknown_linux_musl="--sysroot=$MUSL_DIR/aarch64-unknown-linux-musl/sysroot"

# ---- libclang for bindgen (boring-sys); fall back to the PyPI wheel ----
if [ -z "${LIBCLANG_PATH:-}" ] && ! ldconfig -p 2>/dev/null | grep -q libclang; then
  if [ ! -f "$WORK/libclang/libclang.so" ]; then
    echo "== fetching libclang from PyPI wheel =="
    python3 - "$WORK/libclang" <<'PY'
import io, json, pathlib, sys, urllib.request, zipfile
dest = pathlib.Path(sys.argv[1]); dest.mkdir(parents=True, exist_ok=True)
j = json.load(urllib.request.urlopen("https://pypi.org/pypi/libclang/json"))
ver = j["info"]["version"]
cand = next(f for f in j["releases"][ver]
            if "manylinux" in f["filename"] and "x86_64" in f["filename"] and f["filename"].endswith(".whl"))
z = zipfile.ZipFile(io.BytesIO(urllib.request.urlopen(cand["url"]).read()))
for n in z.namelist():
    if n.endswith("libclang.so"):
        (dest / "libclang.so").write_bytes(z.read(n))
        print("libclang.so from", cand["filename"]); break
PY
  fi
  export LIBCLANG_PATH="$WORK/libclang"
fi

# ---- source ----
if [ ! -f "$WORK/concord/Cargo.toml" ]; then
  echo "== fetching concord source ($CONCORD_TAG) =="
  curl -fsSL -o "$WORK/concord.tar.gz" \
    "https://github.com/concord-net/concord/archive/refs/heads/$CONCORD_TAG.tar.gz"
  mkdir -p "$WORK/concord"
  tar -xzf "$WORK/concord.tar.gz" -C "$WORK/concord" --strip-components=1
fi
cd "$WORK/concord"

# ---- build ----
cargo build --release --locked -p concord-desktop --bin concord \
  --target aarch64-unknown-linux-musl --features jemalloc

cp target/aarch64-unknown-linux-musl/release/concord "$OUT_DIR/concord-aarch64"
xz -9 -T0 -c "$OUT_DIR/concord-aarch64" > "$OUT_DIR/concord-aarch64.xz"
( cd "$OUT_DIR" && sha256sum concord-aarch64 concord-aarch64.xz > SHA256SUMS )
ls -l "$OUT_DIR"
cat "$OUT_DIR/SHA256SUMS"
