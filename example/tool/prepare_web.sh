#!/bin/bash
# Copies the wasm build of the mecari C ABI (T04 output) into example/web/,
# where `Mecari.create()` with the default moduleUrl loads it from.
#
# Requires build/out/web/mecari_for_dart.{js,wasm}; build them with
# native/scripts/build_web.sh at the repository root first.

set -euo pipefail
cd "$(dirname "$0")/.."

SRC=../build/out/web
for f in mecari_for_dart.js mecari_for_dart.wasm; do
  if [[ ! -f "$SRC/$f" ]]; then
    echo "error: $SRC/$f not found; run native/scripts/build_web.sh first" >&2
    exit 1
  fi
done

mkdir -p web
cp "$SRC/mecari_for_dart.js" "$SRC/mecari_for_dart.wasm" web/
echo "copied mecari_for_dart.{js,wasm} to example/web/"
