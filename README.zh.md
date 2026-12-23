# mecari_for_dart

[English](README.md) | 简体中文 | [日本語](README.ja.md)

[google/mecari](https://github.com/google/mecari) 的 Dart/Flutter 绑定。Mecari 是日语读音、发音与声调（pitch accent）预测器：可得到平假名/片假名读音、拍（mora）、声调，以及用于渲染振假名（ふりがな/ルビ）的汉字与发音对齐结果。
**在线演示：** <https://huanglizhuo.github.io/mecari_for_dart/>

本包是**非官方**的社区项目，与 Google 无关，也不是 Google 官方产品。它封装了上游引擎的原生构建，版本为 revision `00416d6d`（标签
[`models-20261217`](https://github.com/google/mecari/releases/tag/models-20261217)）。

## Platforms

| 平台 | 最低版本 | 架构 | 产物 |
|---|---|---|---|
| Android | API 24（16 KB 页对齐） | arm64, x64 | 预编译 `.so` |
| iOS | 15.0 | arm64（真机）, arm64/x64（模拟器） | 预编译 `.dylib` |
| macOS | 12.0 | arm64, x64 | 预编译 `.dylib` |
| Linux | glibc 2.38（Ubuntu 24.04+、Debian 13、Fedora 39+） | arm64, x64 | 预编译 `.so` |
| Windows | 10（x64，UCRT） | x64 | 预编译 `.dll` |
| Web | Chrome 95+、Firefox 100+、Safari 15.2+ | wasm32 | 预编译 `.wasm` + `.js` |

需要 Flutter ≥ 3.38 / Dart ≥ 3.10（本包使用 Dart build hooks）。二进制只导出 `mecari_*` C ABI；其中编译进去的组件及许可证见
[`THIRD_PARTY_NOTICES`](THIRD_PARTY_NOTICES)。

## Installation

```bash
dart pub add mecari_for_dart      # Dart
flutter pub add mecari_for_dart   # Flutter
```

无需配置 CocoaPods、SPM、Gradle 或 CMake。首次构建时，build hook 会从本仓库对应版本的 GitHub release 下载目标平台的预编译库，并校验 SHA-256（需要能访问 `github.com`；之后的构建使用 hook 缓存）。

<details>
<summary>离线构建 / 自行构建原生库</summary>

如需从源码构建引擎（需要 Docker，见 `native/scripts/`）或避免下载，请在**你的应用**的 `pubspec.yaml` 中用 *user-define* 指向本地构建目录（只有根包的 user-define 会被读取）：

```yaml
hooks:
  user_defines:
    mecari_for_dart:
      local_build_dir: path/to/build/out   # contains <target>/libmecari_for_dart.<ext>
```
</details>

## Models

Mecari 至少需要一个模型，即上游
[models-20261217 release](https://github.com/google/mecari/releases/tag/models-20261217)
中的数据文件（Apache-2.0，与上游相同）。可用 `MecariModel.url` / `pronAlignerUrl` 下载，或打包为 asset：

| 模型 id | 文件 | 压缩后 | 解压后 | 用途 |
|---|---|---|---|---|
| `mecari_readings` | `mecari_readings.bin.xz` | 14.3 MiB | 16.5 MiB | 平假名读音（東京 → とうきょう） |
| `mecari_readings_pitch` | `mecari_readings_pitch.bin.xz` | 24.7 MiB | 28.1 MiB | 读音 + 声调 |
| `mecari_prons` | `mecari_prons.bin.xz` | 14.3 MiB | 16.5 MiB | 带长音符的片假名发音（東京 → とーきょー；助词へ → え） |
| `mecari_prons_pitch` | `mecari_prons_pitch.bin.xz` | 24.7 MiB | 28.0 MiB | 发音 + 声调 |
| `mecari_tenji` | `mecari_tenji.bin.xz` | 12.0 MiB | 14.0 MiB | 盲文（点字）读音 |
| `mecari_pron_aligner` | `mecari_pron_aligner.bin` | — | 544 KiB | 振假名对齐（不是 `MecariModel`；用 `loadPronAligner` 加载） |

`.bin.xz` 可直接加载，但解压后的 `.bin`（`xz -dk <file>.bin.xz`）加载速度约快 10 倍，峰值内存也更低。在 Android、iOS、Linux、macOS 上，`loadModelFile` 以只读方式映射 `.bin`，模型本身不占用堆内存；其他加载方式每个模型约占 19–29 MiB 原生内存。映射的模型在加载期间，不要原地修改或截断其文件（可能导致进程崩溃）：请写入新文件后再重命名覆盖；在 iOS 上不要用 `NSFileProtectionComplete` 保护该文件。只加载需要的模型，切换后用 `unloadModel` 卸载不再使用的模型。应用中建议只打包首屏所需的模型，其余按需下载，并用 release 中的 `SHA256SUMS.txt` 校验；示例应用即采用此做法。包内的 `tool/download_models.sh <dir>` 可下载并校验全部文件。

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

`furigana: true` 会把「表层文字与读音对齐后的片段」填入 `MecariToken.furigana`；可用 `furiganaOptions: PronCompareOptions(...)` 调整匹配方式。分析结果是普通的 Dart 值，无需释放。

在 Flutter 中，请在 `pubspec.yaml` 的 `flutter: assets:` 下列出 `assets/models/`，并加载模型字节（`loadModelFile` 与 `loadPronAlignerFile` 接收文件路径，Web 上不可用）：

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

使用 `*_pitch` 模型时，`analysis.hasPitchAccent` 为 true，每个 `PronPart` 带有 `hasAccent`、`accentType`（降调位置）和 `phraseStart`（声调短语边界）。

### Token offsets

`analyze()` 会先对输入做规范化（例如全角数字）。`MecariToken.start`/`end` 是指向**原始**文本的 UTF-16 偏移，可直接用于 `String.substring`；规范化之后以及 BMP 之外的字符同样正确：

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

`sil-s`、`sil-m`、`sil-l`（停顿）、`sil`（任意静音）、`∅`（无声）和 `*`（未知）表示无声或未知的发音。把各部分拼成读音之前，请先用 `isSpecialPronunciation` 过滤 `PronPart.pronunciation`（它也接受任何以 `sil` 开头的字符串）。`readings` 模型返回平假名；若要把 `iPhone` 这类外文单词显示为片假名，请把 `PronPart.isForeignScript` 为 true 的部分交给 `toKatakana` 转换。

### Threading and errors

加载、卸载和 `analyze` 都返回 Future，并按调用顺序通过同一个串行队列执行；原生端的工作在后台 isolate 中进行，不会让 UI isolate 掉帧。`dispose()` 立即生效且幂等（已排队的任务仍会完成），之后再使用引擎会抛出 `StateError`。原生错误抛出为 `MecariException`（`code`、`message`；例如未加载模型就分析会报告 `Model is not loaded`）。`Mecari` 持有原生指针，不能跨 isolate 传递。

## Web

```bash
dart run mecari_for_dart:setup_web            # installs mecari_for_dart.js + .wasm into web/ (--out <dir> to change)
```

`setup_web` 会从 GitHub release 下载与包版本对应的这一对文件（校验 SHA-256），也可用 `--from <dir>` 从本地构建复制。`Mecari.create()` 默认按页面相对路径加载 `mecari_for_dart.js`，可用 `moduleUrl:` 修改。请用 `loadModel` 以字节加载模型，并把模型托管在与应用**同源**的位置：上游 release 文件不带 CORS 头。`.wasm`、`.js` 和 `.bin` 建议尽量启用 Brotli 压缩。

## Apple privacy manifest

Apple 平台的二进制使用了一类 required-reason API：**文件时间戳**（`stat()`，来自 ICU 的内存映射）。Dart code assets 目前还不能携带 `PrivacyInfo.xcprivacy`，请在**你的应用**的 manifest 中声明（`ios/Runner/PrivacyInfo.xcprivacy`、`macos/Runner/PrivacyInfo.xcprivacy`）：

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

（C617.1：读取应用容器内文件的元数据，例如模型文件。）完整文件见 `example/ios/Runner/PrivacyInfo.xcprivacy`。

## Performance & size

每个原生目标的预编译产物为 3.6–4.8 MB；Web 模块为 3.7 MB 的 wasm（gzip 后 1.5 MB）加 19 KB 的 JS。CI 会对每个文件强制检查体积预算（`tool/check_sizes.sh`）。

## Example

[`example/`](example/) 中的 Flutter 应用支持全部六个平台（输入日语文本，得到振假名与声调），并作为
[Web 演示](https://huanglizhuo.github.io/mecari_for_dart/)部署。

## License

Apache License 2.0（见 [`LICENSE`](LICENSE)）。预编译二进制包含第三方组件（mecari、abseil、protobuf、ICU、re2、marisa-trie、xz/liblzma、zlib、flatbuffers、libunibreak、gloop、tcmalloc、xxhash，以及静态链接的 C++ 运行时），其许可证收录于
[`THIRD_PARTY_NOTICES`](THIRD_PARTY_NOTICES)。Mecari 模型遵循 google/mecari 的许可（Apache-2.0）。
