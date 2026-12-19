#!/bin/bash
# Download the mecari models from GitHub release tag models-20261217.
#
# Usage: tool/download_models.sh [dest_dir]
#   dest_dir  destination directory, defaults to .cache/models
#
# Files already present with a matching SHA-256 are skipped. After
# downloading, every file listed in SHA256SUMS.txt that exists is verified
# with `sha256sum -c` (or `shasum -a 256 -c`); any mismatch exits non-zero.
set -euo pipefail

MODELS_TAG=models-20261217
BASE_URL="https://github.com/google/mecari/releases/download/${MODELS_TAG}"
DEST="${1:-.cache/models}"

MODEL_FILES=(
  mecari_readings.bin.xz
  mecari_readings_pitch.bin.xz
  mecari_prons.bin.xz
  mecari_prons_pitch.bin.xz
  mecari_tenji.bin.xz
  mecari_pron_aligner.bin
  mecari_foreign_to_kana.bin
)

mkdir -p "$DEST"

# SHA-256 tooling: GitHub's Ubuntu and Windows (Git Bash) runners ship
# sha256sum but not the perl-based shasum; macOS ships shasum and (newer
# releases) an Apple sha256sum. Both write the same "digest  filename"
# lines, but only sha256sum reads them from stdin with an explicit "-"
# file argument (Apple's sha256sum -c without a file just prints usage).
if command -v sha256sum >/dev/null 2>&1; then
  actual_sha() { sha256sum "$1" | awk '{ print $1 }'; }
  check_sums() { sha256sum -c -; }
else
  actual_sha() { shasum -a 256 "$1" | awk '{ print $1 }'; }
  check_sums() { shasum -a 256 -c; }
fi

# Expected SHA-256 of a file per SHA256SUMS.txt (empty if not listed).
expected_sha() {
  awk -v f="$1" '$2 == f { print $1 }' "$DEST/SHA256SUMS.txt" 2>/dev/null || true
}

# Fetch SHA256SUMS.txt if missing or if it fails to list every model file.
sums_complete=0
if [[ -f "$DEST/SHA256SUMS.txt" ]]; then
  for f in "${MODEL_FILES[@]}"; do
    [[ -n "$(expected_sha "$f")" ]] || sums_complete=1
  done
fi
if [[ "$sums_complete" -ne 0 || ! -f "$DEST/SHA256SUMS.txt" ]]; then
  echo "Downloading SHA256SUMS.txt ..."
  curl -fL -o "$DEST/SHA256SUMS.txt" "$BASE_URL/SHA256SUMS.txt"
fi

for f in "${MODEL_FILES[@]}"; do
  if [[ -f "$DEST/$f" ]] && [[ "$(actual_sha "$DEST/$f")" == "$(expected_sha "$f")" ]]; then
    echo "skip $f (already present, SHA-256 OK)"
    continue
  fi
  if [[ -f "$DEST/$f" ]]; then
    echo "Re-downloading $f (SHA-256 mismatch) ..."
  else
    echo "Downloading $f ..."
  fi
  curl -fL -o "$DEST/$f" "$BASE_URL/$f"
done

# Final verification: check every listed file that exists (should be all).
while read -r sha name; do
  [[ -n "$sha" && -n "$name" ]] || continue
  [[ -f "$DEST/$name" ]] || continue
  printf '%s  %s\n' "$sha" "$name"
done < "$DEST/SHA256SUMS.txt" | (cd "$DEST" && check_sums)

# Generate the uncompressed readings model used by the native smoke test's
# uncompressed file-loading path. It is derived from the verified .bin.xz and
# intentionally is not added to SHA256SUMS.txt.
SMOKE_MODEL=mecari_readings.bin
SMOKE_MODEL_SIZE=17234280

# Decompresses "$1" (.bin.xz) to "$2": prefers the xz CLI, falls back to
# python3's stdlib lzma module when xz is not installed (Windows Git Bash).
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

if [[ -f "$DEST/$SMOKE_MODEL" ]]; then
  smoke_model_size=$(wc -c < "$DEST/$SMOKE_MODEL")
else
  smoke_model_size=0
fi
if [[ "$smoke_model_size" -eq "$SMOKE_MODEL_SIZE" ]]; then
  echo "skip $SMOKE_MODEL (already present, size OK)"
else
  echo "Generating $SMOKE_MODEL for smoke tests ..."
  decompress "$DEST/mecari_readings.bin.xz" "$DEST/$SMOKE_MODEL.tmp"
  mv "$DEST/$SMOKE_MODEL.tmp" "$DEST/$SMOKE_MODEL"
fi
