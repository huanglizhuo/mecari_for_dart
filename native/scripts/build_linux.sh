#!/usr/bin/env bash
# T05: build the exported tree (build/export) inside the Linux container
# and install build/out/linux-arm64/libmecari_for_dart.so.
#
# Toolchain: the container's LLVM 23 (clang, libc++ 22) that Bazel itself
# uses, with libc++/libc++abi linked statically (AGENTS.md: exported
# artifacts must not dynamically depend on the container's libc++). Only
# mecari_* symbols are exported (version script + hidden visibility).
#
# The CMake build dir is build/cmake-linux-arm64 (repo root). A convenience
# symlink under build/stage/mecari/build/ makes
#   native/scripts/bazel_sh.sh 'build/cmake-linux-arm64/mecari_smoke ...'
# (whose cwd is the staged tree) resolve to the same directory.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
IMAGE="mecari-for-dart-bazel:local"
CACHE_VOL="mecari-for-dart-bazel-cache"
OUT_REL="build/out/linux-arm64/libmecari_for_dart.so"

if [ ! -f "$ROOT/build/export/CMakeLists.txt" ]; then
  echo "build_linux.sh: $ROOT/build/export/CMakeLists.txt is missing;" \
       "run native/scripts/export.sh first" >&2
  exit 1
fi

"$ROOT/native/scripts/fetch_tools.sh"

if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
  docker build -t "$IMAGE" "$ROOT/native/docker"
fi

docker run --rm \
  -v "$ROOT:/work" \
  -v "$CACHE_VOL:/root/.cache/bazel" \
  -w /work \
  -e USE_BAZEL_VERSION=9.x \
  "$IMAGE" \
  bash -c '
    set -euo pipefail
    export PATH=/work/.cache/tools/cmake-3.31.6-linux-aarch64/bin:/work/.cache/tools/ninja-1.12.1-linux-aarch64:$PATH
    T=/opt/llvm/lib/aarch64-unknown-linux-gnu
    # The exported per-source flags carry no toolchain includes (they are
    # host-specific); re-add this container libc++ 22 for both compile and
    # link, statically for the C++ runtime.
    CF="-nostdinc++ -isystem/opt/llvm/include/c++/v1 -isystem/opt/llvm/include/aarch64-unknown-linux-gnu/c++/v1"
    LF="-fuse-ld=lld -stdlib=libc++ -static-libstdc++ -L$T $T/libc++abi.a"
    cmake -S /work/build/export -B /work/build/cmake-linux-arm64 -G Ninja \
      -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_C_COMPILER=/opt/llvm/bin/clang \
      -DCMAKE_CXX_COMPILER=/opt/llvm/bin/clang++ \
      -DCMAKE_CXX_FLAGS="$CF" \
      -DCMAKE_SHARED_LINKER_FLAGS="$LF" \
      -DCMAKE_EXE_LINKER_FLAGS="$LF"
    cmake --build /work/build/cmake-linux-arm64 --parallel 8
    mkdir -p /work/build/out/linux-arm64
    cp /work/build/cmake-linux-arm64/libmecari_for_dart.so /work/'"$OUT_REL"'
  '

# Convenience paths from the staged-tree cwd used by native/scripts/bazel_sh.sh
# (its cwd is /work/build/stage/mecari, while the build outputs live under the
# repo-root build/): build/cmake-linux-arm64 and build/out resolve from there.
mkdir -p "$ROOT/build/stage/mecari/build"
ln -sfn ../../../cmake-linux-arm64 "$ROOT/build/stage/mecari/build/cmake-linux-arm64"
ln -sfn ../../../out "$ROOT/build/stage/mecari/build/out"

echo "build_linux.sh: $ROOT/$OUT_REL"
