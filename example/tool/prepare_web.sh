#!/bin/bash
# Installs the wasm build of the mecari C ABI (T04 output) into example/web/,
# where `Mecari.create()` with the default moduleUrl loads it from.
#
# Delegates to the package's setup_web command (T18) so the example and real
# apps share one code path: `dart run mecari_for_dart:setup_web --from
# ../build/out/web --out web` copies build/out/web/mecari_for_dart.{js,wasm}
# into web/ without a release download or hash check (local build).
#
# Requires build/out/web/mecari_for_dart.{js,wasm}; build them with
# native/scripts/build_web.sh at the repository root first, and a resolved
# package_config (flutter pub get).

set -euo pipefail
cd "$(dirname "$0")/.."

dart run mecari_for_dart:setup_web --from ../build/out/web --out web
