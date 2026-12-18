## Unreleased

- Added `Mecari.analyzeAsync`, which moves native analysis, JSON decoding,
  token construction, and UTF-16 offset calculation to a background isolate;
  added `alignAllTokens` and `alignAllTokensAsync` for one-call batch furigana
  alignment. On the web, async variants run synchronously and return completed
  futures.
- `Mecari.create` now prewarms ICU data (in a background isolate on native
  platforms). Model/aligner changes, model unloading, and engine disposal are
  rejected while async analysis or batch alignment is pending; read-only calls
  and concurrent async analyses remain available.
- `MecariAnalysis.dispose` throws
  `StateError('An async alignment is in progress')` while batch alignment is
  using that analysis, preventing its native handle from being freed early.
- The Flutter example now analyzes and batch-aligns in the background, lazily
  builds ruby paragraphs, and uses text spans for pitch markers. It bundles
  only the default model and aligner (30 MiB of assets); native alternative
  models are SHA-256-checked downloads cached as files, while web alternatives
  are fetched from the same origin. Android release builds are limited to
  arm64-v8a and x86_64.

## 0.1.0-dev.5

- Significantly lower analysis memory: the native engine no longer
  generates the lattice/accent visualization JSON the Dart API never read,
  cutting a retained 10,000-character analysis from ~33 MiB (readings) /
  ~120 MiB (readingsPitch) to ~1.3 MiB, and the web peak heap for the same
  workload from ~330 MiB to the initial 64 MiB.
- New unload API: `Mecari.unloadModel` and `Mecari.unloadModelById` free a
  single model's memory while the engine stays usable (C ABI
  `mecari_engine_unload_model`, native and web).
- The example app now keeps only the currently selected model loaded
  (unloading the others after a successful switch), releases the previous
  analysis right before re-analyzing instead of overlapping two results,
  and disposes the engine deterministically after a model load settles
  when the page is left mid-load (finalizers are only a fallback).

## 0.1.0-dev.4

- `MecariToken.start` and `MecariToken.end`: the token's position in the
  original input as UTF-16 code unit offsets, so that
  `analysis.text.substring(token.start, token.end) == token.surface`. They
  are resolved once from the engine's UTF-8 byte offsets
  (`origByteBegin`/`origByteEnd`) when the analysis is decoded, and work
  on normalized input (full-width digits, half-width kana, ...) as well as
  on text with surrogate pairs (emoji).
- Documented how to map tokens back to Dart strings, display foreign-script
  readings as katakana, and filter special pronunciation markers (`sil`,
  `sil-s`/`sil-m`/`sil-l`, `∅`, and `*`).
- Expanded native and web position tests to cover CRLF/CR alongside
  normalization, emoji, combining marks, and whitespace, and added coverage
  for foreign-script and special-pronunciation metadata.

## 0.1.0-dev.3

- Android native libraries are about 6% smaller thanks to identical code
  folding at link time (`--icf=all`), with no measurable speed regression.
- Releases are now published automatically to pub.dev by GitHub Actions
  using OIDC; the package API is unchanged.

## 0.1.0-dev.2

- Async model loading: `Mecari.loadModelAsync` and `Mecari.loadModelFileAsync`
  run the load in a background isolate on native platforms (the
  single-threaded web completes synchronously), keeping UI isolates
  responsive. While a load is in progress, other calls on the same engine
  throw `StateError`.
- The example app now bundles and loads the uncompressed `.bin` models (xz
  decoding dominates the model load time) via `loadModelAsync`.
- Smaller native libraries: off-hot-path third-party code (ICU, protobuf,
  re2, libunibreak) is now built with `-Oz` (macOS arm64 dylib 4.6 → 3.8 MB)
  with no measurable analyze/load slowdown.

## 0.1.0-dev.1

First prerelease. Dart/Flutter bindings for [google/mecari](https://github.com/google/mecari)
(Japanese reading, pronunciation and pitch-accent predictor), built on the
upstream revision `994d38ee` (tag `models-20261212`).

- Prebuilt native libraries (downloaded and sha256-verified by the package
  build hook, no CocoaPods/SPM/Gradle configuration):
  - Android API 24+ (arm64, x64, 16 KB page aligned)
  - iOS 15+ (arm64 device; arm64/x64 simulator)
  - macOS 12+ (arm64, x64)
  - Linux glibc 2.38+ (arm64, x64)
  - Windows 10+ x64
  - Web (wasm + JS ES module via `dart run mecari_for_dart:setup_web`)
- `Mecari` engine API: `analyze` (readings/pronunciations/tenji, with pitch
  accent), `loadModel`/`loadModelFile`/`loadModelById`,
  `loadPronAligner`/`loadPronAlignerFile`, `alignToken`/`align`
  (furigana alignment), and the utility functions `toKatakana`,
  `splitMoras`, `countMoras`, `isSpecialPronunciation`, `isForeignScript`.
- Model files are distributed by the upstream
  [models-20261212 release](https://github.com/google/mecari/releases/tag/models-20261212)
  and loaded by the app.
- Example Flutter app (also the live web demo) with furigana and
  pitch-accent rendering on all six platforms.
