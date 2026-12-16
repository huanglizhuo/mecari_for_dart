#!/usr/bin/env bash
# T14: shuttle the Bazel output base between the Docker named volume and
# the host directory build/bazel-cache (the path actions/cache persists in
# CI).
#
# Bazel must run on the named volume (a real Linux filesystem in the Docker
# VM): its processwrapper sandbox fails on macOS Docker bind mounts, which
# route through the FUSE file-sharing layer ("Could not copy inputs into
# sandbox ... ENOENT"). A plain recursive copy through the bind mount works
# fine, so CI caches the volume by shuttling it to/from build/bazel-cache
# with this script instead of bind-mounting that directory as the cache.
#
# Usage: bazel_cache.sh restore|save
#   restore  build/bazel-cache -> volume (no-op when the host directory is
#            absent or empty; the volume is pruned first, so the restore is
#            exact)
#   save     volume -> build/bazel-cache (no-op when the volume does not
#            exist or is empty; the host directory is pruned first)
#
# MECARI_BAZEL_CACHE_VOLUME overrides the volume name (default: the local
# development volume — for simulations use a dedicated name so the local
# cache is never touched).

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
IMAGE="mecari-for-dart-bazel:local"
CACHE_VOL="${MECARI_BAZEL_CACHE_VOLUME:-mecari-for-dart-bazel-cache}"
HOST_CACHE="$ROOT/build/bazel-cache"

usage() {
  echo "usage: $0 restore|save" >&2
  exit 2
}

[ $# -eq 1 ] || usage
MODE="$1"

if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
  docker build -t "$IMAGE" "$ROOT/native/docker"
fi

volume_empty() {
  [ -z "$(docker run --rm -v "$CACHE_VOL:/cache" "$IMAGE" \
    bash -c 'ls -A /cache' 2>/dev/null)" ]
}

# Prune then copy, so the destination mirrors the source exactly.
# find -mindepth 1 -delete also removes dotfiles and never touches the
# mountpoint directory itself.
shuttle() { # <src-container-path> <dst-container-path> <prune-dst>
  docker run --rm \
    -v "$CACHE_VOL:/cache" \
    -v "$HOST_CACHE:/host" \
    "$IMAGE" \
    bash -c "set -euo pipefail
             if [ '$3' = yes ]; then find '$2' -mindepth 1 -delete; fi
             cp -a '$1'/. '$2'/"
}

case "$MODE" in
  restore)
    if [ ! -d "$HOST_CACHE" ] || [ -z "$(ls -A "$HOST_CACHE" 2>/dev/null)" ]; then
      echo "bazel_cache: restore: nothing to do (build/bazel-cache absent or empty)"
      exit 0
    fi
    echo "bazel_cache: restoring $HOST_CACHE -> volume $CACHE_VOL"
    shuttle /host /cache yes
    echo "bazel_cache: restore done"
    ;;
  save)
    if ! docker volume inspect "$CACHE_VOL" >/dev/null 2>&1 || volume_empty; then
      echo "bazel_cache: save: nothing to do (volume $CACHE_VOL absent or empty)"
      exit 0
    fi
    echo "bazel_cache: saving volume $CACHE_VOL -> $HOST_CACHE"
    mkdir -p "$HOST_CACHE"
    shuttle /cache /host yes
    echo "bazel_cache: save done"
    ;;
  *)
    usage
    ;;
esac
