#!/usr/bin/env bash
# T05/T16: build the exported tree (build/export) inside the Linux container
# and install build/out/<target>/libmecari_for_dart.so.
#
# Usage: build_linux.sh [linux-arm64 | linux-x64]    (no argument: both)
#
# linux-arm64 runs in the arm64 build of the upstream CI image; linux-x64
# runs its amd64 build via `docker run --platform linux/amd64` (Docker
# Desktop uses Rosetta/QEMU on Apple Silicon hosts — slower than native but
# needs no cross toolchain; the CMake tree is platform-independent).
#
# Toolchain: the container's LLVM 23 (clang, libc++ 22) that Bazel itself
# uses, with libc++/libc++abi linked statically (AGENTS.md: exported
# artifacts must not dynamically depend on the container's libc++). Only
# mecari_* symbols are exported (version script + hidden visibility).
#
# The CMake build dir is build/cmake-<target> (repo root). A convenience
# symlink under build/stage/mecari/build/ makes
#   native/scripts/bazel_sh.sh 'build/cmake-<target>/mecari_smoke ...'
# (whose cwd is the staged tree) resolve to the same directory.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
IMAGE_ARM64="mecari-for-dart-bazel:local"
IMAGE_AMD64="mecari-for-dart-bazel:local-amd64"
CACHE_VOL="mecari-for-dart-bazel-cache"

# MECARI_DOCKER_NO_NAMED_VOLUME=1 mounts build/bazel-cache (host directory)
# instead of the named volume, so CI can persist the cache (see bazel.sh).
# The CMake build itself does not use bazel, but the mount is kept identical
# to the other container runs for uniformity.
CACHE_MOUNT=(-v "$CACHE_VOL:/root/.cache/bazel")
if [ "${MECARI_DOCKER_NO_NAMED_VOLUME:-0}" = "1" ]; then
  mkdir -p "$ROOT/build/bazel-cache"
  CACHE_MOUNT=(-v "$ROOT/build/bazel-cache:/root/.cache/bazel")
fi

usage() {
  echo "usage: $0 [linux-arm64 | linux-x64]   (no argument: both)" >&2
  exit 1
}

TARGETS=()
if [ $# -eq 0 ]; then
  TARGETS=(linux-arm64 linux-x64)
elif [ $# -eq 1 ]; then
  case "$1" in
    linux-arm64|linux-x64) TARGETS=("$1") ;;
    *) usage ;;
  esac
else
  usage
fi

if [ ! -f "$ROOT/build/export/CMakeLists.txt" ]; then
  echo "build_linux.sh: $ROOT/build/export/CMakeLists.txt is missing;" \
       "run native/scripts/export.sh first" >&2
  exit 1
fi

for TARGET in "${TARGETS[@]}"; do
  case "$TARGET" in
    linux-arm64)
      TOOLS_ARCH=aarch64
      TRIPLE=aarch64-unknown-linux-gnu
      PLATFORM=linux/arm64
      IMAGE="$IMAGE_ARM64"
      ;;
    linux-x64)
      TOOLS_ARCH=x86_64
      TRIPLE=x86_64-unknown-linux-gnu
      PLATFORM=linux/amd64
      IMAGE="$IMAGE_AMD64"
      ;;
  esac

  "$ROOT/native/scripts/fetch_tools.sh" "$TOOLS_ARCH"

  if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
    docker build --platform "$PLATFORM" -t "$IMAGE" "$ROOT/native/docker"
  fi

  docker run --rm \
    --platform "$PLATFORM" \
    -v "$ROOT:/work" \
    "${CACHE_MOUNT[@]}" \
    -w /work \
    -e USE_BAZEL_VERSION=9.x \
    -e MECARI_TOOLS_ARCH="$TOOLS_ARCH" \
    -e MECARI_TRIPLE="$TRIPLE" \
    -e MECARI_TARGET="$TARGET" \
    "$IMAGE" \
    bash -c '
      set -euo pipefail
      export PATH=/work/.cache/tools/cmake-3.31.6-linux-$MECARI_TOOLS_ARCH/bin:/work/.cache/tools/ninja-1.12.1-linux-$MECARI_TOOLS_ARCH:$PATH
      T=/opt/llvm/lib/$MECARI_TRIPLE
      # Per-function/-data sections (the exported flags carry none) so that
      # lld --gc-sections can drop unreferenced code, same dead-code policy
      # as build_android.sh / build_windows.sh (the NDK adds these by
      # default, which is why those .so files are far smaller).
      SF="-ffunction-sections -fdata-sections"
      # The exported per-source flags carry no toolchain includes (they are
      # host-specific); re-add this container libc++ 22 for both compile and
      # link, statically for the C++ runtime. The driver default
      # --rtlib=libgcc would add a dynamic NEEDED on libgcc_s.so.1 (the
      # _Unwind_* API from the marisa -fexceptions code plus __int128 /
      # soft-fp builtins such as __udivti3); --rtlib=compiler-rt resolves
      # the builtins from the clang static libclang_rt.builtins.a, and
      # --unwindlib=none plus the toolchain static libunwind.a resolve the
      # unwinder, so DT_NEEDED stays within the glibc family (libc/libm).
      # --gc-sections/-icf=all: the exported mecari_* symbols are dynamic
      # symbols and therefore GC roots; the version script output is
      # unaffected.
      CF="$SF -nostdinc++ -isystem/opt/llvm/include/c++/v1 -isystem/opt/llvm/include/$MECARI_TRIPLE/c++/v1"
      LF="-fuse-ld=lld -stdlib=libc++ -static-libstdc++ --rtlib=compiler-rt --unwindlib=none -Wl,--gc-sections -Wl,--icf=all -L$T $T/libc++abi.a $T/libunwind.a"
      cmake -S /work/build/export -B /work/build/cmake-$MECARI_TARGET -G Ninja \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_C_COMPILER=/opt/llvm/bin/clang \
        -DCMAKE_CXX_COMPILER=/opt/llvm/bin/clang++ \
        -DCMAKE_C_FLAGS="$SF" \
        -DCMAKE_CXX_FLAGS="$CF" \
        -DCMAKE_SHARED_LINKER_FLAGS="$LF" \
        -DCMAKE_EXE_LINKER_FLAGS="$LF"
      cmake --build /work/build/cmake-$MECARI_TARGET --parallel 8
      mkdir -p /work/build/out/$MECARI_TARGET
      cp /work/build/cmake-$MECARI_TARGET/libmecari_for_dart.so /work/build/out/$MECARI_TARGET/
      # Strip the installed artifact (mecari_smoke stays unstripped in the
      # build dir, as on Android/Windows). The docker_toolchain LLVM ships
      # no llvm-strip; binutils strip --strip-unneeded is equivalent here
      # (drops .symtab/debug, keeps .dynsym - verified by nm -D after).
      strip --strip-unneeded /work/build/out/$MECARI_TARGET/libmecari_for_dart.so
    '

  # Convenience paths from the staged-tree cwd used by native/scripts/bazel_sh.sh
  # (its cwd is /work/build/stage/mecari, while the build outputs live under the
  # repo-root build/): build/cmake-<target> and build/out resolve from there.
  mkdir -p "$ROOT/build/stage/mecari/build"
  ln -sfn "../../../cmake-$TARGET" "$ROOT/build/stage/mecari/build/cmake-$TARGET"
  ln -sfn ../../../out "$ROOT/build/stage/mecari/build/out"

  echo "build_linux.sh: $ROOT/build/out/$TARGET/libmecari_for_dart.so"
done
