#!/bin/bash
# Collects the prebuilt release assets of mecari_for_dart into a directory
# and writes SHA256SUMS. Usage (repository root):
#
#   tool/package_release.sh <out_dir>
#
# Copies build/out/<target>/libmecari_for_dart.<ext> as
# libmecari_for_dart-<target>.<ext> (the names hook/build.dart downloads),
# plus build/out/web/mecari_for_dart.{js,wasm}. Only targets that exist
# locally are collected; missing ones are listed. SHA256SUMS covers exactly
# the files collected by this run, so use a clean output directory (build/
# is gitignored scratch).
#
# The target list and the web asset names must stay in sync with
# tool/update_native_hashes.dart (hash keys) and the artifact layout in
# AGENTS.md.

set -euo pipefail
cd "$(dirname "$0")/.."

if [[ $# -ne 1 || $1 == -* ]]; then
  echo "usage: tool/package_release.sh <out_dir>" >&2
  exit 1
fi

out_dir=$1
mkdir -p "$out_dir"

# <target>:<extension> pairs, kept in sync with tool/update_native_hashes.dart.
targets=(
  macos-arm64:dylib
  macos-x64:dylib
  ios-arm64:dylib
  ios-sim-arm64:dylib
  ios-sim-x64:dylib
  android-arm64:so
  android-x64:so
  linux-x64:so
  linux-arm64:so
  windows-x64:dll
)

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}

packaged=()
missing=()

for entry in "${targets[@]}"; do
  target="${entry%%:*}"
  ext="${entry##*:}"
  src="build/out/$target/libmecari_for_dart.$ext"
  if [[ -f "$src" ]]; then
    cp "$src" "$out_dir/libmecari_for_dart-$target.$ext"
    packaged+=("libmecari_for_dart-$target.$ext")
  else
    missing+=("$target")
  fi
done

for name in mecari_for_dart.js mecari_for_dart.wasm; do
  src="build/out/web/$name"
  if [[ -f "$src" ]]; then
    cp "$src" "$out_dir/$name"
    packaged+=("$name")
  else
    missing+=("web/$name")
  fi
done

if [[ ${#packaged[@]} -eq 0 ]]; then
  echo "error: no assets found under build/out/; build them first" >&2
  exit 1
fi

sorted_names=$(printf '%s\n' "${packaged[@]}" | sort)
echo "packaged ${#packaged[@]} assets into $out_dir:"
for name in $sorted_names; do
  echo "  $name"
done

if [[ ${#missing[@]} -gt 0 ]]; then
  echo "missing (skipped):" >&2
  for entry in "${missing[@]}"; do
    echo "  $entry" >&2
  done
fi

: > "$out_dir/SHA256SUMS"
for name in $sorted_names; do
  printf '%s  %s\n' "$(sha256_of "$out_dir/$name")" "$name" \
    >> "$out_dir/SHA256SUMS"
done
echo "wrote $out_dir/SHA256SUMS"
