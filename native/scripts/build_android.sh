#!/usr/bin/env bash
# T08: build the exported tree (build/export) for Android with the NDK
# toolchain and install build/out/<target>/libmecari_for_dart.so (stripped)
# plus build/cmake-<target>/mecari_smoke (unstripped, for adb push).
#
# Path A (chosen, see docs/tasks/reports/T08.md): NDK r28.2 directly --
# clang 19 + libc++ 19. gloop's "requires libc++ 22" policy #error is disabled
# on Android by native/patches/gloop_portable.patch, and no libc++-22-only API
# is actually used by this closure. The only two glibc-vs-bionic issues were
# fixed with small export patches (native/patches/export/*.patch, <= 50 lines
# total), so path B (self-built LLVM 22 libc++, statically linked) was never
# needed.
#
# Usage: native/scripts/build_android.sh <android-arm64|android-x64>
# Env overrides:
#   NDK               NDK root (default: MECARI_NDK_VERSION from
#                     native/toolchains.env — 28.2.13676358 — under
#                     ~/Library/Android/sdk/ndk/)
#   ANDROID_PLATFORM  minSdk (default: android-24; see AGENTS.md min-OS rule)
#   MECARI_BUILD_JOBS ninja parallelism (default: the machine's core count)
#   MECARI_CCACHE=1   compile through ccache (CCACHE_DIR=.cache/ccache/
#                     <target>; unset = exactly the old behavior)

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# T23: the NDK version pin lives in native/toolchains.env (the old value
# stays as the fallback so the script works without the file).
if [ -f "$ROOT/native/toolchains.env" ]; then . "$ROOT/native/toolchains.env"; fi
NDK="${NDK:-$HOME/Library/Android/sdk/ndk/${MECARI_NDK_VERSION:-28.2.13676358}}"
PLATFORM="${ANDROID_PLATFORM:-android-24}"

usage() {
  echo "usage: $0 <android-arm64|android-x64>" >&2
  exit 2
}

[ $# -eq 1 ] || usage
TARGET="$1"
case "$TARGET" in
  android-arm64) ABI="arm64-v8a" ;;
  android-x64) ABI="x86_64" ;;
  *) usage ;;
esac

if [ ! -f "$ROOT/build/export/CMakeLists.txt" ]; then
  echo "build_android.sh: $ROOT/build/export/CMakeLists.txt is missing;" \
       "run native/scripts/export.sh first" >&2
  exit 1
fi
if [ ! -d "$NDK" ]; then
  echo "build_android.sh: NDK not found at $NDK (set NDK=<path>)" >&2
  exit 1
fi

# The NDK ships macOS toolchain binaries as darwin-x86_64 (Rosetta) even on
# Apple Silicon hosts; auto-detect the one prebuilt dir that exists.
NDK_PREBUILT="$(ls "$NDK/toolchains/llvm/prebuilt" | head -1)"
NDK_BIN="$NDK/toolchains/llvm/prebuilt/$NDK_PREBUILT/bin"

BUILD_DIR="$ROOT/build/cmake-$TARGET"
OUT_DIR="$ROOT/build/out/$TARGET"

# ThinLTO, 16 KB page alignment (Android 15+), dead-section GC, static-archive symbol
# hiding (libc++/libc++abi from ANDROID_STL=c++_static stay local), version
# script: only mecari_* is exported.
LTO_FLAG="-flto=thin"
LINK_COMMON="$LTO_FLAG -Wl,-z,max-page-size=16384 -Wl,--gc-sections -Wl,--exclude-libs,ALL"
SHARED_LF="$LINK_COMMON -Wl,--icf=all -Wl,--version-script=$ROOT/build/export/mecari_exports.map"

# Default parallelism: the machine's core count (nproc on the Linux CI
# runners, sysctl on macOS hosts).
if command -v nproc >/dev/null 2>&1; then
  DEFAULT_JOBS="$(nproc)"
else
  DEFAULT_JOBS="$(sysctl -n hw.ncpu)"
fi
JOBS="${MECARI_BUILD_JOBS:-$DEFAULT_JOBS}"

# T23: ccache launcher (see build_apple.sh for the env settings rationale).
CCACHE_ARGS=""
if [ "${MECARI_CCACHE:-0}" = "1" ]; then
  command -v ccache >/dev/null 2>&1 || {
    echo "build_android.sh: MECARI_CCACHE=1 but ccache is not on PATH" >&2
    exit 1
  }
  export CCACHE_DIR="$ROOT/.cache/ccache/$TARGET"
  export CCACHE_BASEDIR="$ROOT"
  export CCACHE_NOHASHDIR=true
  export CCACHE_COMPILERCHECK=content
  export CCACHE_MAXSIZE=400M
  CCACHE_ARGS="-DCMAKE_C_COMPILER_LAUNCHER=ccache -DCMAKE_CXX_COMPILER_LAUNCHER=ccache"
  echo "--- ccache stats (before) ---"
  ccache -s
fi

# shellcheck disable=SC2086 # CCACHE_ARGS is deliberately word-split
cmake -S "$ROOT/build/export" -B "$BUILD_DIR" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" \
  -DANDROID_ABI="$ABI" \
  -DANDROID_PLATFORM="$PLATFORM" \
  -DANDROID_STL=c++_static \
  -DCMAKE_C_FLAGS="$LTO_FLAG" \
  -DCMAKE_CXX_FLAGS="$LTO_FLAG" \
  -DCMAKE_SHARED_LINKER_FLAGS="$SHARED_LF" \
  -DCMAKE_EXE_LINKER_FLAGS="$LINK_COMMON" \
  $CCACHE_ARGS

cmake --build "$BUILD_DIR" --parallel "$JOBS"

mkdir -p "$OUT_DIR"
cp "$BUILD_DIR/libmecari_for_dart.so" "$OUT_DIR/libmecari_for_dart.so"
"$NDK_BIN/llvm-strip" --strip-unneeded "$OUT_DIR/libmecari_for_dart.so"

if [ "${MECARI_CCACHE:-0}" = "1" ]; then
  echo "--- ccache stats (after) ---"
  ccache -s
fi

echo "build_android.sh: $OUT_DIR/libmecari_for_dart.so"
echo "build_android.sh: $BUILD_DIR/mecari_smoke (unstripped, for adb push)"
