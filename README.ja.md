# mecari_for_dart

[English](README.md) | [简体中文](README.zh.md) | 日本語

[google/mecari](https://github.com/google/mecari) の Dart/Flutter バインディングです。Mecari は日本語の読み・発音・アクセントの予測器で、ひらがな/カタカナの読み、モーラ、アクセント、そしてふりがな（ルビ）表示のための漢字と発音のアライメントを取得できます。
**ライブデモ:** <https://huanglizhuo.github.io/mecari_for_dart/>

本パッケージは**非公式**のコミュニティ製で、Google とは関係がなく、Google の公式プロダクトでもありません。上流エンジンのネイティブビルド（revision `00416d6d`、タグ
[`models-20261217`](https://github.com/google/mecari/releases/tag/models-20261217)）をラップしています。

## Platforms

| プラットフォーム | 最低バージョン | アーキテクチャ | 成果物 |
|---|---|---|---|
| Android | API 24（16 KB ページアライン） | arm64, x64 | ビルド済み `.so` |
| iOS | 15.0 | arm64（実機）, arm64/x64（シミュレータ） | ビルド済み `.dylib` |
| macOS | 12.0 | arm64, x64 | ビルド済み `.dylib` |
| Linux | glibc 2.38（Ubuntu 24.04+、Debian 13、Fedora 39+） | arm64, x64 | ビルド済み `.so` |
| Windows | 10（x64、UCRT） | x64 | ビルド済み `.dll` |
| Web | Chrome 95+、Firefox 100+、Safari 15.2+ | wasm32 | ビルド済み `.wasm` + `.js` |

Flutter ≥ 3.38 / Dart ≥ 3.10 が必要です（本パッケージは Dart の build hooks を使用します）。バイナリがエクスポートするのは `mecari_*` の C ABI のみで、コンパイルされているコンポーネントとそのライセンスは
[`THIRD_PARTY_NOTICES`](THIRD_PARTY_NOTICES) にまとめています。

## Installation

```bash
dart pub add mecari_for_dart      # Dart
flutter pub add mecari_for_dart   # Flutter
```

CocoaPods、SPM、Gradle、CMake の設定は不要です。初回ビルド時に、build hook がこのリポジトリの該当バージョンの GitHub release からターゲット向けのビルド済みライブラリをダウンロードし、SHA-256 を検証します（`github.com` へのネットワークアクセスが必要です。以降のビルドでは hook のキャッシュを使います）。

<details>
<summary>オフラインビルド / ネイティブライブラリを自分でビルドする場合</summary>

エンジンをソースからビルドする場合（Docker が必要です。`native/scripts/` を参照）や、ダウンロードを避けたい場合は、**アプリ側**の `pubspec.yaml` に *user-define* を書いてローカルのビルドディレクトリを指定します（user-define はルートパッケージのものだけが読み込まれます）。

```yaml
hooks:
  user_defines:
    mecari_for_dart:
      local_build_dir: path/to/build/out   # contains <target>/libmecari_for_dart.<ext>
```
</details>

## Models

Mecari には少なくとも 1 つのモデルが必要です。モデルは上流の
[models-20261217 release](https://github.com/google/mecari/releases/tag/models-20261217)
にあるデータファイルです（上流と同じ Apache-2.0）。`MecariModel.url` / `pronAlignerUrl` でダウンロードするか、asset として同梱してください。

| モデル id | ファイル | 圧縮時 | 展開後 | 用途 |
|---|---|---|---|---|
| `mecari_readings` | `mecari_readings.bin.xz` | 14.3 MiB | 16.5 MiB | ひらがなの読み（東京 → とうきょう） |
| `mecari_readings_pitch` | `mecari_readings_pitch.bin.xz` | 24.7 MiB | 28.1 MiB | 読み + アクセント |
| `mecari_prons` | `mecari_prons.bin.xz` | 14.3 MiB | 16.5 MiB | 長音符つきのカタカナ発音（東京 → とーきょー、助詞へ → え） |
| `mecari_prons_pitch` | `mecari_prons_pitch.bin.xz` | 24.7 MiB | 28.0 MiB | 発音 + アクセント |
| `mecari_tenji` | `mecari_tenji.bin.xz` | 12.0 MiB | 14.0 MiB | 点字の読み |
| `mecari_pron_aligner` | `mecari_pron_aligner.bin` | — | 544 KiB | ふりがなのアライメント用（`MecariModel` ではありません。`loadPronAligner` で読み込みます） |

`.bin.xz` はそのまま読み込めますが、展開済みの `.bin`（`xz -dk <file>.bin.xz`）のほうが約 10 倍速く読み込め、ピークメモリも少なくなります。Android・iOS・Linux・macOS では `loadModelFile` が `.bin` を読み取り専用でマップするため、モデル本体はヒープメモリを消費しません。その他の読み込み方法では 1 モデルあたりネイティブメモリ約 19〜29 MiB を使います。マップしたモデルの読み込み中は、ファイルをその場で書き換えたり切り詰めたりしないでください（プロセスがクラッシュすることがあります）。更新するときは新しいファイルに書き込んでからリネームで置き換え、iOS では `NSFileProtectionComplete` を付けて保存しないでください。使うモデルだけを読み込み、使い終わったモデルは `unloadModel` で解放してください。アプリでは最初の画面に必要なモデルだけを同梱し、残りは必要になったときにダウンロードして、release の `SHA256SUMS.txt` で検証することをおすすめします。サンプルアプリもこの方式です。パッケージ内の `tool/download_models.sh <dir>` を使うと、すべてのファイルをダウンロードして検証できます。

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

`furigana: true` を指定すると、表層文字と読みをアライメントした区間が `MecariToken.furigana` に入ります。照合の厳しさは `furiganaOptions: PronCompareOptions(...)` で調整できます。結果は通常の Dart の値で、解放の必要はありません。

Flutter では、`pubspec.yaml` の `flutter: assets:` に `assets/models/` を追加し、モデルのバイト列を読み込みます（`loadModelFile` と `loadPronAlignerFile` はファイルパスを受け取るため、Web では使えません）。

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

`*_pitch` モデルを使うと `analysis.hasPitchAccent` が true になり、各 `PronPart` に `hasAccent`、`accentType`（下がり目の位置）、`phraseStart`（アクセント句の境界）が入ります。


### Token offsets

`analyze()` はまず入力を正規化します（全角数字など）。`MecariToken.start`/`end` は**元の**テキストに対する UTF-16 オフセットなので、そのまま `String.substring` に使えます。正規化後も、BMP 外の文字でも正しい値になります。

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

`sil-s`、`sil-m`、`sil-l`（ポーズ）、`sil`（任意の無音）、`∅`（無音）、`*`（不明）は、音がない、または不明であることを表します。各パートをつなげて読みにする前に、`PronPart.pronunciation` を `isSpecialPronunciation` で除外してください（`sil` で始まる他の文字列も true になります）。`readings` モデルはひらがなを返します。`iPhone` のような外来文字の単語をカタカナで表示したい場合は、`PronPart.isForeignScript` が true のパートを `toKatakana` に通してください。

### Threading and errors

読み込み、アンロード、`analyze` は Future を返し、呼び出し順に 1 本の直列キューで実行されます。ネイティブ環境では処理がバックグラウンドの isolate で行われるため、UI isolate のフレーム落ちを防げます。`dispose()` は即座に反映される冪等な操作で（キュー済みの処理は最後まで実行されます）、その後にエンジンを使うと `StateError` になります。ネイティブ側の失敗は `MecariException`（`code`、`message`）として投げられ、たとえばモデルを読み込む前に解析すると `Model is not loaded` が報告されます。`Mecari` はネイティブポインタを保持するため、isolate 間で受け渡すことはできません。

## Web

```bash
dart run mecari_for_dart:setup_web            # installs mecari_for_dart.js + .wasm into web/ (--out <dir> to change)
```

`setup_web` は、パッケージのバージョンに対応するファイル一式を GitHub release からダウンロードして（SHA-256 を検証）配置します。`--from <dir>` を指定すればローカルビルドからコピーもできます。`Mecari.create()` は既定でページからの相対パスで `mecari_for_dart.js` を読み込みます。変更するには `moduleUrl:` を指定してください。モデルは `loadModel` にバイト列として渡し、アプリと**同一オリジン**で配信してください。上流の release ファイルには CORS ヘッダーが付いていません。`.wasm`、`.js`、`.bin` は可能であれば Brotli で配信することをおすすめします。

## Apple privacy manifest

Apple 向けバイナリは、required-reason API のうち**ファイルのタイムスタンプ**（ICU のメモリマッピングによる `stat()`）を 1 カテゴリだけ使用しています。Dart の code assets はまだ `PrivacyInfo.xcprivacy` を持てないため、**アプリ側**の manifest（`ios/Runner/PrivacyInfo.xcprivacy`、`macos/Runner/PrivacyInfo.xcprivacy`）に宣言してください。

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

（C617.1: アプリコンテナ内のファイル、たとえばモデルファイルのメタデータの参照。）完全なファイルは `example/ios/Runner/PrivacyInfo.xcprivacy` を参照してください。

## Performance & size

ビルド済み成果物はネイティブターゲットごとに 3.6〜4.8 MB です。Web モジュールは 3.7 MB の wasm（gzip で 1.5 MB）と 19 KB の JS です。CI ではファイルごとのサイズ予算を検査しています（`tool/check_sizes.sh`）。

## Example

[`example/`](example/) の Flutter アプリは 6 つすべてのプラットフォームで動作します（日本語を入力すると、ふりがなとアクセントが表示されます）。
[Web デモ](https://huanglizhuo.github.io/mecari_for_dart/)としても公開されています。

## License

Apache License 2.0（[`LICENSE`](LICENSE) を参照）。ビルド済みバイナリにはサードパーティのコンポーネント（mecari、abseil、protobuf、ICU、re2、marisa-trie、xz/liblzma、zlib、flatbuffers、libunibreak、gloop、tcmalloc、xxhash、静的リンクされた C++ ランタイム）が含まれており、そのライセンスは
[`THIRD_PARTY_NOTICES`](THIRD_PARTY_NOTICES) に収録しています。Mecari のモデルは google/mecari のライセンス（Apache-2.0）に従います。
