#!/usr/bin/env bash
# T05: export the Bazel compile closure of //mecari_for_dart:mecari_c_api
# into a Bazel-free source tree (build/export) with CMakeLists.txt.
#
# Bazel codegen only runs on Linux, so the export itself runs in the T02
# Docker container; the resulting tree builds on any platform with a
# libc++ 22+ toolchain (see AGENTS.md).
#
# Idempotent and deterministic: same inputs -> identical build/export.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
IMAGE="mecari-for-dart-bazel:local"
CACHE_VOL="mecari-for-dart-bazel-cache"
STAGE_DIR="/work/build/stage/mecari"

"$ROOT/native/scripts/fetch_tools.sh"
"$ROOT/native/scripts/stage.sh"

if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
  docker build -t "$IMAGE" "$ROOT/native/docker"
fi

docker run --rm \
  -v "$ROOT:/work" \
  -v "$CACHE_VOL:/root/.cache/bazel" \
  -w "$STAGE_DIR" \
  -e USE_BAZEL_VERSION=9.x \
  -e PYTHONDONTWRITEBYTECODE=1 \
  "$IMAGE" \
  /work/.cache/tools/cpython-3.12.8-aarch64/bin/python3 \
  /work/native/scripts/export_sources.py \
  --workspace "$STAGE_DIR" \
  --out /work/build/export \
  --native-dir /work/native

"$ROOT/native/scripts/apply_export_patches.sh"
