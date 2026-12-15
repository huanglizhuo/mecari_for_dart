#!/usr/bin/env bash
# T06: build the exported tree (build/export) with Xcode's clang for Apple
# targets and install build/out/<target>/libmecari_for_dart.dylib.
#
# Targets (AGENTS.md artifact layout):
#   macos-arm64 macos-x64               (implemented + verified in T06)
#   ios-arm64 ios-sim-arm64 ios-sim-x64 (implemented + verified in T07)
#
# Requires Xcode >= 27 (libc++ 22, AGENTS.md). CMake + Ninja, Release.
# Apple links the system libc++ (/usr/lib/libc++.1.dylib) dynamically and
# exports only _mecari_*: compile-time hidden visibility plus the linker's
# -exported_symbols_list and -dead_strip. Install name @rpath/libmecari_...dylib
# so the consumer (Dart FFI / smoke test) resolves it via its own rpath.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
EXPORT="$ROOT/build/export"

usage() {
  echo "usage: $0 <target>" >&2
  echo "  target: macos-arm64 macos-x64 ios-arm64 ios-sim-arm64 ios-sim-x64" >&2
}

if [ $# -ne 1 ]; then
  usage
  exit 2
fi

# Xcode >= 27 = libc++ 22 (gloop policy / AGENTS.md). The version check is
# the policy gate; real gaps are actual libc++ symbols used.
XCODE_MAJOR="$(xcodebuild -version 2>/dev/null | sed -n '1s/^Xcode \([0-9][0-9]*\).*/\1/p')"
if [ -z "$XCODE_MAJOR" ] || [ "$XCODE_MAJOR" -lt 27 ]; then
  echo "build_apple.sh: Xcode >= 27 required (libc++ 22, see AGENTS.md);" \
       "found: $(xcodebuild -version 2>/dev/null | head -1 || echo 'no Xcode')" >&2
  exit 1
fi

# system/sysroot are empty for macOS (host platform, default SDK); iOS
# targets select the SDK via CMAKE_SYSTEM_NAME/CMAKE_OSX_SYSROOT and use the
# AGENTS.md default minimum iOS 15.0 (T07 verified: no raise needed).
SYSTEM=""
SYSROOT=""
case "$1" in
  macos-arm64)   ARCH=arm64;  DEPLOYMENT_TARGET=12.0 ;;
  macos-x64)     ARCH=x86_64; DEPLOYMENT_TARGET=12.0 ;;
  ios-arm64)     ARCH=arm64;  SYSTEM="iOS"; SYSROOT="iphoneos";        DEPLOYMENT_TARGET=15.0 ;;
  ios-sim-arm64) ARCH=arm64;  SYSTEM="iOS"; SYSROOT="iphonesimulator"; DEPLOYMENT_TARGET=15.0 ;;
  ios-sim-x64)   ARCH=x86_64; SYSTEM="iOS"; SYSROOT="iphonesimulator"; DEPLOYMENT_TARGET=15.0 ;;
  *)
    usage
    exit 2
    ;;
esac
TARGET="$1"

if [ ! -f "$EXPORT/CMakeLists.txt" ]; then
  echo "build_apple.sh: $EXPORT/CMakeLists.txt is missing;" \
       "run native/scripts/export.sh first" >&2
  exit 1
fi

BUILD_DIR="$ROOT/build/cmake-$TARGET"
OUT="$ROOT/build/out/$TARGET/libmecari_for_dart.dylib"

# Only the mecari_* C ABI leaves the dylib (C ABI in
# native/include/mecari_c_api.h; hidden visibility keeps the rest local).
EXPORTS="$BUILD_DIR/mecari.exports"
mkdir -p "$BUILD_DIR" "$ROOT/build/out/$TARGET"
printf '_mecari_*\n' > "$EXPORTS"

# Extra -D args for iOS targets; word-split on purpose (no spaces in values).
# CMAKE_SYSTEM_NAME=iOS defaults executables to MACOSX_BUNDLE (.app wrappers);
# mecari_smoke is a plain CLI, so keep the plain binary at the path the
# acceptance commands and `simctl spawn` expect.
EXTRA_ARGS=""
if [ -n "$SYSTEM" ]; then
  EXTRA_ARGS="-DCMAKE_SYSTEM_NAME=$SYSTEM -DCMAKE_OSX_SYSROOT=$SYSROOT -DCMAKE_MACOSX_BUNDLE=OFF"
fi

# Linker flags for the dylib: dead-strip anything unreachable from the
# exported API, pin the exported symbol list, @rpath install name.
SHARED_LF="-Wl,-dead_strip -Wl,-exported_symbols_list,$EXPORTS -Wl,-install_name,@rpath/libmecari_for_dart.dylib"
EXE_LF="-Wl,-dead_strip"

START="$(date +%s)"
# shellcheck disable=SC2086 # EXTRA_ARGS is deliberately word-split
cmake -S "$EXPORT" -B "$BUILD_DIR" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_C_COMPILER=/usr/bin/clang \
  -DCMAKE_CXX_COMPILER=/usr/bin/clang++ \
  -DCMAKE_OSX_ARCHITECTURES="$ARCH" \
  -DCMAKE_OSX_DEPLOYMENT_TARGET="$DEPLOYMENT_TARGET" \
  $EXTRA_ARGS \
  -DCMAKE_SHARED_LINKER_FLAGS="$SHARED_LF" \
  -DCMAKE_EXE_LINKER_FLAGS="$EXE_LF"

cmake --build "$BUILD_DIR" --parallel 8

cp "$BUILD_DIR/libmecari_for_dart.dylib" "$OUT"
strip -x "$OUT"

echo "build_apple.sh: $OUT ($(wc -c < "$OUT" | tr -d ' ') bytes, $(( $(date +%s) - START ))s)"
