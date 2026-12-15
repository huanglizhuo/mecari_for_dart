# Mecari example app

A Flutter app demonstrating `package:mecari_for_dart` on Android, iOS, macOS
and web: pick a Mecari model, type Japanese text, and see furigana (ruby)
with optional pitch-accent markers, replicating the upstream web demo
(https://google.github.io/mecari/) — including its toolbar (trivial-kana
mode, equivalences, pauses, pitch accents) and plain-text copy.

## Setup

Run the steps below once; they are re-runnable and skip finished work.

1. **Build the native libraries** (repository root):

   ```bash
   native/scripts/build_apple.sh   # macOS + iOS
   native/scripts/build_android.sh # Android
   native/scripts/build_web.sh     # wasm for the web
   ```

2. **Fetch the model files** into `assets/models/` (gitignored):

   ```bash
   tool/fetch_models.sh
   ```

3. **Web only:** copy the wasm module into `web/` (gitignored):

   ```bash
   tool/prepare_web.sh
   ```

The app consumes the locally built libraries through the build hook
(`mecari_for_dart.local_build_dir: ../build/out` in `pubspec.yaml`).

## Run

```bash
flutter run -d macos          # or -d <ios-simulator-id> / -d <android-device> / -d chrome
```

On the web the app loads `mecari_for_dart.js` from the page root (step 3
above).

## Test

```bash
flutter test test/ruby_model_test.dart # ruby renderer logic (fakes, fast)
flutter test integration_test -d macos
flutter test integration_test -d <device-id>
```
