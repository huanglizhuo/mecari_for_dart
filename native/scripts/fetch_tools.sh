#!/usr/bin/env bash
# T05: fetch pinned build tools (Linux aarch64 builds of cmake, ninja, python3)
# into .cache/tools/. The upstream CI image (T02 Dockerfile) ships none of them,
# and AGENTS.md forbids global installs; downloading pinned, sha256-verified
# release binaries into .cache/ follows the established .cache/toolchains
# pattern. Extraction happens on the host; the binaries only ever run inside
# the Linux container (mounted at /work).
#
# Idempotent: re-running only verifies what is already there.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TOOLS="$ROOT/.cache/tools"
DL="$TOOLS/dl"

# name|version|url|sha256|top-level dir of the archive
ENTRIES=(
  "cmake|3.31.6|https://github.com/Kitware/CMake/releases/download/v3.31.6/cmake-3.31.6-linux-aarch64.tar.gz|b4cc788d63112b2749b40627e719eb5d3b8ed8f00c36d77189f4019cfe64bc9e|cmake-3.31.6-linux-aarch64"
  "ninja|1.12.1|https://github.com/ninja-build/ninja/releases/download/v1.12.1/ninja-linux-aarch64.zip|5c25c6570b0155e95fce5918cb95f1ad9870df5768653afe128db822301a05a1|ninja-1.12.1-linux-aarch64"
  "python|3.12.8|https://github.com/astral-sh/python-build-standalone/releases/download/20250115/cpython-3.12.8+20250115-aarch64-unknown-linux-gnu-install_only.tar.gz|2e08c1d4de239290b9fc3bef90f121349819b473149083470d16081dd293050c|cpython-3.12.8-aarch64"
)

need_fetch=0
for e in "${ENTRIES[@]}"; do
  IFS='|' read -r name ver url sha top <<< "$e"
  [ -d "$TOOLS/$top" ] || need_fetch=1
done
if [ "$need_fetch" -eq 0 ]; then
  exit 0
fi

mkdir -p "$DL"
for e in "${ENTRIES[@]}"; do
  IFS='|' read -r name ver url sha top <<< "$e"
  if [ -d "$TOOLS/$top" ]; then continue; fi
  file="$DL/$(basename "$url")"
  echo "fetch_tools: $name $ver -> $TOOLS/$top"
  if [ ! -f "$file" ]; then
    curl -fsSL -o "$file" "$url"
  fi
  echo "$sha  $file" | shasum -a 256 --check --quiet
  tmp="$(mktemp -d "$TOOLS/.extract.XXXXXX")"
  case "$file" in
    *.tar.gz) tar -xzf "$file" -C "$tmp" ;;
    *.zip)    unzip -q "$file" -d "$tmp" ;;
    *) echo "fetch_tools: unknown archive type: $file" >&2; exit 1 ;;
  esac
  # The archive has exactly one top-level directory; move it to its final name.
  inner="$(ls "$tmp")"
  if [ "$(echo "$inner" | wc -l)" -ne 1 ]; then
    echo "fetch_tools: unexpected archive layout in $file" >&2; exit 1
  fi
  mv "$tmp/$inner" "$TOOLS/$top"
  rmdir "$tmp"
done
echo "fetch_tools: done"
