#!/usr/bin/env bash
# Apply native/patches/export/*.patch (patch -p1, paths relative to build/export)
# to the exported source tree. Idempotent: already-applied patches are skipped.
# Called at the end of export.sh; run directly after adding a patch (no Bazel needed).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
EXPORT="$ROOT/build/export"
shopt -s nullglob
for p in "$ROOT"/native/patches/export/*.patch; do
  if patch -p1 -R -s -f --dry-run -d "$EXPORT" < "$p" >/dev/null 2>&1; then
    echo "export patch already applied: ${p##*/}"
  else
    patch -p1 -s -f -d "$EXPORT" < "$p"
    echo "export patch applied: ${p##*/}"
  fi
done
