#!/usr/bin/env bash
# T04: build the wasm ES module (same C ABI as T03) and publish the .js +
# .wasm pair to build/out/web/mecari_for_dart.{js,wasm}.
#
# Naming: the cc_binary //mecari_for_dart:mecari_for_dart is the emcc -o
# basename, so the generated JS references the wasm as "mecari_for_dart.wasm"
# (findWasmBinary -> new URL(..., import.meta.url)). We copy both files under
# their build names — the reference inside the JS matches without any
# post-processing of the generated JS.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT="$ROOT/build/out/web"

# 1. Stage upstream + overlay (idempotent).
"$ROOT/native/scripts/stage.sh"

# 2. Build the wasm ES module.
"$ROOT/native/scripts/bazel.sh" build --config=opt --copt=-fwasm-exceptions --linkopt=-fwasm-exceptions //mecari_for_dart:mecari_for_dart_wasm

# 3. Copy the artifacts. bazel-out lives in the Docker cache volume and its
#    files are root-owned, so copy from within the container.
mkdir -p "$OUT"
"$ROOT/native/scripts/bazel_sh.sh" \
  'cp -L bazel-bin/mecari_for_dart/mecari_for_dart_wasm/mecari_for_dart.js bazel-bin/mecari_for_dart/mecari_for_dart_wasm/mecari_for_dart.wasm /work/build/out/web/'

# 4. Report sizes (task requires raw + gzipped wasm size).
js_bytes=$(wc -c < "$OUT/mecari_for_dart.js" | tr -d ' ')
wasm_bytes=$(wc -c < "$OUT/mecari_for_dart.wasm" | tr -d ' ')
wasm_gz_bytes=$(gzip -n -c "$OUT/mecari_for_dart.wasm" | wc -c | tr -d ' ')
echo "mecari_for_dart.js   $js_bytes bytes"
echo "mecari_for_dart.wasm $wasm_bytes bytes (gzip: $wasm_gz_bytes bytes)"
echo "web artifacts -> $OUT"
