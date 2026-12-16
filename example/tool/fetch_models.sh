#!/bin/bash
# Populates example/assets/models/ with the mecari models, decompressed.
#
# The repository root tool/download_models.sh stays the single source of
# truth for downloading and SHA-256 verification: it fills (and verifies)
# the shared cache at the repository root (.cache/models), and this script
# copies from there into assets/models/, decompressing the `.bin.xz`
# models into `<id>.bin` on the way — xz decoding takes ~90% of a model's
# load time at runtime, while APK/IPA/zip packaging compresses assets
# anyway, so the installed size grows only marginally.
# `mecari_pron_aligner.bin` and `mecari_foreign_to_kana.bin` are
# uncompressed upstream and are copied as-is. Files left in the assets by
# earlier versions of this script (the compressed models, SHA256SUMS.txt)
# are removed.

set -euo pipefail
cd "$(dirname "$0")/.."

CACHE=../.cache/models
ASSETS=assets/models

../tool/download_models.sh "$CACHE"

mkdir -p "$ASSETS"

# Decompresses "$1" (.bin.xz) to "$2": prefers the xz CLI, falls back to
# python3's stdlib lzma module when xz is not installed.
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

for id in mecari_readings mecari_readings_pitch mecari_prons \
          mecari_prons_pitch mecari_tenji; do
  decompress "$CACHE/$id.bin.xz" "$ASSETS/$id.bin"
done

# Uncompressed models, copied as-is.
cp "$CACHE/mecari_pron_aligner.bin" "$ASSETS/"
cp "$CACHE/mecari_foreign_to_kana.bin" "$ASSETS/"

# Stale files from earlier versions of this script; the cache at the
# repository root keeps the (verified) originals.
rm -f "$ASSETS"/mecari_readings.bin.xz \
      "$ASSETS"/mecari_readings_pitch.bin.xz \
      "$ASSETS"/mecari_prons.bin.xz \
      "$ASSETS"/mecari_prons_pitch.bin.xz \
      "$ASSETS"/mecari_tenji.bin.xz \
      "$ASSETS"/SHA256SUMS.txt

echo "assets/models now holds: $(ls "$ASSETS")"
