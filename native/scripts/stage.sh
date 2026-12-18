#!/usr/bin/env bash
# T02: stage upstream mecari + our overlay into build/stage/mecari/.
#
# Upstream must be built as the Bazel *root module* (its MODULE.bazel
# git_override / single_version_override / patches only take effect there),
# so we copy it to build/stage/mecari and build in place.
#
# Idempotent: safe to run repeatedly.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SRC="$ROOT/third_party/mecari"
STAGE="$ROOT/build/stage/mecari"
OVERLAY="$STAGE/mecari_for_dart"

# 1. Upstream tree. --delete keeps the stage in sync with the submodule;
#    --exclude 'bazel-*' preserves Bazel convenience symlinks across runs.
#    mkdir first: on a fresh clone build/ does not exist yet, and rsync
#    only creates the last component of the destination path.
mkdir -p "$STAGE"
rsync -a --delete --exclude .git --exclude 'bazel-*' "$SRC/" "$STAGE/"

# 2. Apply upstream patches in a fixed order to the staged copy —
#    third_party/mecari itself is never modified. Idempotent like
#    apply_export_patches.sh: rsync above normally restores the pristine files
#    (patched files differ in size or mtime), so this is a safety net for
#    re-runs.
UPSTREAM_PATCHES=(
  "$ROOT/native/patches/mecari_web_demo_optional_visualizations.patch"
  "$ROOT/native/patches/mecari_web_demo_load_model_file.patch"
  "$ROOT/native/patches/mecari_web_demo_no_visualizations.patch"
)
for upstream_patch in "${UPSTREAM_PATCHES[@]}"; do
  if [ ! -f "$upstream_patch" ]; then
    echo "stage.sh: missing $upstream_patch" >&2
    exit 1
  fi
  if patch -p1 -R -s -f --dry-run -d "$STAGE" < "$upstream_patch" >/dev/null 2>&1; then
    echo "upstream patch already applied: ${upstream_patch##*/}"
  else
    patch -p1 -s -f -d "$STAGE" < "$upstream_patch"
    echo "upstream patch applied: ${upstream_patch##*/}"
  fi
done

# 3. Our overlay (C ABI sources + Bazel BUILD; created in T03 — missing
#    items are skipped). Copied fresh each run (step 1 removed the previous
#    overlay, which is not part of the upstream tree).
if [ -f "$ROOT/native/bazel/BUILD" ]; then
  mkdir -p "$OVERLAY"
  cp "$ROOT/native/bazel/BUILD" "$OVERLAY/BUILD"
fi
# Linker version scripts etc. referenced by the BUILD file.
for f in "$ROOT/native/bazel"/*.map; do
  [ -e "$f" ] || continue
  mkdir -p "$OVERLAY"
  cp "$f" "$OVERLAY/"
done
for dir in include src test; do
  if [ -d "$ROOT/native/$dir" ]; then
    mkdir -p "$OVERLAY"
    rsync -a --delete "$ROOT/native/$dir/" "$OVERLAY/$dir/"
  fi
done

# 4. Replace dependency patches referenced by upstream MODULE.bazel with our
#    configured versions (same file names, so MODULE.bazel needs no change).
mkdir -p "$STAGE/ci"
cp "$ROOT/native/patches/gloop_portable.patch" "$STAGE/ci/gloop_emscripten.patch"
cp "$ROOT/native/patches/icu_no_runfiles.patch" "$STAGE/ci/icu_asan_odr.patch"

# 5. Pin Bazel version for bazelisk.
printf '9.x\n' > "$STAGE/.bazelversion"

echo "staged upstream + overlay -> $STAGE"
