#!/bin/bash
# Populates the bundled default model and the same-origin web model directory.
# The root download script remains the source of truth for release hashes.

set -euo pipefail
cd "$(dirname "$0")/.."

CACHE=../.cache/models
ASSETS=assets/models
WEB_MODELS=build/web_models

../tool/download_models.sh "$CACHE"
mkdir -p "$ASSETS" "$WEB_MODELS"

decompress() {
  if command -v xz >/dev/null 2>&1; then
    xz -dc "$1" > "$2"
  else
    python3 - "$1" "$2" <<'EOF'
import lzma, sys
with open(sys.argv[1], 'rb') as src:
    data = lzma.decompress(src.read())
with open(sys.argv[2], 'wb') as dest:
    dest.write(data)
EOF
  fi
}

decompress "$CACHE/mecari_readings_pitch.bin.xz" \
  "$ASSETS/mecari_readings_pitch.bin"
for id in mecari_readings mecari_prons mecari_prons_pitch mecari_tenji; do
  decompress "$CACHE/$id.bin.xz" "$WEB_MODELS/$id.bin"
done
cp "$CACHE/mecari_pron_aligner.bin" "$ASSETS/"

# Remove assets produced by earlier versions of this script.
rm -f "$ASSETS"/mecari_readings.bin \
      "$ASSETS"/mecari_prons.bin \
      "$ASSETS"/mecari_prons_pitch.bin \
      "$ASSETS"/mecari_tenji.bin \
      "$ASSETS"/mecari_foreign_to_kana.bin \
      "$ASSETS"/*.bin.xz \
      "$ASSETS"/SHA256SUMS.txt

echo "bundled models: $(ls "$ASSETS")"
echo "web-only models: $(ls "$WEB_MODELS")"
