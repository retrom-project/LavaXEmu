#!/usr/bin/env bash
set -euo pipefail
test -f /source.tar && test -d /work && test -d /output
restore_host_ownership() {
  chown -R "${RETROM_HOST_UID:?}:${RETROM_HOST_GID:?}" /work /output /rust-cache 2>/dev/null || true
}
trap restore_host_ownership EXIT

export RUSTUP_HOME=/rust-cache/rustup
export CARGO_HOME=/rust-cache/cargo
export PATH="$CARGO_HOME/bin:$PATH"
export SOURCE_DATE_EPOCH=0
TOOLCHAIN="nightly-2026-09-10"

mkdir -p "$RUSTUP_HOME" "$CARGO_HOME" /work/core /work/retroarch /work/EmulatorJS/data/cores

if ! command -v rustup >/dev/null 2>&1; then
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --no-modify-path --profile minimal --default-toolchain "$TOOLCHAIN"
fi
rustup toolchain install "$TOOLCHAIN" --profile minimal --component rust-src --target wasm32-unknown-emscripten

tar -C /work/core -xf /source.tar
git -C /work/retroarch init -q
git -C /work/retroarch remote add origin https://github.com/EmulatorJS/RetroArch.git
git -C /work/retroarch fetch -q --depth 1 origin 6dd4353937ef48b6ec0bfbdbb15d1c5992d86927
git -C /work/retroarch checkout -q --detach FETCH_HEAD
install -m 0644 /work/retroarch/COPYING /output/retroarch-COPYING

cd /work/core
cargo "+$TOOLCHAIN" build -p lavaxemu-libretro \
  --target wasm32-unknown-emscripten --profile wasm-release \
  -Zbuild-std=std,panic_abort --locked

CORE_LIB="/work/core/target/wasm32-unknown-emscripten/wasm-release/liblavaxemu.a"
test -f "$CORE_LIB"
install -m 0644 "$CORE_LIB" /work/retroarch/emulatorjs/lavaxemu_libretro_emscripten.bc
install -m 0644 "$CORE_LIB" /work/retroarch/libretro_emscripten.a

emmake make -C /work/retroarch -f Makefile.emulatorjs \
  HAVE_CHD=1 HAVE_THREADS=0 PTHREAD_POOL_SIZE=0 ASYNC=1 HAVE_OPENGLES3=1 \
  STACK_SIZE=4194304 INITIAL_HEAP=134217728 TARGET=lavaxemu_libretro.js -j4

install -m 0644 /work/retroarch/lavaxemu_libretro.js /output/
install -m 0644 /work/retroarch/lavaxemu_libretro.wasm /output/
