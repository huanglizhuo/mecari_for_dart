#!/usr/bin/env bash
# T05: export the Bazel compile closure of //mecari_for_dart:mecari_c_api
# into a Bazel-free source tree (build/export) with CMakeLists.txt.
#
# Bazel codegen only runs on Linux, so the export itself runs in the T02
# Docker container; the resulting tree builds on any platform with a
# libc++ 22+ toolchain (see AGENTS.md).
#
# Idempotent and deterministic: same inputs -> identical build/export.
#
# Environment switches (CI, see .github/workflows/ci.yml):
#   MECARI_BAZEL_CACHE_VOLUME  override the Docker cache volume name
#     (bazel must run on the volume: its processwrapper sandbox breaks on
#     macOS Docker bind mounts through the FUSE sharing layer; CI persists
#     the volume via native/scripts/bazel_cache.sh instead).
#   MECARI_DOCKER_APPLY_PATCHES=1  run apply_export_patches.sh inside the
#     container: on Linux CI runners the export is written by container
#     root, and the unprivileged host user cannot patch those files.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
IMAGE="mecari-for-dart-bazel:local"
CACHE_VOL="${MECARI_BAZEL_CACHE_VOLUME:-mecari-for-dart-bazel-cache}"
STAGE_DIR="/work/build/stage/mecari"

"$ROOT/native/scripts/fetch_tools.sh"
"$ROOT/native/scripts/stage.sh"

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

docker run --rm \
  -v "$ROOT:/work" \
  -v "$CACHE_VOL:/root/.cache/bazel" \
  -w "$STAGE_DIR" \
  -e USE_BAZEL_VERSION=9.x \
  -e PYTHONDONTWRITEBYTECODE=1 \
  "$IMAGE" \
  "/work/.cache/tools/cpython-${MECARI_PYTHON_VERSION:-3.12.8}-aarch64/bin/python3" \
  /work/native/scripts/export_sources.py \
  --workspace "$STAGE_DIR" \
  --out /work/build/export \
  --native-dir /work/native

if [ "${MECARI_DOCKER_APPLY_PATCHES:-0}" = "1" ]; then
  docker run --rm \
    -v "$ROOT:/work" \
    -w /work \
    "$IMAGE" \
    bash /work/native/scripts/apply_export_patches.sh
else
  "$ROOT/native/scripts/apply_export_patches.sh"
fi
