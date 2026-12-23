# mecari_for_dart

English | [简体中文](README.zh.md) | [日本語](README.ja.md)

Dart/Flutter bindings for [google/mecari](https://github.com/google/mecari), a Japanese reading, pronunciation
and pitch-accent predictor: hiragana/katakana readings, moras, pitch accents and kanji-to-pronunciation
alignment for furigana (ruby) rendering. **Live demo:**
<https://huanglizhuo.github.io/mecari_for_dart/>

This is an **unofficial** community package, not affiliated with Google and not an official Google product. It
wraps native builds of the upstream engine at revision `00416d6d` (tag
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

Flutter ≥ 3.38 / Dart ≥ 3.10 (the package uses Dart build hooks). The binaries export only the `mecari_*` C ABI;
their components and licenses are listed in [`THIRD_PARTY_NOTICES`](THIRD_PARTY_NOTICES).

## Installation

```bash
dart pub add mecari_for_dart      # Dart
flutter pub add mecari_for_dart   # Flutter
```

No CocoaPods, SPM, Gradle or CMake setup is needed. The first build downloads the prebuilt library for your
target from this repository's GitHub release and verifies its SHA-256 (network access to `github.com` is
required; later builds use the hook cache).

<details>
<summary>Offline builds / building the native library yourself</summary>

To build the engine from source (needs Docker; see `native/scripts/`) or to avoid the download, point the hook
at a local build directory with a *user-define* in **your app's** `pubspec.yaml` (user-defines are only read
from the root package):

```yaml
hooks:
  user_defines:
    mecari_for_dart:
      local_build_dir: path/to/build/out   # contains <target>/libmecari_for_dart.<ext>
```
</details>

## Models

Mecari needs at least one model, a data file from the upstream [models-20261217
release](https://github.com/google/mecari/releases/tag/models-20261217) (Apache-2.0, like upstream). Use
`MecariModel.url` / `pronAlignerUrl` to download a file, or bundle it as an asset:

| Model id | File | Compressed | Uncompressed | Purpose |
|---|---|---|---|---|
| `mecari_readings` | `mecari_readings.bin.xz` | 14.3 MiB | 16.5 MiB | Hiragana readings (東京 → とうきょう) |
| `mecari_readings_pitch` | `mecari_readings_pitch.bin.xz` | 24.7 MiB | 28.1 MiB | Readings + pitch accents |
| `mecari_prons` | `mecari_prons.bin.xz` | 14.3 MiB | 16.5 MiB | Katakana pronunciations with choonpu (東京 → とーきょー; particle へ → え) |
| `mecari_prons_pitch` | `mecari_prons_pitch.bin.xz` | 24.7 MiB | 28.0 MiB | Pronunciations + pitch accents |
| `mecari_tenji` | `mecari_tenji.bin.xz` | 12.0 MiB | 14.0 MiB | Braille (tenji) readings |
| `mecari_pron_aligner` | `mecari_pron_aligner.bin` | — | 544 KiB | Furigana alignment (not a `MecariModel`; load with `loadPronAligner`) |

`.bin.xz` files load as-is, but a decompressed `.bin` (`xz -dk <file>.bin.xz`) loads about 10× faster with a
lower peak memory footprint. On Android, iOS, Linux, and macOS, `loadModelFile` maps a `.bin` read-only, so
the model itself takes no heap memory; the other ways of loading take ≈ 19–29 MiB of native memory per model.
While a mapped model is loaded, never modify or truncate its file in place (this can crash the process):
write a new file and rename it over the old one, and on iOS do not store it with `NSFileProtectionComplete`.
Load only the models you use and `unloadModel` the ones you leave. For apps, bundle only the initial model and download the others on demand,
verified against the release's `SHA256SUMS.txt`; the example app does this. `tool/download_models.sh <dir>`
(in the package) fetches and verifies the whole set.

## Usage

```dart
import 'package:mecari_for_dart/mecari_for_dart.dart';

Future<void> main() async {
  final mecari = await Mecari.create();
  await mecari.loadModelFile(
      MecariModel.readings, MecariModel.readings.fileName);
  await mecari.loadPronAlignerFile(pronAlignerFileName); // needed for furigana

  final analysis = await mecari.analyze(
    '東京へ行く',
    model: MecariModel.readings,
    furigana: true,
  );
  for (final token in analysis.tokens) {
    print('${token.surface} → ${token.pronunciation}');
    for (final span in token.furigana ?? const <AlignedSpan>[]) {
      print('  ${span.text} (${span.pronunciation})'
          '${span.isTrivial ? ' — kana, no ruby needed' : ''}');
    }
  }

  mecari.dispose();
}
```

`furigana: true` fills `MecariToken.furigana` with spans of surface text aligned to their pronunciation; pass
`furiganaOptions: PronCompareOptions(...)` to tune the matching. Results are plain Dart values with nothing to
dispose.

In Flutter, list `assets/models/` under `flutter: assets:` in `pubspec.yaml` and load the bytes
(`loadModelFile` and `loadPronAlignerFile` take file paths and are not available on the web):

```dart
import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;

Future<Uint8List> asset(String name) async {
  final data = await rootBundle.load('assets/models/$name');
  return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}

await mecari.loadModel(MecariModel.readingsPitch,
    await asset(MecariModel.readingsPitch.fileName));
await mecari.loadPronAligner(await asset(pronAlignerFileName));
```

### Pitch accents

With a `*_pitch` model, `analysis.hasPitchAccent` is true and every `PronPart` carries `hasAccent`,
`accentType` (downstep position) and `phraseStart` (accent phrase boundary).

### Token offsets

`analyze()` normalizes the input first (e.g. full-width digits). `MecariToken.start`/`end` are UTF-16 offsets
into the **original** text, so they work with `String.substring`, also after normalization and for characters
outside the BMP:

```dart
final analysis = await mecari.analyze('２０人😀', model: MecariModel.readings);
for (final token in analysis.tokens) {
  assert(analysis.text.substring(token.start, token.end) == token.surface);
}
// ２０: [0, 2), 人: [2, 3), 😀: [3, 5)
```

### Utility functions

```dart
// synchronous, not queued
mecari.toKatakana('しぇいく');            // シェイク
mecari.splitMoras('きょうと');            // [きょ, う, と]
mecari.countMoras('きょうと');             // 3
mecari.isSpecialPronunciation('sil-s');  // true
mecari.isForeignScript('hello');         // true for non-Japanese script
mecari.align('東京', 'とうきょう');        // List<AlignedSpan>, needs the aligner
```

### Special pronunciation markers

`sil-s`, `sil-m`, `sil-l` (pauses), `sil` (any silence), `∅` (no sound) and `*` (unknown) describe absent or
unknown sound. Filter `PronPart.pronunciation` with `isSpecialPronunciation` before joining parts into a
reading (it also accepts any other string starting with `sil`). The `readings` models return hiragana; to show
a foreign-script word such as `iPhone` in katakana, pass the parts with `PronPart.isForeignScript` through
`toKatakana`.

### Threading and errors

Loading, unloading and `analyze` return futures and run through one serial queue in call order; on native
platforms the work happens in a background isolate, so the UI isolate does not drop frames. `dispose()` is
immediate and idempotent (queued work still finishes); using the engine afterwards throws `StateError`. Native
failures throw `MecariException` (`code`, `message`; e.g. analyzing before loading the model reports `Model is
not loaded`). `Mecari` holds native pointers and cannot be passed across isolates.

## Web

```bash
dart run mecari_for_dart:setup_web            # installs mecari_for_dart.js + .wasm into web/ (--out <dir> to change)
```

`setup_web` downloads the pair for the package version from the GitHub release (SHA-256 verified), or copies
them from a local build with `--from <dir>`. `Mecari.create()` loads `mecari_for_dart.js` relative to the
page; pass `moduleUrl:` to change it. Load models as bytes with `loadModel` and host them on the **same
origin** as your app: upstream release files are not served with CORS headers. Serve `.wasm`, `.js` and `.bin`
with Brotli where available.

## Apple privacy manifest

The Apple binaries use one required-reason API category, **file timestamps** (`stat()`, via ICU's memory
mapping). Dart code assets cannot yet carry a `PrivacyInfo.xcprivacy`, so declare it in **your app's**
manifest (`ios/Runner/PrivacyInfo.xcprivacy`, `macos/Runner/PrivacyInfo.xcprivacy`):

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

(C617.1: metadata of files in the app container, e.g. model files; full file: `example/ios/Runner/PrivacyInfo.xcprivacy`.)

## Performance & size

Prebuilt artifacts are 3.6–4.8 MB per native target; the web module is a 3.7 MB wasm (1.5 MB gzipped)
plus 19 KB of JS. CI enforces per-file size budgets (`tool/check_sizes.sh`).

## Example

The [`example/`](example/) Flutter app (all six platforms; furigana and pitch accents) is also the
[web demo](https://huanglizhuo.github.io/mecari_for_dart/).

## License

Apache License 2.0 (see [`LICENSE`](LICENSE)). The prebuilt binaries contain third-party components (mecari,
abseil, protobuf, ICU, re2, marisa-trie, xz/liblzma, zlib, flatbuffers, libunibreak, gloop, tcmalloc, xxhash,
statically linked C++ runtimes); their licenses are in [`THIRD_PARTY_NOTICES`](THIRD_PARTY_NOTICES). The
Mecari models follow google/mecari's licensing (Apache-2.0).
