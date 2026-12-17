# dev4 report

## Status: DONE

## Summary

已完成 `0.1.0-dev.4` 发版准备。

- 审查了 `MecariAnalysis._resolveUtf16Offsets`：它在 analysis 解码时用单次 UTF-8/UTF-16 游标换算所有 token，包括规范化原文、surrogate pair、lone surrogate 的编码口径；无需修改实现。新增 CRLF/CR 与前导 CRLF、emoji、全角数字和半角片假名混合用例，参数化位置用例由 35 个增至 37 个。VM 与 web（dart2js、dart2wasm）均满足 `analysis.text.substring(start, end) == surface`、顺序、不重叠和 whitespace 不变式。
- README 增加 `start/end` 示例，以及与原/规范化文本 UTF-8 byte offset 的区别；补齐 API dartdoc。`dart doc` 为 0 warning、0 error。
- 外文词：引擎在 `mecari_web_demo_core.cc:192-203` 按 token 设置每个 `PronPart.isForeignScript`；新增 `iPhone` 测试，确认原始读音 `あいふぉん` 经 `toKatakana` 为 `アイフォン`。README 给出逐 part 转换示例，无需新 API。
- 特殊读音：根据 `special_prons.h:24-39` 和 `mcorpus/README.md:96-106`，完整 canonical 集合为 `sil`、`sil-s`、`sil-m`、`sil-l`、`∅`、`*`。`sil-s/m/l` 分别为短/中/长停顿，`sil` 为任意长度停顿约束，`∅` 为完全无声音（连停顿也没有），`*` 在结果中表示未知、在约束中表示任意读音。原生判定同时接受任何以 `sil` 开头的字符串；测试与 README 均覆盖这一点。
- Android Pixel_9_Pro 模拟器 profile 首次 `create + loadModelFile` 为 **63.675 ms**，三次中位数 **63.675 ms**；20 句后的 RSS 增量中位数 **26.422 MiB**。均达标，因此没有修改加载路径，也没有 native 改动或 CI 重编需求。
- 版本已同步更新为 `0.1.0-dev.4`：`pubspec.yaml`、`lib/src/release_info.dart`、`CHANGELOG.md`。未修改 `lib/src/native_hashes.dart`。

## Files changed

- `CHANGELOG.md` — 将 Unreleased 收为 `0.1.0-dev.4`，补齐文档和测试改动。
- `README.md` — UTF-16 位置、外文词片假名显示和特殊读音过滤说明。
- `lib/src/mecari_base.dart` — 完整说明 `isSpecialPronunciation` 的判定与 canonical 标记。
- `lib/src/types.dart` — 补充 `PronPart.isForeignScript` 语义及 UTF-8 offset 单位。
- `lib/src/release_info.dart` — `packageVersion` 更新为 `0.1.0-dev.4`。
- `pubspec.yaml` — 版本更新为 `0.1.0-dev.4`。
- `test/mecari_test.dart` — 外文词逐 part 标记/片假名转换和全部特殊标记测试。
- `test/token_positions_test.dart` — 新增两个 CRLF/CR 混合位置用例。
- `docs/tasks/reports/dev4.md` — 本报告。

未改动 `native/`、`third_party/`、`hook/`、`lib/src/native_hashes.dart` 或 example 源码。为本地验证，从主 checkout 的既有缓存复制了模型和预编译库到本 worktree 的 gitignored `.cache/`、`build/`；example 模型也只写入 gitignored `example/assets/models/`。`flutter pub get` 引起的 `example/pubspec.lock` path 版本变化已恢复，最终无 diff。

## Acceptance commands

本地命令使用 `/Users/lizhuo/tools/flutter/bin` 中的 Dart 3.13.7 / Flutter 3.47.8。所有下列成功命令 exit code 均为 0。

### 1. 改版本号前

| 命令 | exit | 输出摘要 |
|---|---:|---|
| `dart analyze` | 0 | `No issues found!` |
| `dart test -x stress` | 0 | `+120: All tests passed!`；20 句、283 个 fixture token 切分与读音差异均为 0 |
| `dart test -t stress` | 0 | `+1: All tests passed!`；RSS `345145344 → 351830016` bytes，增长 **6684672 bytes（6.375 MiB）** |
| `cd example && flutter analyze` | 0 | `No issues found!` |
| `tool/test_web.sh` | 0 | Chrome dart2js `+61: All tests passed!`；dart2wasm `+61: All tests passed!` |
| `dart doc --output=build/dartdoc` | 0 | `Found 0 warnings and 0 errors.` |

实际执行时测试用 `perl -e 'alarm 600; exec @ARGV' <命令>` 包裹；没有超时。`dart test` / Flutter 测试始终串行运行。

### 2. 三平台加载耗时和 RSS

设备：macOS 26.7 主机、iPhone 17e iOS 27.2 模拟器、Pixel_9_Pro Android 模拟器。模型均为同一个 17,265,192-byte `mecari_readings.bin`。每次 `flutter drive` 都启动新 app 进程，并将 asset 写入新的临时文件后测试。原始日志在 gitignored `build/dev4/`。

成功命令（各平台循环 3 次）：

```bash
flutter drive --profile -d macos \
  --driver=test_driver/integration_test.dart \
  --target=integration_test/probe_test.dart
flutter drive -d 035A92DC-C379-4E34-9BB9-D0B775DEC295 \
  --driver=test_driver/integration_test.dart \
  --target=integration_test/probe_test.dart
flutter drive --profile -d emulator-5554 \
  --driver=test_driver/integration_test.dart \
  --target=integration_test/probe_test.dart
```

9 次均 exit 0，均输出 `All tests passed!` 和一条 `PROBE`。耗时单位 ms：

| 平台（模式） | 指标 | 第 1 次 | 第 2 次 | 第 3 次 | 中位数 |
|---|---|---:|---:|---:|---:|
| macOS（profile） | create + loadModelFile | 35.126 | 70.194 | 68.408 | **68.408** |
| macOS（profile） | loadModelFile | 30.495 | 30.340 | 29.717 | 30.340 |
| macOS（profile） | loadModelAsync | 12.182 | 11.780 | 11.666 | 11.780 |
| macOS（profile） | 单句 analyze 均值 | 0.724 | 0.716 | 0.764 | 0.724 |
| iOS 模拟器（debug） | create + loadModelFile | 60.424 | 55.400 | 59.562 | **59.562** |
| iOS 模拟器（debug） | loadModelFile | 42.078 | 38.277 | 40.655 | 40.655 |
| iOS 模拟器（debug） | loadModelAsync | 22.183 | 17.013 | 19.526 | 19.526 |
| iOS 模拟器（debug） | 单句 analyze 均值 | 1.723 | 1.554 | 1.706 | 1.706 |
| Android 模拟器（profile） | create + loadModelFile | **63.675** | 60.934 | 67.092 | **63.675** |
| Android 模拟器（profile） | loadModelFile | 52.544 | 50.520 | 57.916 | 52.544 |
| Android 模拟器（profile） | loadModelAsync | 19.844 | 20.328 | 36.530 | 20.328 |
| Android 模拟器（profile） | 单句 analyze 均值 | 0.929 | 0.949 | 1.461 | 0.949 |

RSS 单位 MiB：

| 平台（模式） | 指标 | 第 1 次 | 第 2 次 | 第 3 次 | 中位数 |
|---|---|---:|---:|---:|---:|
| macOS（profile） | 加载前 | 169.047 | 169.375 | 169.094 | 169.094 |
| macOS（profile） | 加载后 | 196.891 | 197.141 | 196.984 | 196.984 |
| macOS（profile） | 20 句后 | 198.938 | 199.250 | 199.062 | 199.062 |
| macOS（profile） | 加载增量 | 27.844 | 27.766 | 27.891 | 27.844 |
| macOS（profile） | 20 句后增量 | 29.891 | 29.875 | 29.969 | **29.891** |
| iOS 模拟器（debug） | 加载前 | 350.734 | 349.375 | 350.719 | 350.719 |
| iOS 模拟器（debug） | 加载后 | 373.219 | 371.344 | 372.734 | 372.734 |
| iOS 模拟器（debug） | 20 句后 | 374.422 | 373.562 | 373.859 | 373.859 |
| iOS 模拟器（debug） | 加载增量 | 22.484 | 21.969 | 22.016 | 22.016 |
| iOS 模拟器（debug） | 20 句后增量 | 23.688 | 24.188 | 23.141 | **23.688** |
| Android 模拟器（profile） | 加载前 | 210.176 | 209.031 | 208.418 | 209.031 |
| Android 模拟器（profile） | 加载后 | 235.055 | 233.953 | 233.512 | 233.953 |
| Android 模拟器（profile） | 20 句后 | 236.555 | 235.453 | 235.012 | 235.453 |
| Android 模拟器（profile） | 加载增量 | 24.879 | 24.922 | 25.094 | 24.922 |
| Android 模拟器（profile） | 20 句后增量 | 26.379 | 26.422 | 26.594 | **26.422** |

结论：三平台 `create + loadModelFile` 的每次结果和中位数均 ≤100 ms，20 句后 RSS 增量均 ≤40 MiB。2a 不改代码，也不引入 mmap 或减少拷贝的优化。

### 3. 改版本号后

| 命令 | exit | 输出摘要 |
|---|---:|---|
| `dart analyze` | 0 | `No issues found!` |
| `dart format --output=none --set-exit-if-changed lib test` | 0 | `Formatted 22 files (0 changed)` |
| `git diff --stat` | 0 | 8 个既有文件，`113 insertions(+), 16 deletions(-)` |
| `git diff --check` | 0 | 无输出 |
| `git ls-files -d` | 0 | 无输出 |
| `git status --short` | 0 | 只有本报告列出的 8 个既有修改文件；报告文件为新增 untracked |
| `pgrep -fl 'flutter_tester.*dev4'` | 1 | 无本 worktree 的孤儿 `flutter_tester`；未触碰其他 checkout 的进程 |

改版本号后没有运行会触发 dev.4 release 下载的测试或探针。

## 给验收人的发版清单

前提：先把本 worktree 的改动提交并合入本地/远端 `main`，确认三处版本均为 `0.1.0-dev.4`。以下命令由验收人执行；本任务未执行任何 commit、push、tag、workflow 或 release 命令。

1. Push 并运行完整 CI（RELEASING.md 第 1–2 步）：

```bash
git push origin main
gh workflow run ci.yml --ref main -f full=true -f examples=true
CI_RUN=$(gh run list --workflow=ci.yml --branch main --event workflow_dispatch --limit 1 --json databaseId --jq '.[0].databaseId')
gh run watch "$CI_RUN" --exit-status
```

2. 可选 rehearsal（会按 RELEASING.md 部署 Pages；不需要时可跳过）：

```bash
gh workflow run release.yml --ref main
DRY_RUN=$(gh run list --workflow=release.yml --branch main --event workflow_dispatch --limit 1 --json databaseId --jq '.[0].databaseId')
gh run watch "$DRY_RUN" --exit-status
gh run download "$DRY_RUN" --name release-bundle --dir build/rehearsal
ls -l build/rehearsal
```

确认 12 个资产及 `SHA256SUMS`，并检查 run 中的 `dart pub publish --dry-run` 输出。

3. 打 tag，触发 draft release 和自动 pub.dev 发布（RELEASING.md 第 4–5 步）：

```bash
git tag v0.1.0-dev.4
git push origin v0.1.0-dev.4
RELEASE_RUN=$(gh run list --workflow=release.yml --branch v0.1.0-dev.4 --event push --limit 1 --json databaseId --jq '.[0].databaseId')
gh run watch "$RELEASE_RUN" --exit-status
```

4. 验证 release 已公开、是 prerelease、12 个资产齐全，并确认 hash commit 已回到 `main`：

```bash
gh release view v0.1.0-dev.4 --json isDraft,isPrerelease,assets \
  --jq '{isDraft,isPrerelease,assets:[.assets[].name]}'
git fetch origin main
git log -1 --oneline origin/main -- lib/src/native_hashes.dart
```

预期 `isDraft=false`、`isPrerelease=true`；资产为 10 个 native 库加 `mecari_for_dart.js`、`mecari_for_dart.wasm`（`SHA256SUMS` 在 bundle 内）。

5. 按 RELEASING.md 第 6 步 / T21 从 pub.dev 做干净安装验证：

```bash
mkdir -p build/verify
cd build/verify
flutter create --platforms=android,ios,macos,web,linux,windows verify_app
cd verify_app
flutter pub add mecari_for_dart:0.1.0-dev.4
sed -n '/mecari_for_dart:/,+5p' pubspec.lock
```

确认 `source: hosted`、`version: "0.1.0-dev.4"`，按 T21 加入模型和最小 `東京へ行く → とうきょう` integration test 后运行：

```bash
flutter test integration_test -d macos
flutter test integration_test -d <ios-simulator-udid>
flutter test integration_test -d emulator-5554
dart run mecari_for_dart:setup_web
# Web/Chrome 和 Linux 按 T21/T19 的既有方式继续验证。
```

最后按 T21 删除干净 app 的 `.dart_tool` 与 hook 缓存并重跑 macOS，确认 release 下载和 SHA-256 校验成功。

## Deviations from task file

- 当前 Flutter 的 `flutter test integration_test --profile` 不接受 `--profile`（exit 1：`Could not find an option named "--profile"`），因此改用项目已有的 `flutter drive --profile` 入口。
- iOS 模拟器的 `flutter drive --profile` 由 Xcode 明确拒绝（exit 1：`release/profile builds are only supported for physical devices`），故 iOS 三次使用 debug；macOS、Android 使用 profile。该失败没有产生 iOS profile 性能数据。
- 2b、2c 只补测试与文档，没有新增 API；2a 因 profile 已达标而不改加载代码。
- 没有发版操作，没有修改 native hash。

## Open issues / risks for later tasks

无阻塞 dev.4 发版的问题，也不需要额外 native CI 重编（native 输入未变）。

app 接入时应注意：

1. 在 `pronParts` 层先过滤 special marker，再 join；直接读取 `MecariToken.pronunciation` 会包含 `sil-*` 等标记。外文词是否转片假名同样按 `PronPart.isForeignScript` 判断。
2. `start/end` 只覆盖 token 的 `surface`，不包含 `leadingWhitespace`；重建完整原文时还需使用 `leadingWhitespace` 和 `MecariAnalysis.trailingWhitespace`。
3. 直接调用 `MecariToken.fromJson` 时 `start/end` 保持 0；位置换算只在 `Mecari.analyze` 返回的 analysis 中完成。
4. `loadModelAsync`/`loadModelFileAsync` 未完成时，同一 engine 的 `analyze`、其他加载及 `dispose` 都抛 `StateError`；调用方必须 await 加载完成。
5. engine 和 analysis 持有 native handle，应在创建它们的同一 isolate 中使用并 dispose；web 不支持文件路径加载，必须使用 bytes API。
