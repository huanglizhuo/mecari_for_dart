#!/usr/bin/env bash
# T02: run an arbitrary shell command in the same Docker environment as
# bazel.sh (repo at /work, bazel cache volume, cwd = staged tree).
#
# Usage: native/scripts/bazel_sh.sh '<shell cmd>'
# e.g.   native/scripts/bazel_sh.sh 'cp -L bazel-bin/mecari/web_demo/x /work/build/x'
#
# MECARI_BAZEL_CACHE_VOLUME overrides the cache volume name (see bazel.sh).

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

exec docker run --rm \
  -v "$ROOT:/work" \
  -v "$CACHE_VOL:/root/.cache/bazel" \
  -w "$STAGE_DIR" \
  -e USE_BAZEL_VERSION=9.x \
  "$IMAGE" \
  bash -c "$*"
