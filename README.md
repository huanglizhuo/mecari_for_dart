# mecari_for_dart

Live web demo: <https://huanglizhuo.github.io/mecari_for_dart/>

Dart/Flutter bindings for
[google/mecari](https://github.com/google/mecari) — a Japanese reading,
pronunciation and pitch-accent predictor. Analyze Japanese text and get
hiragana/katakana readings, moras, pitch accents, and fine-grained
kanji-to-pronunciation alignment for furigana (ruby) rendering.

This is an **unofficial** community package. It is not affiliated with
Google, and it is not an official Google product. It wraps native builds of
the upstream engine at revision `00416d6d` (tag
[`models-20261217`](https://github.com/google/mecari/releases/tag/models-20261217)).

## Platforms

| Platform | Minimum | Architectures | Artifacts |
|---|---|---|---|
| Android | API 24 (16 KB page aligned) | arm64, x64 | prebuilt `.so` |
| iOS | 15.0 | arm64 (device), arm64/x64 (simulator) | prebuilt `.dylib` |
| macOS | 12.0 | arm64, x64 | prebuilt `.dylib` |
| Linux | glibc 2.38 (Ubuntu 24.04+, Debian 13, Fedora 39+) | arm64, x64 | prebuilt `.so` |
| Windows | 10 (x64, UCRT) | x64 | prebuilt `.dll` |
| Web | Chrome 95+, Firefox 100+, Safari 15.2+ | wasm32 | prebuilt `.wasm` + `.js` |

Flutter ≥ 3.38 / Dart ≥ 3.10 (the package uses Dart build hooks).

The native libraries and the wasm module are built from the pinned upstream
revision, statically link their C++ runtime on Android/Linux/Windows, and
export only the small `mecari_*` C ABI. See
[`THIRD_PARTY_NOTICES`](THIRD_PARTY_NOTICES) for the components and licenses
of everything that is compiled into them.

## Installation

```bash
dart pub add mecari_for_dart      # Dart
flutter pub add mecari_for_dart   # Flutter
```

No CocoaPods, SPM, Gradle or CMake configuration is needed. On the first
build, the package's build hook downloads the prebuilt
`libmecari_for_dart-<target>.<ext>` (or, on the web, `setup_web` fetches
`mecari_for_dart.js`/`mecari_for_dart.wasm`) from this repository's GitHub
release for the package version and verifies its SHA-256 against the digest
table shipped in the package — so the first build needs network access to
`github.com`; later builds use the local hook cache. Prebuilt binaries are
attached to each published release; for a version that has none, the hook
fails with a message telling you the target and the fix.

<details>
<summary>Offline builds / building the native library yourself</summary>

If you cannot download at build time, or you want to build the engine from
source (requires Docker; see `native/` in the repository), point the hook at
a local build output directory with a *user-define* in **your app's**
`pubspec.yaml`:

```yaml
hooks:
  user_defines:
    mecari_for_dart:
      local_build_dir: path/to/build/out   # contains <target>/libmecari_for_dart.<ext>
```

User-defines are only read from the *root* package's `pubspec.yaml`; the
equivalent entry in `mecari_for_dart`'s own `pubspec.yaml` exists for
developing this package and has no effect on apps that depend on it. The
target names and build scripts are documented in `native/scripts/`
(`build_apple.sh`, `build_android.sh`, `build_linux.sh`,
`build_windows.sh`, `build_web.sh`).
</details>

## Models

Mecari needs at least one model. The models are data files from the upstream
[models-20261217 release](https://github.com/google/mecari/releases/tag/models-20261217)
(license: Apache-2.0, same as upstream; the training data itself is not
open-source, the trained models are). Download only the files you need:

| Model id | File | Compressed | Uncompressed | Purpose |
|---|---|---|---|---|
| `mecari_readings` | `mecari_readings.bin.xz` | 14.3 MiB | 16.5 MiB | Hiragana readings (東京 → とうきょう) |
| `mecari_readings_pitch` | `mecari_readings_pitch.bin.xz` | 24.7 MiB | 28.1 MiB | Readings + pitch accents |
| `mecari_prons` | `mecari_prons.bin.xz` | 14.3 MiB | 16.5 MiB | Katakana pronunciations with choonpu (東京 → とーきょー; particle へ → え) |
| `mecari_prons_pitch` | `mecari_prons_pitch.bin.xz` | 24.7 MiB | 28.0 MiB | Pronunciations + pitch accents |
| `mecari_tenji` | `mecari_tenji.bin.xz` | 12.0 MiB | 14.0 MiB | Braille (tenji) readings |
| `mecari_pron_aligner` | `mecari_pron_aligner.bin` | — | 544 KiB | Fine-grained kanji-to-pronunciation alignment for [furigana](#furigana-alignment-aligntoken) and kanji+reading → pronunciation (not a `MecariModel`; load with `loadPronAligner`) |
| `mecari_foreign_to_kana` | `mecari_foreign_to_kana.bin` | — | 1.8 MiB | Foreign-script → kana conversion for standalone use (embedded in all models except `mecari_tenji`; load with `loadModelById`) |

`.bin.xz` files can be loaded as-is (the engine decompresses them; `loadModel`
also accepts the decompressed `.bin`), but prefer shipping the decompressed
`.bin` when you can: xz decoding dominates the load time — a `.bin` loads
roughly 10× faster with a lower peak memory footprint (`xz -dk <file>.bin.xz`
decompresses one), and APK/IPA/zip packaging compresses app assets anyway.
In Flutter apps, load models with `loadModelAsync`/`loadModelFileAsync`, which
run the load in a background isolate so the UI isolate does not drop frames.

### Distribution: download models on demand

Bundle only the model needed for the initial screen. Keep alternative models out
of the app bundle and download their `.bin.xz` files when selected, verify them
against the release's `SHA256SUMS.txt`, write via a temporary file and rename,
then use `loadModelFileAsync`. The Flutter example implements this pattern with
a cache under the system temporary directory; its only bundled models are
`mecari_readings_pitch.bin` and `mecari_pron_aligner.bin`. Play Asset Delivery
or iOS Background Assets can provide the same on-demand distribution at larger
scales.

GitHub release downloads do not provide CORS headers for browsers. Web apps
should serve decompressed `.bin` alternatives from their own origin, as the
example's `models/` directory does, and load them with `loadModelAsync`.

### Memory: only load the models you need

Every loaded model stays in the engine's native memory until the engine
itself is disposed (readings ≈ 19 MiB, pitch variants ≈ 29 MiB each). Load
only what you use, and when an app moves between models, unload the old one
with `unloadModel` — the model's memory is freed immediately while the
engine stays usable for the remaining models (only the ~1.4 MiB ICU data is
process-wide and never recovered):

```dart
await mecari.loadModelAsync(MecariModel.pronsPitch, bytes);
// later, when the user switches models:
mecari.unloadModel(MecariModel.readings); // false if it was not loaded
```

Unloading, like loading, must not run concurrently with other calls on the
same engine; it throws `StateError` while an async load or async analysis/batch
alignment is in progress and after `dispose`. Existing analyses are unaffected
— dispose them yourself,
before the engine. `unloadModelById` is the `loadModelById` counterpart for
ids beyond the known `MecariModel`s.

The package also ships
`tool/download_models.sh` (inside the pub cache, e.g.
`~/.pub-cache/hosted/pub.dev/mecari_for_dart-<version>/tool/`) which
downloads the whole set into a directory and verifies every SHA-256:

```bash
<path-to-package>/tool/download_models.sh my_models_dir
```

## Usage

A pure-Dart example (macOS/Linux/Windows; on Flutter use assets as shown
below):

```dart
import 'package:mecari_for_dart/mecari_for_dart.dart';

Future<void> main() async {
  final mecari = await Mecari.create();

  // Load one or more models (a model id is the release file's stem).
  mecari.loadModelFile(MecariModel.prons, 'mecari_prons.bin.xz');

  // Required for alignToken()/align() (furigana alignment).
  mecari.loadPronAlignerFile('mecari_pron_aligner.bin');

  final analysis = mecari.analyze('東京へ行く', model: MecariModel.prons);
  for (final token in analysis.tokens) {
    print('${token.surface} → ${token.pronunciation}');
    for (final part in token.pronParts) {
      print('  ${part.pronunciation} '
          'accent=${part.hasAccent ? part.accentType : '-'} '
          'phraseStart=${part.phraseStart}');
    }
  }

  analysis.dispose(); // analyses first; the engine never cascades to them
  mecari.dispose();
}
```

Dispose analyses before the engine. `Mecari.dispose()` and `unloadModel`
never free analyses — an analysis still alive afterwards keeps its native
memory until its (best-effort) finalizer runs, and the C ABI requires an
analysis not to outlive its engine. Finalizers are a safety net only; treat
explicit `dispose` as the release path and nest it in a `finally` like
above.

`analyze()` normalizes the input first (e.g. full-width digits). Each token
has UTF-16 code unit offsets into the **original** input, which are the index
unit used by Dart's `String.substring`:

```dart
final analysis = mecari.analyze('２０人😀', model: MecariModel.readings);
for (final token in analysis.tokens) {
  assert(analysis.text.substring(token.start, token.end) == token.surface);
  print('${token.surface}: [${token.start}, ${token.end})');
}
// ２０: [0, 2), 人: [2, 3), 😀: [3, 5)
```

These offsets remain correct after normalization (full-width digits,
half-width kana, etc.) and for characters outside the BMP. The raw
`origByteBegin`/`origByteEnd` values instead count **UTF-8 bytes** in the
original input; `normByteBegin`/`normByteEnd` count UTF-8 bytes in
`MecariAnalysis.normalizedText`. Use `start`/`end` with Dart string APIs.

In Flutter, bundle the models as assets and load their bytes:

```yaml
# pubspec.yaml
flutter:
  assets:
    - assets/models/
```

```dart
import 'package:flutter/services.dart' show rootBundle;

final model = MecariModel.readingsPitch;
final data = await rootBundle.load('assets/models/${model.fileName}');
mecari.loadModel(model, data.buffer.asUint8List(
    data.offsetInBytes, data.lengthInBytes));

final aligner = await rootBundle.load(
    'assets/models/$pronAlignerFileName'); // 'mecari_pron_aligner.bin'
mecari.loadPronAligner(
    aligner.buffer.asUint8List(aligner.offsetInBytes, aligner.lengthInBytes));
```

(`loadModelFile`/`loadPronAlignerFile` take filesystem paths and are not
available on the web; `loadModel`/`loadPronAligner` with bytes work
everywhere.)

### Pitch accents

Analyses made with a `*_pitch` model carry pitch data:
`MecariAnalysis.hasPitchAccent`, and per pronunciation part
`PronPart.hasAccent` (with the downstep position `accentType`) and
`PronPart.phraseStart` (accent phrase boundaries).

### Furigana alignment (`alignToken`)

With the pronunciation aligner loaded, `alignToken` splits a token's surface
form into spans aligned with pronunciation spans — the base for rendering
ruby annotations — mapping byte spans back to the original input:

```dart
final spans = mecari.alignToken(analysis, 0);
for (final span in spans) {
  print('${span.text} (${span.pronunciation})'
      '${span.isTrivial ? ' — kana, no ruby needed' : ''}');
}
```

`align(surface, pronunciation)` aligns a bare pair. Both accept
`PronCompareOptions` (mode strict/fuzzy/custom, and equivalences such as
`haEqWa`, `heEqE`, `woEqO`, `vowelEqChoonpu`, `fineGrained`, and
`mergeTrivialSpans`) to control how strictly the two strings are matched.

### Utility functions

```dart
mecari.toKatakana('しぇいく');            // シェイク
mecari.splitMoras('きょうと');            // [きょ, う, と]
mecari.countMoras('きょうと');             // 3
mecari.isSpecialPronunciation('sil-s');  // true (∅, *, sil* markers)
mecari.isForeignScript('hello');       // true for non-Japanese script
mecari.upstreamRevision;                 // the engine's git revision
```

### Readings for display

The `readings` models return hiragana. To display a foreign-script word such
as `iPhone` in katakana (as the upstream web demo does), inspect each
`PronPart.isForeignScript` and convert only those parts:

```dart
final reading = token.pronParts
    .where((part) => !mecari.isSpecialPronunciation(part.pronunciation))
    .map((part) => part.isForeignScript
        ? mecari.toKatakana(part.pronunciation)
        : part.pronunciation)
    .join();
// iPhone: あいふぉん (raw) → アイフォン (display)
```

Special pronunciation markers describe absent or unknown sound and should
usually be omitted when displaying or concatenating a reading. The complete
set of canonical markers defined by the pinned engine is:

| Marker | Meaning |
|---|---|
| `sil-s` | Short silence / pause |
| `sil-m` | Medium silence / pause (common on punctuation) |
| `sil-l` | Long silence / pause |
| `sil` | Generic “any silence” constraint |
| `∅` | Empty pronunciation: produce no sound, not even a pause |
| `*` | Unknown pronunciation in a result; any pronunciation as a constraint |

`isSpecialPronunciation` recognizes all six canonical markers. Its native
predicate also accepts any other string beginning with `sil`, so use this
helper to filter parts rather than matching only `sil-s`/`sil-m`/`sil-l`.
The marker check applies to each `PronPart.pronunciation`, before joining the
parts into `MecariToken.pronunciation`.

### Threading and isolates

In Flutter, prefer `analyzeAsync` and `alignAllTokensAsync` for analysis and
batch furigana alignment. On native platforms they run the native work, JSON
decoding, token construction, and offset calculation in a background isolate;
`loadModelAsync` and `loadModelFileAsync` similarly keep model loading off the
UI isolate. On the web these operations run synchronously and return
already-complete futures. `Mecari.create` also prewarms the process-wide ICU
data, off the calling isolate on native platforms.

```dart
final analysis = await mecari.analyzeAsync(
  text,
  model: MecariModel.readingsPitch,
);
final alignments = await mecari.alignAllTokensAsync(analysis);
// Use the results, then dispose the analysis before the engine.
analysis.dispose();
```

Synchronous `analyze`, `alignToken`, and `alignAllTokens` remain useful for
short texts. While an async model load is in progress, every other call throws
`StateError`. While one or more async analyses/batch alignments are pending,
read-only calls and additional async analyses are allowed, but `loadModel`,
`loadModelById`, `loadModelFile`, `loadModelAsync`, `loadModelFileAsync`,
`loadPronAligner`, `loadPronAlignerFile`, `unloadModel`, `unloadModelById`, and
`dispose` throw
`StateError('An async analysis is in progress')`. Calls are not queued or
automatically awaited. A disposed `MecariAnalysis` cannot be batch-aligned;
while `alignAllTokensAsync` is pending, that analysis's `dispose` throws
`StateError('An async alignment is in progress')` instead of freeing its handle.

`Mecari` and `MecariAnalysis` hold native pointers and cannot be passed across
isolates by application code; create, use and dispose them on the same isolate.

### Errors

Native failures are thrown as `MecariException` (`code` is the raw
absl::StatusCode, `message` the engine's message); for example analyzing
before loading the model throws with `Model is not loaded`. Using an engine
or analysis after `dispose()` throws `StateError`.

## Web

```bash
dart run mecari_for_dart:setup_web            # installs mecari_for_dart.js + .wasm into web/
dart run mecari_for_dart:setup_web --out web  # ... into web/ explicitly
```

`setup_web` downloads the pair for the package version from the GitHub
release (SHA-256 verified) or copies them from a local build with `--from
<dir>`. Then load the module when creating the engine (the default
`moduleUrl` is `mecari_for_dart.js` relative to the page):

```dart
final mecari = await Mecari.create(); // looks up mecari_for_dart.js
// or explicitly:
final mecari = await Mecari.create(moduleUrl: 'assets/mecari_for_dart.js');
```

On the web, models must be fetched as bytes and loaded with `loadModel`
(`loadModelFile` is unsupported). Host them **on the same origin** as your
app — the upstream GitHub release files are not served with CORS headers, so
direct `fetch()` of release URLs will not work. The wasm module is 3.7 MB
(1.5 MB gzipped) and embeds its ICU data. Native WebAssembly exceptions
require Chrome 95+, Firefox 100+, or Safari 15.2+.

## Performance & size

Current uncompressed prebuilt artifacts (decimal MB):

| Platform | Artifact sizes |
|---|---|
| Android | arm64 4.41 MB; x64 4.69 MB |
| iOS | device 3.63 MB; simulator arm64 3.64 MB, x64 3.71 MB |
| macOS | arm64 3.67 MB; x64 3.72 MB |
| Linux | arm64 4.62 MB; x64 4.78 MB |
| Windows | x64 4.55 MB |
| Web | wasm 3.69 MB (1.53 MB gzipped); JS 19,161 bytes |

CI checks every native and Web artifact against a per-file budget with 3%
headroom (`tool/check_sizes.sh`).

In Flutter, prefer `analyzeAsync` and `alignAllTokensAsync` so native work and
JSON decoding stay off the UI isolate. Bundle only the model needed initially;
download alternatives on demand with SHA-256 verification as described in
[Models](#models).

For Web hosting, serve `.wasm`, `.js`, and same-origin `.bin` models with
Brotli where available. Use content-hashed asset names with
`Cache-Control: public, max-age=31536000, immutable`; keep un-hashed entry
points short-cached. If the module's hashed name differs from
`mecari_for_dart.js`, pass its URL to `Mecari.create(moduleUrl: ...)` and keep
the loader's wasm reference in sync with the wasm file name.

## Apple privacy manifest (required-reason APIs)

An audit of the Apple binaries (`nm -u` on the five `libmecari_for_dart.dylib`
variants) found exactly one Apple required-reason API category in use:
**file timestamps** (the C `stat()` function, used by ICU's memory-mapping
path and Bazel runfiles handling to read file metadata). No system boot
time, disk space, active keyboard or UserDefaults APIs are referenced.

Dart code assets cannot yet carry a `PrivacyInfo.xcprivacy` inside the
library, so declare the entry in **your app's** privacy manifest
(`ios/Runner/PrivacyInfo.xcprivacy` and `macos/Runner/PrivacyInfo.xcprivacy`):

```xml
<key>NSPrivacyAccessedAPITypes</key>
<array>
  <dict>
    <key>NSPrivacyAccessedAPIType</key>
    <string>NSPrivacyAccessedAPICategoryFileTimestamp</string>
    <key>NSPrivacyAccessedAPITypeReasons</key>
    <array>
      <string>C617.1</string>
    </array>
  </dict>
</array>
```

(C617.1 — file metadata of files inside the app container, e.g. the model
files your app opens.) The example app ships this manifest; see
`example/ios/Runner/PrivacyInfo.xcprivacy` for the complete file including
the standard `NSPrivacyTracking`/`NSPrivacyCollectedDataTypes` keys.

## Example

The [`example/`](example/) app is a Flutter demo for all six platforms
(type Japanese text, get furigana and pitch accents), and is deployed as the
[web demo](https://huanglizhuo.github.io/mecari_for_dart/). It shows the full
loading flow, ruby rendering and copy-to-clipboard.

## License

Apache License 2.0 (see [`LICENSE`](LICENSE)). The prebuilt binaries contain
third-party components (mecari, abseil, protobuf, ICU, re2, marisa-trie,
xz/liblzma, zlib, flatbuffers, libunibreak, gloop, tcmalloc, xxhash, and
statically linked C++ runtimes); their licenses are reproduced in
[`THIRD_PARTY_NOTICES`](THIRD_PARTY_NOTICES). The Mecari models follow
google/mecari's licensing (Apache-2.0).
