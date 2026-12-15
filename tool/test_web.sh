#!/usr/bin/env bash
# T11: run the mecari_for_dart test suite in Chrome with both web compilers
# (dart2js and dart2wasm), as accepted by docs/tasks/T11.md.
#
# The browser tests load the models (.cache/models) and the wasm engine
# (build/out/web/mecari_for_dart.{js,wasm}) over the `dart test` static
# server, which serves the package root next to the test page; nothing is
# copied into committed directories.
#
# Usage: tool/test_web.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

# 1. Build the wasm engine if it has not been published yet (T04).
if [[ ! -f build/out/web/mecari_for_dart.js ||
      ! -f build/out/web/mecari_for_dart.wasm ]]; then
  echo "build/out/web/mecari_for_dart.{js,wasm} missing; building ..."
  native/scripts/build_web.sh
fi

# 2. Models are a hard prerequisite of the browser tests (no skip on web).
for f in mecari_readings.bin.xz mecari_prons.bin.xz \
         mecari_readings_pitch.bin.xz mecari_pron_aligner.bin; do
  if [[ ! -f ".cache/models/$f" ]]; then
    echo "ERROR: .cache/models/$f is missing." \
         "Run tool/download_models.sh first." >&2
    exit 1
  fi
done

# 3. Chrome runs: dart2js, then dart2wasm.
dart test -p chrome
dart test -p chrome -c dart2wasm
