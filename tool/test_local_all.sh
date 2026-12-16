#!/usr/bin/env bash
# T19: run the example app's integration test on every target this machine
# can reach, then print a summary table (exit 1 if any target FAILs).
#
#   macos    flutter test integration_test -d macos
#   ios      first booted iPhone simulator (boots one if none is running)
#   android  emulator-5554 (or the first emulator adb reports); uninstalls
#            io.github.huanglizhuo.mecari_example first because the ~200 MB
#            debug APK exceeds the emulator's free storage, and on
#            INSUFFICIENT_STORAGE falls back to the profile-mode
#            `flutter drive` via test_driver/integration_test.dart
#   web      flutter drive -d web-server --browser-name=chrome, using a
#            chromedriver version-matched to the local Chrome (downloaded
#            from Chrome for Testing into .cache/chromedriver/) that this
#            script starts and stops on port 4444
#   linux    in Docker (amd64 container + x64 Flutter SDK, Rosetta on Apple
#            Silicon): Xvfb + flutter test integration_test -d linux
#   windows  SKIP — no Windows on this host; CI builds/tests it (T14)
#
# Prerequisites (checked per target): example assets/models populated
# (example/tool/fetch_models.sh), example/web wasm engine prepared
# (example/tool/prepare_web.sh) and the native libraries in build/out/.
# Full per-target logs go to build/logs/<target>.log.
#
# Usage: tool/test_local_all.sh [--only macos,ios,android,web,linux,windows]
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXAMPLE="$ROOT/example"
LOGDIR="$ROOT/build/logs"
mkdir -p "$LOGDIR"

# This host keeps Flutter off the default PATH.
if ! command -v flutter >/dev/null 2>&1; then
  export PATH="$HOME/tools/flutter/bin:$PATH"
fi
if ! command -v adb >/dev/null 2>&1; then
  export PATH="$HOME/Library/Android/sdk/platform-tools:$PATH"
fi

# The Linux-in-Docker image (tool/linux_flutter.Dockerfile) and the pinned
# Flutter SDK tarball it is built from (sha256 from releases_linux.json).
FLUTTER_VERSION=3.47.8
FLUTTER_SHA256=baf7dcc5a3dbba60fe863bf493a6cf203195621f7786eaa5a1bba02cd0d87dd2
SDK_URL="https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_$FLUTTER_VERSION-stable.tar.xz"
# Fixed name: it is also the `COPY flutter.tar.xz` source in
# tool/linux_flutter.Dockerfile (whose build context is this directory).
SDK_TARBALL="$ROOT/.cache/flutter-sdk/flutter.tar.xz"
LINUX_IMAGE=mecari-for-dart-flutter:local

CHROMEDRIVER_PORT=4444
CHROMEDRIVER_PID=""

RESULTS=""   # "target|status|seconds|note" lines
FAILED=0

record() { # <target> <status> <seconds> [note]
  RESULTS+="$1|$2|$3|${4:-}"$'\n'
  [[ "$2" == FAIL ]] && FAILED=$((FAILED + 1))
}

fmt_seconds() { # <seconds> -> "Xm YYs"
  local s="$1"
  printf '%dm %02ds' $((s / 60)) $((s % 60))
}

# Runs the command in <workdir>, appending combined output to
# build/logs/<name>.log; sets RUN_STATUS and RUN_SECONDS. On failure the log
# tail is printed (the full logs are long: gradle/xcodebuild/flutter).
run_logged() { # <name> <workdir> <command...>
  local name="$1" dir="$2"
  shift 2
  local log="$LOGDIR/$name.log"
  local start=$SECONDS
  echo "+++ $(date '+%Y-%m-%d %H:%M:%S') $*" >>"$log"
  (cd "$dir" && "$@") >>"$log" 2>&1
  RUN_STATUS=$?
  RUN_SECONDS=$((SECONDS - start))
  echo "--- exit $RUN_STATUS after $(fmt_seconds "$RUN_SECONDS")" >>"$log"
  if [[ "$RUN_STATUS" -ne 0 ]]; then
    tail -n 60 "$log"
  fi
  return "$RUN_STATUS"
}

need_file() { # <path> <what-it-is> : prints error and returns 1 if missing
  if [[ ! -f "$1" ]]; then
    echo "ERROR: $2 missing: $1" >&2
    return 1
  fi
  return 0
}

host_arch() { # -> arm64 | x64 (for the build/out/<target> directory names)
  case "$(uname -m)" in
    arm64) echo arm64 ;;
    *) echo x64 ;;
  esac
}

kill_chromedriver() {
  if [[ -n "$CHROMEDRIVER_PID" ]]; then
    kill "$CHROMEDRIVER_PID" 2>/dev/null
    wait "$CHROMEDRIVER_PID" 2>/dev/null
    CHROMEDRIVER_PID=""
  fi
}
trap kill_chromedriver EXIT

# ---------------------------------------------------------------------------
# Targets
# ---------------------------------------------------------------------------

run_macos() {
  echo "[macos] flutter test integration_test -d macos"
  if ! need_file "$ROOT/build/out/macos-$(host_arch)/libmecari_for_dart.dylib" \
    "macOS native library"; then
    record macos FAIL 0 "build/out/macos-$(host_arch)/libmecari_for_dart.dylib missing"
    return
  fi
  if run_logged macos "$EXAMPLE" flutter test integration_test -d macos; then
    record macos PASS "$RUN_SECONDS"
  else
    record macos FAIL "$RUN_SECONDS" "log: build/logs/macos.log"
  fi
}

# Prints the UDID of a usable iPhone simulator: a booted one if present,
# otherwise the first available one (which gets booted). Empty if none.
pick_ios_simulator() {
  local udid
  udid="$(xcrun simctl list devices | grep '(Booted)' | grep 'iPhone' |
    head -n 1 | sed -nE 's/.*\(([0-9A-Fa-f-]{36})\).*/\1/p')"
  if [[ -z "$udid" ]]; then
    udid="$(xcrun simctl list devices available | grep 'iPhone' |
      head -n 1 | sed -nE 's/.*\(([0-9A-Fa-f-]{36})\).*/\1/p')"
    if [[ -n "$udid" ]]; then
      echo "[ios] booting $udid ..." >&2
      xcrun simctl boot "$udid" 2>/dev/null || true
      xcrun simctl bootstatus "$udid" -b >&2
    fi
  fi
  echo "$udid"
}

run_ios() {
  local udid
  udid="$(pick_ios_simulator)"
  if [[ -z "$udid" ]]; then
    record ios SKIP 0 "no iPhone simulator available"
    return
  fi
  if ! need_file "$ROOT/build/out/ios-sim-$(host_arch)/libmecari_for_dart.dylib" \
    "iOS simulator native library"; then
    record ios FAIL 0 "build/out/ios-sim-$(host_arch)/libmecari_for_dart.dylib missing"
    return
  fi
  echo "[ios] flutter test integration_test -d $udid"
  if run_logged ios "$EXAMPLE" flutter test integration_test -d "$udid"; then
    record ios PASS "$RUN_SECONDS"
  else
    record ios FAIL "$RUN_SECONDS" "log: build/logs/ios.log"
  fi
}

run_android() {
  local emu
  emu="$(adb devices 2>/dev/null | awk '/^emulator-/{print $1; exit}')"
  if [[ -z "$emu" ]]; then
    record android SKIP 0 "no Android emulator connected"
    return
  fi
  for abi in arm64 x64; do
    if ! need_file "$ROOT/build/out/android-$abi/libmecari_for_dart.so" \
      "Android $abi native library"; then
      record android FAIL 0 "build/out/android-$abi/libmecari_for_dart.so missing"
      return
    fi
  done
  # The debug APK (~200 MB incl. 94 MB models) does not fit the emulator's
  # free storage, so remove any previous install first.
  echo "[android] adb uninstall io.github.huanglizhuo.mecari_example"
  adb uninstall io.github.huanglizhuo.mecari_example >/dev/null 2>&1 || true

  echo "[android] flutter test integration_test -d $emu"
  if run_logged android "$EXAMPLE" flutter test integration_test -d "$emu"; then
    record android PASS "$RUN_SECONDS"
    return
  fi
  if ! grep -q INSUFFICIENT_STORAGE "$LOGDIR/android.log"; then
    record android FAIL "$RUN_SECONDS" "log: build/logs/android.log"
    return
  fi
  echo "[android] debug install failed (INSUFFICIENT_STORAGE); retrying with flutter drive --profile"
  if run_logged android "$EXAMPLE" flutter drive --profile -d "$emu" \
    --driver=test_driver/integration_test.dart \
    --target=integration_test/app_test.dart; then
    record android PASS "$RUN_SECONDS" "profile drive (INSUFFICIENT_STORAGE fallback)"
  else
    record android FAIL "$RUN_SECONDS" "profile drive fallback failed; log: build/logs/android.log"
  fi
}

# Prints the local Chrome binary path (empty when not found).
chrome_binary() {
  local bin="${CHROME_BIN:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
  [[ -x "$bin" ]] && echo "$bin" || true
}

# Ensures a Chrome-matched chromedriver in .cache/chromedriver/<version>/
# and prints its path.
ensure_chromedriver() { # <chrome-version> <platform: arm64|x64>
  local ver="$1" platform="$2"
  local dir="$ROOT/.cache/chromedriver/$ver"
  local driver="$dir/chromedriver-mac-$platform/chromedriver"
  if [[ -x "$driver" ]]; then
    echo "$driver"
    return 0
  fi
  mkdir -p "$dir"
  local zip="$dir/chromedriver-mac-$platform.zip"
  echo "[web] downloading chromedriver $ver (Chrome for Testing) ..." >&2
  curl -fsSL -o "$zip" \
    "https://storage.googleapis.com/chrome-for-testing-public/$ver/mac-$platform/chromedriver-mac-$platform.zip" ||
    return 1
  unzip -oq "$zip" -d "$dir" || return 1
  rm -f "$zip"
  # macOS quarantines downloaded binaries; chromedriver cannot run with it.
  xattr -dr com.apple.quarantine "$dir" 2>/dev/null || true
  echo "$driver"
}

run_web() {
  local chrome ver platform driver
  chrome="$(chrome_binary)"
  if [[ -z "$chrome" ]]; then
    record web SKIP 0 "Google Chrome not found"
    return
  fi
  for f in mecari_for_dart.js mecari_for_dart.wasm; do
    if [[ ! -f "$EXAMPLE/web/$f" ]]; then
      echo "[web] example/web/$f missing; running example/tool/prepare_web.sh"
      (cd "$EXAMPLE" && ./tool/prepare_web.sh) >>"$LOGDIR/web.log" 2>&1 || {
        record web FAIL 0 "prepare_web.sh failed (build the wasm engine with native/scripts/build_web.sh first)"
        return
      }
    fi
  done
  ver="$("$chrome" --version | sed -nE 's/[^0-9]*([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+).*/\1/p')"
  platform="$(host_arch)"
  if [[ -z "$ver" ]]; then
    record web FAIL 0 "could not parse Chrome version from '$($chrome --version)'"
    return
  fi
  driver="$(ensure_chromedriver "$ver" "$platform")" || {
    record web FAIL 0 "chromedriver $ver download failed (Chrome and Chrome for Testing versions must match)"
    return
  }

  # flutter drive's web-server device needs a WebDriver server on 4444.
  echo "[web] starting chromedriver on port $CHROMEDRIVER_PORT"
  "$driver" --port="$CHROMEDRIVER_PORT" >>"$LOGDIR/web-chromedriver.log" 2>&1 &
  CHROMEDRIVER_PID=$!
  local i ready=0
  for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    if curl -fsS "http://127.0.0.1:$CHROMEDRIVER_PORT/status" >/dev/null 2>&1; then
      ready=1
      break
    fi
    sleep 0.5
  done
  if [[ "$ready" -ne 1 ]]; then
    kill_chromedriver
    record web FAIL 0 "chromedriver did not come up on port $CHROMEDRIVER_PORT (log: build/logs/web-chromedriver.log)"
    return
  fi

  echo "[web] flutter drive -d web-server --browser-name=chrome"
  if run_logged web "$EXAMPLE" flutter drive -d web-server \
    --browser-name=chrome \
    --driver=test_driver/integration_test.dart \
    --target=integration_test/app_test.dart; then
    record web PASS "$RUN_SECONDS"
  else
    record web FAIL "$RUN_SECONDS" "log: build/logs/web.log"
  fi
  kill_chromedriver
}

run_linux() {
  if ! command -v docker >/dev/null 2>&1; then
    record linux SKIP 0 "docker not available"
    return
  fi
  if ! docker info >/dev/null 2>&1; then
    record linux SKIP 0 "docker daemon not running"
    return
  fi
  if ! need_file "$ROOT/build/out/linux-x64/libmecari_for_dart.so" \
    "linux-x64 native library"; then
    record linux FAIL 0 "build/out/linux-x64/libmecari_for_dart.so missing"
    return
  fi

  # Pinned Flutter SDK tarball (the image build context).
  if [[ ! -f "$SDK_TARBALL" ]] ||
    [[ "$(shasum -a 256 "$SDK_TARBALL" 2>/dev/null | awk '{print $1}')" != "$FLUTTER_SHA256" ]]; then
    echo "[linux] downloading Flutter SDK $FLUTTER_VERSION (linux) ..."
    mkdir -p "$(dirname "$SDK_TARBALL")"
    curl -fsSL -o "$SDK_TARBALL" "$SDK_URL" || {
      record linux FAIL 0 "Flutter SDK download failed"
      return
    }
    if [[ "$(shasum -a 256 "$SDK_TARBALL" | awk '{print $1}')" != "$FLUTTER_SHA256" ]]; then
      record linux FAIL 0 "Flutter SDK sha256 mismatch (expected $FLUTTER_SHA256)"
      return
    fi
  fi

  if ! docker image inspect "$LINUX_IMAGE" >/dev/null 2>&1; then
    echo "[linux] building Docker image $LINUX_IMAGE (one-time) ..."
    if ! run_logged linux-docker-build "$ROOT" docker build \
      --platform linux/amd64 \
      -f "$ROOT/tool/linux_flutter.Dockerfile" \
      -t "$LINUX_IMAGE" "$(dirname "$SDK_TARBALL")"; then
      record linux FAIL "$RUN_SECONDS" "docker image build failed (log: build/logs/linux-docker-build.log)"
      return
    fi
  fi

  # x64 container on Apple-Silicon hosts runs via Rosetta (no arm64-host
  # Flutter SDK exists); the app links the linux-x64 library via the build
  # hook's local_build_dir.
  #
  # - The repo is mounted READ-ONLY and copied to /tmp first: the host's
  #   .dart_tool/package_config.json embeds macOS pub-cache paths, so the
  #   container regenerates its own (same pattern as
  #   native/scripts/test_linux.sh).
  # - Xvfb is started manually, double-forked ((setsid ... &)) so it is
  #   orphaned immediately: xvfb-run's SIGUSR1 readiness handshake never
  #   fires from a translated (Rosetta) Xvfb, and a plain `Xvfb &` child
  #   of the flutter tool delivered a late USR1 that interrupted the tool's
  #   sendfile-based asset copies (Dart file_linux.cc dies on EINTR). As an
  #   orphan its parent PID is gone, so no signal can reach the tool; the X
  #   socket itself appears fine, so readiness = waiting for the socket.
  echo "[linux] docker: copy to /tmp + Xvfb + flutter test integration_test -d linux"
  if run_logged linux "$ROOT" docker run --rm \
    --platform linux/amd64 \
    -v "$ROOT:/repo:ro" \
    -e CI=true \
    -e PUB_CACHE=/tmp/pub-cache \
    "$LINUX_IMAGE" \
    sh -c 'set -e
      rm -rf /tmp/work
      mkdir -p /tmp/work/build/out /tmp/work/example
      cp -r /repo/pubspec.yaml /repo/analysis_options.yaml /repo/lib /repo/hook /tmp/work/
      cp -r /repo/example/pubspec.yaml /repo/example/pubspec.lock /repo/example/.metadata /tmp/work/example/
      cp -r /repo/example/lib /repo/example/integration_test /repo/example/test_driver /tmp/work/example/
      cp -r /repo/example/linux /repo/example/assets /tmp/work/example/
      cp -r /repo/build/out/linux-x64 /tmp/work/build/out/
      cd /tmp/work/example
      flutter pub get
      (setsid Xvfb :99 -screen 0 1280x1024x24 -nolisten tcp >/tmp/xvfb.log 2>&1 &)
      for i in $(seq 1 100); do if [ -S /tmp/.X11-unix/X99 ]; then break; fi; sleep 0.2; done
      sleep 2
      export DISPLAY=:99
      exec flutter test integration_test -d linux'; then
    record linux PASS "$RUN_SECONDS" "docker (linux-x64 via Rosetta)"
  else
    record linux FAIL "$RUN_SECONDS" "log: build/logs/linux.log"
  fi
}

run_windows() {
  # Windows apps cannot be built or run on macOS; CI (T14) does
  # `flutter build windows` on windows-latest. The generated example/windows/
  # scaffolding is committed; the prebuilt DLL is verified here.
  local dll="$ROOT/build/out/windows-x64/libmecari_for_dart.dll"
  if [[ -f "$dll" ]]; then
    record windows SKIP 0 "not runnable on macOS (CI builds it); prebuilt DLL verified: $(basename "$dll")"
  else
    record windows SKIP 0 "not runnable on macOS (CI builds it); NOTE: $dll missing"
  fi
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

ONLY=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --only)
      [[ $# -ge 2 ]] || { echo "usage: $0 [--only macos,ios,android,web,linux,windows]" >&2; exit 2; }
      ONLY="${2//,/ }"
      shift 2
      ;;
    *)
      echo "unknown argument: $1" >&2
      echo "usage: $0 [--only macos,ios,android,web,linux,windows]" >&2
      exit 2
      ;;
  esac
done
want() { [[ -z "$ONLY" ]] || [[ " $ONLY " == *" $1 "* ]]; }

# Preflight: the models bundled as example assets (T12).
if [[ ! -f "$EXAMPLE/assets/models/mecari_readings.bin.xz" ]]; then
  echo "preflight: example/assets/models empty; running example/tool/fetch_models.sh"
  "$EXAMPLE/tool/fetch_models.sh" >>"$LOGDIR/preflight.log" 2>&1 || {
    echo "ERROR: model download failed (log: build/logs/preflight.log)" >&2
    exit 1
  }
fi

START=$SECONDS
if [[ "$(uname)" == Darwin ]]; then
  want macos && run_macos
  want ios && run_ios
  want android && run_android
  want web && run_web
else
  want macos && record macos SKIP 0 "macOS only"
  want ios && record ios SKIP 0 "macOS only"
  want android && record android SKIP 0 "macOS only (adb/emulator setup assumed)"
fi
want linux && run_linux
want windows && run_windows

echo
echo "=================== summary ($(fmt_seconds $((SECONDS - START)))) ==================="
printf '%-10s %-6s %-10s %s\n' target status time note
while IFS='|' read -r target status seconds note; do
  [[ -n "$target" ]] || continue
  printf '%-10s %-6s %-10s %s\n' "$target" "$status" "$(fmt_seconds "$seconds")" "$note"
done <<<"$RESULTS"
passed=$(grep -c '|PASS|' <<<"$RESULTS" || true)
skipped=$(grep -c '|SKIP|' <<<"$RESULTS" || true)
echo "======================================================"
echo "$passed passed, $FAILED failed, $skipped skipped — logs in $LOGDIR"

exit "$([[ "$FAILED" -eq 0 ]] && echo 0 || echo 1)"
