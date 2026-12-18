#!/usr/bin/env bash
# T02: run bazel inside the Docker build environment.
#
# Usage: native/scripts/bazel.sh <bazel args...>
#
# Repo root is mounted at /work so .cache/models is reachable too; the bazel
# disk cache lives in the named volume mecari-for-dart-bazel-cache; the
# workspace is the staged tree build/stage/mecari (see stage.sh).
# --jobs is capped at 8 unless the caller passes one (Docker VM has 8 GB RAM).
#
# Bazel must run on the Docker volume (a real Linux filesystem): its
# processwrapper sandbox fails on macOS Docker bind mounts, which route
# through the FUSE file-sharing layer. CI persists the volume contents via
# native/scripts/bazel_cache.sh (volume <-> build/bazel-cache shuttle), not
# by bind-mounting a host directory here.
#
# MECARI_BAZEL_CACHE_VOLUME overrides the volume name (isolated test/CI
# simulations; default matches the local development volume).

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
IMAGE="mecari-for-dart-bazel:local"
CACHE_VOL="${MECARI_BAZEL_CACHE_VOLUME:-mecari-for-dart-bazel-cache}"
STAGE_DIR="/work/build/stage/mecari"

# T23: the upstream image pin lives in native/toolchains.env; pass it to
# the image build when present (the Dockerfile ARG has the same fallback).
if [ -f "$ROOT/native/toolchains.env" ]; then . "$ROOT/native/toolchains.env"; fi
image_build_arg=""
if [ -n "${MECARI_UPSTREAM_IMAGE:-}" ]; then
  image_build_arg="--build-arg MECARI_UPSTREAM_IMAGE=$MECARI_UPSTREAM_IMAGE"
fi

if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
  # shellcheck disable=SC2086 # image_build_arg is deliberately word-split
  docker build $image_build_arg -t "$IMAGE" "$ROOT/native/docker"
fi

# Default --jobs (must not exceed 8) unless the caller already set one.
# Our C ABI builds compile visualization generation out of the upstream core;
# upstream web-demo builds that do not set this define retain their behavior.
case "${1:-}" in
  build|test|aquery)
    set -- "$@" --define=mecari_web_demo_no_visualizations=true \
      --copt=-DMECARI_EMBED_WASM_ICU_DATA=1
    ;;
esac

have_jobs=0
for arg in "$@"; do
  case "$arg" in
    -j*|--jobs*) have_jobs=1 ;;
  esac
done

set -- bazel "$@"
if [ "$have_jobs" -eq 0 ]; then
  set -- "$@" --jobs=8
fi

exec docker run --rm \
  -v "$ROOT:/work" \
  -v "$CACHE_VOL:/root/.cache/bazel" \
  -w "$STAGE_DIR" \
  -e USE_BAZEL_VERSION=9.x \
  "$IMAGE" \
  "$@"
