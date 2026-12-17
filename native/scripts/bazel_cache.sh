#!/usr/bin/env bash
# T14: shuttle the Bazel output base between the Docker named volume and
# the host directory build/bazel-cache (the path actions/cache persists in
# CI).
#
# Bazel must run on the named volume (a real Linux filesystem in the Docker
# VM): its processwrapper sandbox fails on macOS Docker bind mounts, which
# route through the FUSE file-sharing layer. A plain recursive copy through
# the bind mount works fine, so CI caches the volume by shuttling it
# to/from build/bazel-cache with this script instead of bind-mounting that
# directory as the cache.
#
# The copy is a tar stream inside the container, so that nothing ever tries
# to replicate Bazel's special file modes: test output directories
# (bazel-out/*/testlogs) are written read-only, and `cp -a`/`tar` mode
# restoration on the host fails with "Permission denied" through the FUSE
# layer. testlogs are excluded outright (they are test artifacts, not
# build cache); everything else -- the repository/disk cache
# (_bazel_root/cache), the Bazel installs, and the action cache + built
# outputs under the execroot -- is what makes subsequent builds warm.
#
# T24: save additionally excludes the per-output-base server/
# directories (0700, root-owned in the volume, holding the live server's
# locks/logs -- nothing that warms a later build; Bazel recreates them)
# and hands the unpacked build/bazel-cache to the invoking user (chown
# -R <id -u>:<id -g> + chmod -R u+rwX) inside the container. The tar runs
# as root there, so without that chown the directory ends up root-owned
# on Linux hosts and the runner user cannot read it back: the
# actions/cache post step failed with "build/bazel-cache/_bazel_root/<hash>/
# server: Cannot open: Permission denied" and never saved a single entry
# (run 49853395036). Restore is unchanged: the container's root reads the
# host directory fine either way.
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
# Host user for the save-side chown (see the header comment).
HOST_UID="$(id -u)"
HOST_GID="$(id -g)"

usage() {
  echo "usage: $0 restore|save" >&2
  exit 2
}

[ $# -eq 1 ] || usage
MODE="$1"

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

volume_empty() {
  [ -z "$(docker run --rm -v "$CACHE_VOL:/cache" "$IMAGE" \
    bash -c 'ls -A /cache' 2>/dev/null)" ]
}

# Tar stream <src> -> <dst> (container paths), pruning <dst> first and
# restoring neither owner nor permissions (see the header comment; GNU tar
# in the pinned CI image supports the --no-same-*/--warning flags).
# --warning=no-timestamp: Bazel's install base carries deliberately
# future mtimes; the warning is noise, the timestamps are preserved as-is.
# T24: the root-owned 0700 server/ dirs are excluded at pack time, and
# the third argument `chown` (save direction only) hands the unpacked
# destination to the host user so the actions/cache post step can read
# it back on the Linux runners.
shuttle() { # <src> <dst> [chown]
  local fixup=""
  if [ "${3:-}" = chown ]; then
    fixup="chown -R $HOST_UID:$HOST_GID '$2' && chmod -R u+rwX '$2'"
  fi
  docker run --rm \
    -v "$CACHE_VOL:/cache" \
    -v "$HOST_CACHE:/host" \
    "$IMAGE" \
    bash -c "set -euo pipefail
             find '$2' -mindepth 1 -delete
             cd '$1'
             tar -cf - --exclude=testlogs --exclude=./_bazel_root/*/server . \\
               | tar -xf - -C '$2' --no-same-owner --no-same-permissions \\
                       --warning=no-timestamp
             $fixup"
}

case "$MODE" in
  restore)
    if [ ! -d "$HOST_CACHE" ] || [ -z "$(ls -A "$HOST_CACHE" 2>/dev/null)" ]; then
      echo "bazel_cache: restore: nothing to do (build/bazel-cache absent or empty)"
      exit 0
    fi
    echo "bazel_cache: restoring $HOST_CACHE -> volume $CACHE_VOL"
    shuttle /host /cache
    echo "bazel_cache: restore done"
    ;;
  save)
    if ! docker volume inspect "$CACHE_VOL" >/dev/null 2>&1 || volume_empty; then
      echo "bazel_cache: save: nothing to do (volume $CACHE_VOL absent or empty)"
      exit 0
    fi
    echo "bazel_cache: saving volume $CACHE_VOL -> $HOST_CACHE (testlogs and server/ excluded)"
    mkdir -p "$HOST_CACHE"
    shuttle /cache /host chown
    echo "bazel_cache: save done"
    ;;
  *)
    usage
    ;;
esac
