#!/usr/bin/env bash
# T16: run the Dart package tests inside the Linux container against the
# locally built build/out/<target>/libmecari_for_dart.so, proving that the
# build hook's local_build_dir branch works on Linux (the same code path a
# package user on Linux hits).
#
# Usage: test_linux.sh <linux-arm64 | linux-x64> [--smoke-only]
#   --smoke-only: run only the C smoke + test/ffi_smoke_test.dart. x64 runs
#   under Rosetta/QEMU emulation and can be slow; the task file allows the
#   reduced set there if the full run is too slow.
#
# The C smoke test (build/cmake-<target>/mecari_smoke, from build_linux.sh)
# runs first, then the Dart suite.
#
# The repo is mounted read-only and the package subset is copied to
# /tmp/work inside the container, so the host .dart_tool/ (macOS paths) and
# pubspec.lock stay untouched; the pub cache is container-local
# (/root/.pub-cache). Models are read from .cache/models, same as on macOS.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
IMAGE_ARM64="mecari-for-dart-bazel:local"
IMAGE_AMD64="mecari-for-dart-bazel:local-amd64"

usage() {
  echo "usage: $0 <linux-arm64 | linux-x64> [--smoke-only]" >&2
  exit 1
}

TARGET="${1:-}"
SMOKE_ONLY="${2:-}"
case "$TARGET" in
  linux-arm64)
    TOOLS_ARCH=aarch64
    SDK_ARCH=arm64
    PLATFORM=linux/arm64
    IMAGE="$IMAGE_ARM64"
    ;;
  linux-x64)
    TOOLS_ARCH=x86_64
    SDK_ARCH=x64
    PLATFORM=linux/amd64
    IMAGE="$IMAGE_AMD64"
    ;;
  *) usage ;;
esac
case "$SMOKE_ONLY" in "" | --smoke-only) ;; *) usage ;; esac

LIB="$ROOT/build/out/$TARGET/libmecari_for_dart.so"
if [ ! -f "$LIB" ]; then
  echo "test_linux.sh: $LIB is missing; run native/scripts/build_linux.sh $TARGET first" >&2
  exit 1
fi

"$ROOT/native/scripts/fetch_tools.sh" "$TOOLS_ARCH"

# T23: the upstream image pin lives in native/toolchains.env; pass it to
# the image build when present (the Dockerfile ARG has the same fallback).
if [ -f "$ROOT/native/toolchains.env" ]; then . "$ROOT/native/toolchains.env"; fi
image_build_arg=""
if [ -n "${MECARI_UPSTREAM_IMAGE:-}" ]; then
  image_build_arg="--build-arg MECARI_UPSTREAM_IMAGE=$MECARI_UPSTREAM_IMAGE"
fi

if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
  # shellcheck disable=SC2086 # image_build_arg is deliberately word-split
  docker build --platform "$PLATFORM" $image_build_arg -t "$IMAGE" "$ROOT/native/docker"
fi

TEST_ARGS=""
if [ "$SMOKE_ONLY" = "--smoke-only" ]; then
  TEST_ARGS="test/ffi_smoke_test.dart"
fi

docker run --rm \
  --platform "$PLATFORM" \
  -v "$ROOT:/work:ro" \
  -e MECARI_SDK_ARCH="$SDK_ARCH" \
  -e MECARI_TARGET="$TARGET" \
  -e MECARI_TEST_ARGS="$TEST_ARGS" \
  "$IMAGE" \
  bash -c '
    set -euo pipefail
    # C smoke first (T16 acceptance flow): the build-tree mecari_smoke
    # loads the freshly built library (CMake build-tree rpath) and checks
    # the golden expectations against .cache/models.
    smoke=/work/build/cmake-$MECARI_TARGET/mecari_smoke
    if [ ! -x "$smoke" ]; then
      echo "test_linux.sh: $smoke not found; run native/scripts/build_linux.sh $MECARI_TARGET first" >&2
      exit 1
    fi
    "$smoke" /work/.cache/models
    # T23: the Dart SDK path follows native/toolchains.env (mounted at
    # /work) so the version pin lives in one place.
    if [ -f /work/native/toolchains.env ]; then . /work/native/toolchains.env; fi
    export PATH="/work/.cache/tools/dart-sdk-${MECARI_DART_SDK:-3.13.7}-linux-$MECARI_SDK_ARCH/bin:$PATH"
    # Copy the package subset (the /work mount is read-only, so the host
    # .dart_tool/ and pubspec.lock are never touched; the pub cache lives
    # in the container at /root/.pub-cache). tool/ holds libraries that
    # test/update_native_hashes_test.dart imports.
    mkdir -p /tmp/work/build/out /tmp/work/.cache
    cp -a /work/pubspec.yaml /work/analysis_options.yaml /work/dart_test.yaml /work/lib /work/test /work/hook /work/tool /tmp/work/
    cp -a /work/build/out/$MECARI_TARGET /tmp/work/build/out/
    cp -a /work/.cache/models /tmp/work/.cache/
    cd /tmp/work
    dart pub get
    dart test $MECARI_TEST_ARGS
  '
