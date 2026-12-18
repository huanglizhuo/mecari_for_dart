#!/usr/bin/env bash
# T17: cross-compile the exported tree (build/export) for Windows x64 with
# llvm-mingw (LLVM >= 22, UCRT variant, fetched by fetch_llvm_mingw.sh into
# .cache/toolchains/) on a macOS or Linux host, and install
# build/out/windows-x64/libmecari_for_dart.dll (stripped) plus
# build/cmake-windows-x64/mecari_smoke.exe (linked against the DLL).
#
# Runtime: libc++/libc++abi/libunwind and winpthreads are linked statically
# (-static); the DLL only imports Windows system DLLs (KERNEL32, UCRT via
# api-ms-win-crt-* API sets). Exports: only mecari_* (MECARI_API dllexport
# in mecari_c_api.h + -fvisibility=hidden + -Wl,--exclude-all-symbols,
# verified with llvm-objdump -p).
#
# Usage: native/scripts/build_windows.sh
# Env overrides:
#   MECARI_BUILD_JOBS ninja parallelism (default: the machine's core count)
#   MECARI_CCACHE=1   compile through ccache (CCACHE_DIR=.cache/ccache/
#                     windows-x64; unset = exactly the old behavior)

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TRIPLE="x86_64-w64-mingw32"
TARGET="windows-x64"
EXPORT="$ROOT/build/export"

if [ ! -f "$EXPORT/CMakeLists.txt" ]; then
  echo "build_windows.sh: $EXPORT/CMakeLists.txt is missing;" \
       "run native/scripts/export.sh first" >&2
  exit 1
fi

# Locate the pinned llvm-mingw toolchain (fetch it if missing). The directory
# name differs per host (macos-universal / ubuntu-*); any of them produces the
# same Windows binaries.
TC=""
for d in "$ROOT"/.cache/toolchains/llvm-mingw-*-ucrt-*; do
  if [ -x "$d/bin/$TRIPLE-clang" ]; then TC="$d"; break; fi
done
if [ -z "$TC" ]; then
  echo "build_windows.sh: llvm-mingw toolchain not found in .cache/toolchains;" \
       "fetching (see native/scripts/fetch_llvm_mingw.sh)" >&2
  "$ROOT/native/scripts/fetch_llvm_mingw.sh" >&2
  for d in "$ROOT"/.cache/toolchains/llvm-mingw-*-ucrt-*; do
    if [ -x "$d/bin/$TRIPLE-clang" ]; then TC="$d"; break; fi
  done
fi
if [ -z "$TC" ] || [ ! -x "$TC/bin/$TRIPLE-clang" ]; then
  echo "build_windows.sh: llvm-mingw toolchain unavailable" >&2
  exit 1
fi
TC_BIN="$TC/bin"

BUILD_DIR="$ROOT/build/cmake-$TARGET"
OUT_DIR="$ROOT/build/out/$TARGET"

# Per-function/-data sections so lld's --gc-sections (/OPT:REF) can discard
# unreferenced functions individually (clang COFF only gives separate COMDAT
# sections to inline/template functions otherwise). The NDK toolchain does
# the same for Android, which is why the .so is much smaller without it.
FUNC_SECTIONS="-flto=thin -ffunction-sections -fdata-sections"

# Static runtime + export control for the DLL (see header comment). The smoke
# exe links directly against the DLL (lld supports PE direct-dll linking).
# --allow-multiple-definition: the closure compiles both abseil's
# absl/status/status_builder.cc and gloop's internal replacement
# (gloop/util/status/status_builder.cc, same absl:: symbols). With
# -fvisibility=hidden these duplicates link fine on ELF/Mach-O (hidden
# symbols), but COFF rejects them; the flag restores the same
# first-definition-wins resolution (gloop's is first in link order).
# --gc-sections/--icf-all (lld MinGW emulation of /OPT:REF,/OPT:ICF): lld's
# GNU-mode default keeps every section, which left several MB of
# unreferenced code in the DLL; the dllexport'd mecari_* symbols are GC
# roots, so the export table is unaffected. Same dead-code policy as
# build_android.sh.
SHARED_LF="-flto=thin -static -Wl,--exclude-all-symbols -Wl,--allow-multiple-definition -Wl,--gc-sections -Wl,--icf=all"
# The smoke exe needs winpthreads statically: mingw maps clock_gettime()
# (used by mecari_smoke.c) to libwinpthread's clock_gettime64.
EXE_LF="-flto=thin -static -lwinpthread -Wl,--gc-sections"

# Default parallelism: the machine's core count (nproc on the Linux CI
# runners, sysctl on macOS hosts).
if command -v nproc >/dev/null 2>&1; then
  DEFAULT_JOBS="$(nproc)"
else
  DEFAULT_JOBS="$(sysctl -n hw.ncpu)"
fi
JOBS="${MECARI_BUILD_JOBS:-$DEFAULT_JOBS}"

# T23: ccache launcher (see build_apple.sh for the env settings rationale;
# CCACHE_COMPILERCHECK=content also survives the .cache/toolchains path).
CCACHE_ARGS=""
if [ "${MECARI_CCACHE:-0}" = "1" ]; then
  command -v ccache >/dev/null 2>&1 || {
    echo "build_windows.sh: MECARI_CCACHE=1 but ccache is not on PATH" >&2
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
cmake -S "$EXPORT" -B "$BUILD_DIR" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_SYSTEM_NAME=Windows \
  -DCMAKE_SYSTEM_PROCESSOR=AMD64 \
  -DCMAKE_C_COMPILER="$TC_BIN/$TRIPLE-clang" \
  -DCMAKE_CXX_COMPILER="$TC_BIN/$TRIPLE-clang++" \
  -DCMAKE_AR="$TC_BIN/$TRIPLE-llvm-ar" \
  -DCMAKE_RANLIB="$TC_BIN/$TRIPLE-llvm-ranlib" \
  -DCMAKE_C_FLAGS="$FUNC_SECTIONS" \
  -DCMAKE_CXX_FLAGS="$FUNC_SECTIONS" \
  -DCMAKE_SHARED_LINKER_FLAGS="$SHARED_LF" \
  -DCMAKE_EXE_LINKER_FLAGS="$EXE_LF" \
  $CCACHE_ARGS

cmake --build "$BUILD_DIR" --parallel "$JOBS"

mkdir -p "$OUT_DIR"
cp "$BUILD_DIR/libmecari_for_dart.dll" "$OUT_DIR/libmecari_for_dart.dll"
# Plain llvm-strip (= --strip-all): on COFF, --strip-unneeded leaves the
# dead symbol/string bytes in the file (~2.5 MB here); --strip-all truncates.
"$TC_BIN/llvm-strip" "$OUT_DIR/libmecari_for_dart.dll"

if [ "${MECARI_CCACHE:-0}" = "1" ]; then
  echo "--- ccache stats (after) ---"
  ccache -s
fi

echo "build_windows.sh: $OUT_DIR/libmecari_for_dart.dll"
echo "build_windows.sh: $BUILD_DIR/mecari_smoke.exe (linked against the DLL)"
