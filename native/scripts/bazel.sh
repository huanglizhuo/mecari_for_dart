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
# MECARI_DOCKER_NO_NAMED_VOLUME=1 mounts the host directory
# build/bazel-cache instead of the named volume, so CI (GitHub Actions,
# actions/cache) can persist the bazel disk cache; local runs keep the named
# volume.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
IMAGE="mecari-for-dart-bazel:local"
CACHE_VOL="mecari-for-dart-bazel-cache"
STAGE_DIR="/work/build/stage/mecari"

# Volume mount for the bazel cache (see header comment).
CACHE_MOUNT=(-v "$CACHE_VOL:/root/.cache/bazel")
if [ "${MECARI_DOCKER_NO_NAMED_VOLUME:-0}" = "1" ]; then
  mkdir -p "$ROOT/build/bazel-cache"
  CACHE_MOUNT=(-v "$ROOT/build/bazel-cache:/root/.cache/bazel")
fi

if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
  docker build -t "$IMAGE" "$ROOT/native/docker"
fi

# Default --jobs (must not exceed 8) unless the caller already set one.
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
  "${CACHE_MOUNT[@]}" \
  -w "$STAGE_DIR" \
  -e USE_BAZEL_VERSION=9.x \
  "$IMAGE" \
  "$@"
