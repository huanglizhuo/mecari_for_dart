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
#   NDK               NDK root (default: 28.2.13676358 under ~/Library/Android/sdk)
#   ANDROID_PLATFORM  minSdk (default: android-24; see AGENTS.md min-OS rule)
#   MECARI_BUILD_JOBS ninja parallelism (default: 8)

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
NDK="${NDK:-$HOME/Library/Android/sdk/ndk/28.2.13676358}"
PLATFORM="${ANDROID_PLATFORM:-android-24}"
JOBS="${MECARI_BUILD_JOBS:-8}"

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

# 16 KB page alignment (Android 15+), dead-section GC, static-archive symbol
# hiding (libc++/libc++abi from ANDROID_STL=c++_static stay local), version
# script: only mecari_* is exported.
LINK_COMMON="-Wl,-z,max-page-size=16384 -Wl,--gc-sections -Wl,--exclude-libs,ALL"
SHARED_LF="$LINK_COMMON -Wl,--version-script=$ROOT/build/export/mecari_exports.map"

cmake -S "$ROOT/build/export" -B "$BUILD_DIR" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" \
  -DANDROID_ABI="$ABI" \
  -DANDROID_PLATFORM="$PLATFORM" \
  -DANDROID_STL=c++_static \
  -DCMAKE_SHARED_LINKER_FLAGS="$SHARED_LF" \
  -DCMAKE_EXE_LINKER_FLAGS="$LINK_COMMON"

cmake --build "$BUILD_DIR" --parallel "$JOBS"

mkdir -p "$OUT_DIR"
cp "$BUILD_DIR/libmecari_for_dart.so" "$OUT_DIR/libmecari_for_dart.so"
"$NDK_BIN/llvm-strip" --strip-unneeded "$OUT_DIR/libmecari_for_dart.so"

echo "build_android.sh: $OUT_DIR/libmecari_for_dart.so"
echo "build_android.sh: $BUILD_DIR/mecari_smoke (unstripped, for adb push)"
