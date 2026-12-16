#!/usr/bin/env bash
# T02: run an arbitrary shell command in the same Docker environment as
# bazel.sh (repo at /work, bazel cache volume, cwd = staged tree).
#
# Usage: native/scripts/bazel_sh.sh '<shell cmd>'
# e.g.   native/scripts/bazel_sh.sh 'cp -L bazel-bin/mecari/web_demo/x /work/build/x'

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
IMAGE="mecari-for-dart-bazel:local"
CACHE_VOL="mecari-for-dart-bazel-cache"
STAGE_DIR="/work/build/stage/mecari"

# MECARI_DOCKER_NO_NAMED_VOLUME=1 mounts build/bazel-cache (host directory)
# instead of the named volume, so CI can persist the cache (see bazel.sh).
CACHE_MOUNT=(-v "$CACHE_VOL:/root/.cache/bazel")
if [ "${MECARI_DOCKER_NO_NAMED_VOLUME:-0}" = "1" ]; then
  mkdir -p "$ROOT/build/bazel-cache"
  CACHE_MOUNT=(-v "$ROOT/build/bazel-cache:/root/.cache/bazel")
fi

if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
  docker build -t "$IMAGE" "$ROOT/native/docker"
fi

exec docker run --rm \
  -v "$ROOT:/work" \
  "${CACHE_MOUNT[@]}" \
  -w "$STAGE_DIR" \
  -e USE_BAZEL_VERSION=9.x \
  "$IMAGE" \
  bash -c "$*"
