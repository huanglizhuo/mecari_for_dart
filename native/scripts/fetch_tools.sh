#!/usr/bin/env bash
# T05/T16: fetch pinned build tools (Linux builds of cmake, ninja, python3,
# and the Dart SDK for the in-container `dart test`) into .cache/tools/.
# The upstream CI image (T02 Dockerfile) ships none of them, and AGENTS.md
# forbids global installs; downloading pinned, sha256-verified release
# binaries into .cache/ follows the established .cache/toolchains pattern.
# Extraction happens on the host; the binaries only ever run inside the
# Linux containers (mounted at /work).
#
# Usage: fetch_tools.sh [aarch64 | x86_64 | all]
#   No argument: the host machine's architecture (aarch64 on this Mac; a
#   Linux x64 CI runner picks up the x86_64 set).
#   aarch64: cmake, ninja, python (export/build run in the arm64 image),
#            Dart SDK linux-arm64.
#   x86_64:  cmake, ninja, Dart SDK linux-x64 (build_linux.sh linux-x64 /
#            test_linux.sh linux-x64 run in the amd64 image).
#   all: both sets.
#
# Idempotent: re-running only verifies what is already there.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TOOLS="$ROOT/.cache/tools"
DL="$TOOLS/dl"

# T23: the version pins live in native/toolchains.env (the old values stay
# as the fallbacks so the script works without the file). The sha256 column
# below is pinned per (name, version, arch): bumping a version here without
# updating its sha256 fails the shasum check, loudly.
if [ -f "$ROOT/native/toolchains.env" ]; then . "$ROOT/native/toolchains.env"; fi
CMAKE_V="${MECARI_CMAKE_VERSION:-3.31.6}"
NINJA_V="${MECARI_NINJA_VERSION:-1.12.1}"
PYTHON_V="${MECARI_PYTHON_VERSION:-3.12.8}"
DARTSDK_V="${MECARI_DART_SDK:-3.13.7}"

# name|version|url|sha256|top-level dir of the archive|arch
# sha256 sources: cmake = cmake-<v>-SHA-256.txt published in the GitHub
# release; dartsdk = .../sdk/<file>.sha256sum published next to the archive;
# ninja and python-build-standalone publish no checksums -> values computed
# from the downloaded artifacts and pinned here.
ENTRIES=(
  "cmake|$CMAKE_V|https://github.com/Kitware/CMake/releases/download/v$CMAKE_V/cmake-$CMAKE_V-linux-aarch64.tar.gz|b4cc788d63112b2749b40627e719eb5d3b8ed8f00c36d77189f4019cfe64bc9e|cmake-$CMAKE_V-linux-aarch64|aarch64"
  "ninja|$NINJA_V|https://github.com/ninja-build/ninja/releases/download/v$NINJA_V/ninja-linux-aarch64.zip|5c25c6570b0155e95fce5918cb95f1ad9870df5768653afe128db822301a05a1|ninja-$NINJA_V-linux-aarch64|aarch64"
  "python|$PYTHON_V|https://github.com/astral-sh/python-build-standalone/releases/download/20250115/cpython-$PYTHON_V+20250115-aarch64-unknown-linux-gnu-install_only.tar.gz|2e08c1d4de239290b9fc3bef90f121349819b473149083470d16081dd293050c|cpython-$PYTHON_V-aarch64|aarch64"
  "dartsdk|$DARTSDK_V|https://storage.googleapis.com/dart-archive/channels/stable/release/$DARTSDK_V/sdk/dartsdk-linux-arm64-release.zip|887cbb763bc4a1d6f3d7c34a6ea08f0f05211807abf98c06d6e4263907ccac1a|dart-sdk-$DARTSDK_V-linux-arm64|aarch64"
  "cmake|$CMAKE_V|https://github.com/Kitware/CMake/releases/download/v$CMAKE_V/cmake-$CMAKE_V-linux-x86_64.tar.gz|5a1133ff103c71eb5120e2cc3de922733e7d8a26a98ae716397e8676adb367bf|cmake-$CMAKE_V-linux-x86_64|x86_64"
  "ninja|$NINJA_V|https://github.com/ninja-build/ninja/releases/download/v$NINJA_V/ninja-linux.zip|6f98805688d19672bd699fbbfa2c2cf0fc054ac3df1f0e6a47664d963d530255|ninja-$NINJA_V-linux-x86_64|x86_64"
  "dartsdk|$DARTSDK_V|https://storage.googleapis.com/dart-archive/channels/stable/release/$DARTSDK_V/sdk/dartsdk-linux-x64-release.zip|eb99aed266efbcb615c6ae21c12f52cfe935b9f208bccc5fea7f64c21e867229|dart-sdk-$DARTSDK_V-linux-x64|x86_64"
)

ARCH="${1:-}"
if [ -z "$ARCH" ]; then
  case "$(uname -m)" in
    arm64|aarch64) ARCH=aarch64 ;;
    x86_64|amd64) ARCH=x86_64 ;;
    *)
      echo "fetch_tools: unknown host arch $(uname -m); pass aarch64|x86_64|all" >&2
      exit 1
      ;;
  esac
fi
case "$ARCH" in
  aarch64|x86_64|all) ;;
  *) echo "fetch_tools: unknown arch '$ARCH' (aarch64|x86_64|all)" >&2; exit 1 ;;
esac

need_fetch=0
for e in "${ENTRIES[@]}"; do
  IFS='|' read -r name ver url sha top arch <<< "$e"
  if { [ "$ARCH" = all ] || [ "$arch" = "$ARCH" ]; } && [ ! -d "$TOOLS/$top" ]; then
    need_fetch=1
  fi
done
if [ "$need_fetch" -eq 0 ]; then
  exit 0
fi

mkdir -p "$DL"
for e in "${ENTRIES[@]}"; do
  IFS='|' read -r name ver url sha top arch <<< "$e"
  if [ "$ARCH" != all ] && [ "$arch" != "$ARCH" ]; then continue; fi
  if [ -d "$TOOLS/$top" ]; then continue; fi
  file="$DL/$(basename "$url")"
  echo "fetch_tools: $name $ver ($arch) -> $TOOLS/$top"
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
  # The archive has exactly one top-level entry. If it is a directory, move
  # it to its final name; if it is a single file (the ninja zips hold just
  # the binary), put it into a directory of that name so the directory works
  # as a PATH entry.
  inner="$(ls "$tmp")"
  if [ "$(echo "$inner" | wc -l)" -ne 1 ]; then
    echo "fetch_tools: unexpected archive layout in $file" >&2; exit 1
  fi
  if [ -d "$tmp/$inner" ]; then
    mv "$tmp/$inner" "$TOOLS/$top"
  else
    mkdir "$TOOLS/$top"
    mv "$tmp/$inner" "$TOOLS/$top/"
  fi
  rmdir "$tmp"
done
echo "fetch_tools: done"
