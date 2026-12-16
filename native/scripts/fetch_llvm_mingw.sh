#!/usr/bin/env bash
# T17: fetch the pinned llvm-mingw cross toolchain (LLVM >= 22, UCRT variant)
# into .cache/toolchains/ (download only, no global install; see AGENTS.md).
#
# Release 20261202 ships LLVM 23.1.7. The host package is selected by uname:
#   macOS -> ucrt-macos-universal   (arm64 + x86_64)
#   Linux -> ucrt-ubuntu-22.04-x86_64 | ucrt-ubuntu-22.04-aarch64 (CI, T14)
# Windows hosts are out of scope (T17 cross-compiles; T14 CI uses Linux).
#
# Idempotent: re-running only verifies what is already there.
# Used by native/scripts/build_windows.sh.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TOOLCHAINS="$ROOT/.cache/toolchains"
DL="$TOOLCHAINS/dl"

# T23: the release pin lives in native/toolchains.env (the old value stays
# as the fallback so the script works without the file).
if [ -f "$ROOT/native/toolchains.env" ]; then . "$ROOT/native/toolchains.env"; fi
VERSION="${MECARI_LLVM_MINGW_VERSION:-20261202}"
BASE_URL="https://github.com/mstorsjo/llvm-mingw/releases/download/$VERSION"

# package|sha256
case "$(uname -s)-$(uname -m)" in
  Darwin-*)       PKG="llvm-mingw-$VERSION-ucrt-macos-universal.tar.xz"
                  SHA="cbf33e0d169989c45f250c01e22f6db85471def1c53474a9b408419de2f2e4fa" ;;
  Linux-x86_64)   PKG="llvm-mingw-$VERSION-ucrt-ubuntu-22.04-x86_64.tar.xz"
                  SHA="a6e2251b0e80035795726afe6b8f5be7c095826ff28434188ce18c4b82f0802b" ;;
  Linux-aarch64)  PKG="llvm-mingw-$VERSION-ucrt-ubuntu-22.04-aarch64.tar.xz"
                  SHA="b2cf20bc5e8ca2a1c9a15b4d060ab8de51cde47df4c98dd3eb4e7fab755bf4b7" ;;
  *) echo "fetch_llvm_mingw: unsupported host: $(uname -s)-$(uname -m)" >&2; exit 1 ;;
esac

DEST="$TOOLCHAINS/${PKG%.tar.xz}"

if [ -x "$DEST/bin/x86_64-w64-mingw32-clang" ]; then
  echo "fetch_llvm_mingw: $DEST already present"
  exit 0
fi

mkdir -p "$DL"
file="$DL/$PKG"
if [ ! -f "$file" ]; then
  echo "fetch_llvm_mingw: downloading $PKG ($VERSION, LLVM 23.1.7)"
  curl -fL --retry 3 -o "$file" "$BASE_URL/$PKG"
fi
echo "$SHA  $file" | shasum -a 256 --check --quiet

tmp="$(mktemp -d "$TOOLCHAINS/.extract.XXXXXX")"
tar -xJf "$file" -C "$tmp"
inner="$(ls "$tmp")"
if [ "$(echo "$inner" | wc -l | tr -d ' ')" -ne 1 ]; then
  echo "fetch_llvm_mingw: unexpected archive layout in $file" >&2
  rm -rf "$tmp"
  exit 1
fi
rm -rf "$DEST"
mv "$tmp/$inner" "$DEST"
rmdir "$tmp"

echo "fetch_llvm_mingw: $DEST"
