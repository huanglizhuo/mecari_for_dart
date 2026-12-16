#!/bin/bash
# Builds the example web app for the GitHub Pages deployment (T22).
#
# Usage: example/tool/build_pages.sh [--base-href <href>]
#   --base-href <href>  base href passed to `flutter build web`
#                       (default: /; the project Pages site lives at
#                       /mecari_for_dart/, i.e.
#                       https://huanglizhuo.github.io/mecari_for_dart/)
#
# Wraps the example's existing preparation steps and the release web build;
# the site ends up in example/build/web. That directory is what
# actions/upload-pages-artifact publishes (the ci.yml `pages` job) and what
# a local static server must serve under the sub-path matching the base
# href, e.g.:
#
#   mkdir -p ../../build/pages_root/mecari_for_dart
#   cp -R build/web/. ../../build/pages_root/mecari_for_dart/
#   python3 -m http.server 8848 -d ../../build/pages_root
#   # open http://localhost:8848/mecari_for_dart/
#
# Prerequisites: Flutter on PATH; the wasm engine built at the repository
# root (native/scripts/build_web.sh → build/out/web/); the model assets
# populated (example/tool/fetch_models.sh).

set -euo pipefail
cd "$(dirname "$0")/.."

BASE_HREF="/"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --base-href)
      [[ $# -ge 2 ]] || { echo "usage: $0 [--base-href <href>]" >&2; exit 2; }
      BASE_HREF="$2"
      shift 2
      ;;
    *)
      echo "unknown argument: $1" >&2
      echo "usage: $0 [--base-href <href>]" >&2
      exit 2
      ;;
  esac
done

# Missing model assets would silently produce a site that only fails at
# runtime (rootBundle 404s), so fail the build early with the fix.
if [[ ! -f assets/models/mecari_readings_pitch.bin.xz ]]; then
  echo "ERROR: assets/models/ is empty; run example/tool/fetch_models.sh first" >&2
  exit 1
fi

flutter pub get
./tool/prepare_web.sh
flutter build web --release --base-href "$BASE_HREF"

echo "built the Pages site into build/web (base href: $BASE_HREF)"
