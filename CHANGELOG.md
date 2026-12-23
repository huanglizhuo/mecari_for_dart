## 0.1.1

- `loadModelFile` maps uncompressed `.bin` models read-only on Android, iOS,
  Linux, and macOS instead of copying them to the heap. The model
  (14–28 MiB) no longer counts as dirty memory, and the system can drop and
  re-read its pages under memory pressure. Windows, web, `.bin.xz` files, and
  `loadModel(bytes)` behave as before. No API changes.
- While a `.bin` model is loaded, do not modify or truncate its file in
  place: that can crash the process. To update it, write a new file and
  rename it over the old one. On iOS, do not store it with
  `NSFileProtectionComplete`, which makes it unreadable while the device is
  locked.

## 0.1.0

First stable release. The public API is now a single Future-based surface:
every load, unload, and analysis call is queued automatically, and analysis
results are plain Dart values.

### Breaking changes

| Before (`0.1.0-dev.6`) | Now |
|---|---|
| `loadModel` (sync), `loadModelAsync` | `await loadModel(model, bytes)` |
| `loadModelFile` (sync), `loadModelFileAsync` | `await loadModelFile(model, path)` |
| `loadPronAligner`, `loadPronAlignerFile` (sync) | `await loadPronAligner(bytes)`, `await loadPronAlignerFile(path)` |
| `unloadModel(model)` → `bool` | `await unloadModel(model)` → `Future<bool>` |
| `loadModelById`, `unloadModelById` | removed (use the `MecariModel` enum) |
| `analyze(text, model:)` (sync) and `analyzeAsync` | `await analyze(text, model:, furigana: false, furiganaOptions:)` |
| `alignToken(analysis, i)`, `alignAllTokens`, `alignAllTokensAsync` | `analyze(..., furigana: true)`; read `MecariToken.furigana` (`null` if not aligned) |
| `MecariAnalysis.dispose()` | removed; analyses hold no native memory |
| `MecariToken.normByteBegin/End`, `origByteBegin/End` | removed; use the UTF-16 `start`/`end` |
| `StateError` while async work was pending | calls are queued; only use after `dispose()` throws `StateError('Mecari has been disposed')` |
| `dispose()` threw while async work was pending | `dispose()` is immediate and idempotent; queued work still finishes |

Unchanged and still synchronous: `align`, `toKatakana`, `splitMoras`,
`countMoras`, `isSpecialPronunciation`, `isForeignScript`, `hasModel`,
`hasPronAligner`, `upstreamRevision`. `analyze(furigana: true)` without a
loaded aligner throws `StateError('Pron aligner is not loaded')`.

### Changes

- Upgraded the bundled upstream engine to google/mecari `00416d6d` (tag
  [`models-20261217`](https://github.com/google/mecari/releases/tag/models-20261217)).
  User-visible changes: the Tenji model preserves「いう」(言う/云う/いう),
  corrupted/archaic UniDic entries (よふ/こふ/ろふ) and erroneous Mozc readings
  are excluded, pitch-accent shifting across consecutive invalid moras
  (ん/ー/っ) is fixed, and counter-suffix (助数詞) and number-reading rules
  follow the new upstream data. The model download URL and SHA-256 hashes
  changed to the new release; models from `models-20261212` are no longer the
  pinned default.
- New `MecariModel.url`, `pronAlignerUrl` and `modelsReleaseTag` give the
  download URL of every model file.
- Concurrent calls on one engine no longer throw: they run in call order
  through one serial queue, in a background isolate on native platforms.
- C ABI version 1 → 2 (`mecari_analysis_align_token` removed; per-token
  furigana is computed inside `analyze`). Prebuilt libraries of every platform
  were rebuilt.
- CI builds only the web version of the example app and tests the minimum
  Dart SDK (3.10.0) alongside the current one; `environment.sdk` stays
  `^3.10.0`.
- Slimmer implementation (`lib/` shrank from 2620 to 2048 lines).
- README trimmed, with Simplified Chinese (`README.zh.md`) and Japanese
  (`README.ja.md`) translations.

### Highlights since 0.1.0-dev.1

- Prebuilt, SHA-256-verified libraries for Android, iOS, macOS, Linux,
  Windows, and Web, with no CocoaPods/SPM/Gradle configuration.
- Everything runs in a background isolate on native platforms, so the UI
  isolate stays responsive (a 10,000-character analysis blocks it for a median
  of 36 µs).
- Much lower memory: a retained 10,000-character analysis shrank from ~120 MiB
  to ~1.3 MiB, direct aligned-buffer model loading cut peak process memory
  from ~108 MB to ~48 MB, and `unloadModel` frees a single model.
- Smaller binaries: the macOS arm64 dylib is 3.67 MB (was 4.6 MB), the web JS
  glue 19 KB (was 77 KB); Android ships ThinLTO and identical code folding.
- Web support through `dart run mecari_for_dart:setup_web`, with native
  WebAssembly exceptions (Chrome 95+, Firefox 100+, Safari 15.2+).
- `MecariToken.start`/`end` UTF-16 offsets that work after normalization and
  with emoji, plus documented handling of special-pronunciation markers and
  foreign-script readings.
- Example app (also the live web demo) with furigana and pitch-accent
  rendering on all six platforms; the release APK is 71 MB instead of 143 MB.
- Automatic publishing to pub.dev from GitHub Actions.

## 0.1.0-dev.6

- Added `Mecari.analyzeAsync`, which moves native analysis, JSON decoding,
  token construction, and UTF-16 offset calculation to a background isolate;
  added `alignAllTokens` and `alignAllTokensAsync` for one-call batch furigana
  alignment. A 10,000-character analysis now blocks the native UI isolate by a
  median of 36 µs instead of 224 ms. On the web, async variants run
  synchronously and return completed futures.
- `Mecari.create` now prewarms ICU data (in a background isolate on native
  platforms). Model/aligner changes, model unloading, and engine disposal are
  rejected while async analysis or batch alignment is pending; read-only calls
  and concurrent async analyses remain available. `MecariAnalysis.dispose`
  rejects disposal while its batch alignment is pending.
- Loading an uncompressed readings-pitch model from a file now reads directly
  into an aligned buffer, reducing the measured peak process memory from
  108,675,072 to 48,513,024 bytes. Batch native alignment of a 330-character
  analysis takes 134.3 µs, down from 152.7 µs for per-token calls.
- The Flutter example now analyzes and batch-aligns in the background, lazily
  builds ruby paragraphs, and uses text spans for pitch markers. It bundles
  only the default model and aligner (30 MiB of assets instead of 105 MiB);
  native alternative models are SHA-256-checked downloads cached as files,
  while web alternatives are fetched from the same origin. The release APK is
  71,326,558 bytes instead of 142,567,733 bytes and contains only arm64-v8a
  and x86_64.
- Reduced native binaries by compiling out unused visualization code and the
  embedded-ICU runfiles fallback: the macOS arm64 dylib is 3,672,360 bytes,
  down from 3,838,680 bytes. Android ThinLTO further reduces the arm64
  library from 4,612,184 to 4,419,816 bytes.
- Web builds now use native WebAssembly exceptions and omit the unused
  filesystem. JS glue falls from 76,698 to 19,161 bytes and wasm from
  3,732,289 to 3,691,149 bytes; their combined gzip size falls by 19,891
  bytes. Web requires Chrome 95+, Firefox 100+, or Safari 15.2+.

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
