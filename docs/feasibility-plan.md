# mecari_for_dart 可行性调研 & 实现计划

调研基于 google/mecari @ `8c688b8`（2026-12-14），模型 release `models-20261212`。本地环境：Flutter 3.47.8 / Dart 3.13.7，Xcode clang 21，NDK 28.2，docker 可用，无 bazel。

## 0. 已确认决策

| 项 | 决策 |
|---|---|
| 包名 | `mecari_for_dart`（pub.dev 上 `mecari` / `mecari_for_dart` / `mecari_for_flutter` 均未被占用）。纯 Dart 包，Dart CLI 与 Flutter 通用 |
| 平台 | 第一批：Android、iOS、macOS、Web（本地可验证）。第二批：Linux、Windows |
| Native 绑定方式 | Flutter 官方推荐（3.38+）：`flutter create --template=package_ffi` → Dart build hooks（`hook/build.dart`）+ `@Native` + ffigen。不需要 podspec / Package.swift / CMakeLists / build.gradle，**CocoaPods 与 SPM 都不涉及** |
| 原生库分发 | 预编译。`hook/build.dart` 按目标 OS/arch 从本仓库 GitHub Releases 下载 + sha256 校验（官方 `download_asset` 示例模式）。开发期可通过 hook user-define 指向本地构建产物 |
| 发布 | 暂不发布 pub.dev |
| 模型 | 不随包分发。用户从 google/mecari Releases 自行下载并加入 app（与 mecab_for_dart 同模式）。API 接收 bytes（Flutter asset）或文件路径，自动识别 `.xz` |
| 最低版本 | 用当前 Flutter 新项目默认值：iOS 15.0、macOS 12.0、Android minSdk 24（均覆盖 90%+ 设备）。Android ABI：arm64-v8a、x86_64（模拟器）；不支持 32 位 |
| API 范围 | analyze（读音 + 声调）、读音对齐 / 振假名（ruby）、mora 切分、片假名转换。**不做 lattice 可视化** |
| 上游版本 | git submodule 固定 commit。选取 **models-* tag 指向的 commit**（当前 `models-20261212` → `994d38ee`），保证代码与模型版本一致。上游只有模型 tag，无代码版本 tag |
| CI | GitHub Actions |
| 仓库 | https://github.com/huanglizhuo/mecari_for_dart （public，当前为空；本地 origin 已配置）。Release 承载预编译库 + web 产物 |
| 默认项（未单独确认，按惯例） | License Apache-2.0（与上游一致）；Release tag `vX.Y.Z`；web 同时支持 dart2js 与 dart2wasm；示例模型通过 `example/tool/download_models.sh` 从 google/mecari Release 下载，不入 git；Android 按 16KB page size 对齐 |

> lattice 可视化说明：web demo 的 `?internals=1` 面板，把分析时所有候选切分/读音（lattice 图）和声调 Viterbi 网格画出来，用于调试模型。非核心功能，跳过。

## 1. 结论

可行。Web 几乎零风险；native 主要风险在依赖库 Gloop 的平台/工具链限制，需 P0 实测确认。

## 2. 关键事实

### 2.1 推理闭包（`mecari_web_demo_core` + `wasm_icu_init`）

149 个 mecari 内部 target，外部依赖：abseil-cpp、gloop（仅 util 头，不含 fiber/thread）、subako_nlp（仅 Bazel）、ICU 78（common + i18n:collation，数据切片 xz 嵌入，native 复用）、re2、protobuf-lite、flatbuffers、marisa-trie、xz。

`MecariWebDemoEngine` 已是完整高层 API（加载模型、analyze、pron 对齐、mora、片假名），直接包一层 C ABI。

### 2.2 Gloop 平台强制检查（`gloop/enforce_gloop_support.h`）

硬 `#error`：仅 Linux（显式拒绝 Android）、仅 64 位、libc++ ≥ 22、glibc ≥ 2.39、必须 `-funsigned-char`、`-fno-exceptions`（marisa 例外需 `-fexceptions`）。上游 `ci/gloop_emscripten.patch` 对 emscripten 跳过整段平台检查 → 代码大概率可移植，但 libc++ 22 特性是否被实际使用需实测。

### 2.3 构建期代码生成需 Linux host

char_category 表、semiotic/time_zone/monetary 数据、marisa trie、flatbuffers 头、ICU 数据切片由 Bazel genrule 跑 host 工具生成，工具依赖 gloop → host 必须 Linux（本地用 docker）。

### 2.4 模型

| 文件 | xz | 解压 |
|---|---|---|
| mecari_readings.bin | 14.3 MiB | 16.5 MiB |
| mecari_readings_pitch.bin | 24.7 MiB | 28.1 MiB |
| prons / prons_pitch / tenji | 14.3 / 24.7 / 12 MiB | 同量级 |
| mecari_pron_aligner.bin（振假名对齐需要） | 0.55 MiB | |

加载时拷贝到对齐 buffer。GitHub Release 资源无 CORS 头 → Web 端模型必须由用户 app 同源托管（放 Flutter assets 即可）。

## 3. 架构

```
mecari_for_dart/
  third_party/mecari/          # submodule @ 994d38ee (models-20261212)
  native/
    mecari_c_api.{h,cc}        # extern "C"，包 MecariWebDemoEngine，结构化结果用 JSON 返回
    bazel/ patches/            # overlay：C API target、gloop patch 扩展到 Apple/Android
    export/                    # Linux 上导出“codegen 后的完整源码树” + CMakeLists
    build_*.sh                 # 各平台构建脚本（本地与 CI 共用）
  lib/
    mecari_for_dart.dart       # 公共 API
    src/ffi/                   # @Native 绑定（ffigen 生成）
    src/web/                   # dart:js_interop → emcc ES module
  hook/build.dart              # 下载预编译库 → CodeAsset
  example/                     # Flutter demo（android/ios/macos/web，后续 linux/windows）
```

- **一个 C ABI 两端共用**：native 走 FFI，web 用 emcc 编同一 C ABI（`-sEXPORT_ES6 -sMODULARIZE`），Dart 用 js_interop 调用。结果 JSON → 一套 Dart 解析代码。
- **Web 产物**：hooks 不覆盖 web。Release 附 `mecari.js` + `mecari.wasm`，用户放进 `web/` 目录（同 package:sqlite3 模式），`Mecari.create(wasmUrl: ...)`。
- **Native 构建**：Linux docker 跑 Bazel 完成 codegen → 导出源码树 → 各平台 CMake 编译：Android 用 NDK（libc++ 静态）；iOS/macOS 用 Xcode clang，P0 若 libc++ 不够新则改用自带 LLVM 22 + 静态 libc++。Apple 平台各 arch 库文件名一致（hooks 要求）。
- **线程**：FFI 同步调用，提供 `Isolate.run` 友好的接口（engine 句柄不可跨 isolate，按 mecab_for_dart 思路提供重建方式或在后台 isolate 持有 engine）。

### Dart API 草案

```dart
final mecari = await Mecari.create();               // web: Mecari.create(wasmUrl: 'mecari.js')
await mecari.loadModel(MecariModel.readingsPitch, bytes);  // 或 loadModelFile(path)，.xz 自动识别
await mecari.loadPronAligner(alignerBytes);
final r = mecari.analyze('東京へ行く', model: MecariModel.readingsPitch);
// r.tokens: [Token(surface, normalizedSurface, isSemiotic,
//            prons: [PronPart(pron, hasAccent, phraseStart, accentType, isForeignScript)])]
final spans = mecari.alignToken(r, r.tokens[0], options: PronCompareOptions.strict());
// spans: [AlignedSpan(text, pron, isTrivial, isForeignScript)] → 振假名
Mecari.toKatakana('とうきょう'); Mecari.splitMoras('きょうと');
mecari.dispose();
```

## 4. 阶段计划

> 可执行任务拆分见 `docs/tasks/README.md`（T01–T15，T16/T17 后续）。下表为概览。

| 阶段 | 内容 | 退出条件 |
|---|---|---|
| P0 Spike（关键路径） | docker 里 Bazel 构建上游 wasm + 单测；扩展 gloop patch；导出源码树；本地分别用 Xcode clang（macOS arm64、iOS sim）和 NDK r28 编译推理闭包 | 每个平台得到能 analyze「東京へ行く」的库，或确定需自带 LLVM 22 |
| P1 C ABI | engine new/free、load_model(bytes)/load_model_file(path)、load_pron_aligner、analyze→json、align_token→json、to_katakana、split_moras、count_moras、string_free | C 单测 + wasm node smoke test |
| P2 Dart 包 | `package_ffi` 骨架；hook 下载/本地路径两种模式；ffigen；js_interop web；条件导入 | macOS `dart test` + `dart test -p chrome` 通过 |
| P3 Flutter 示例 | 复刻 web demo（不含 internals 面板）：5 模型切换、输入、振假名 + 声调线渲染、Omit strict/fuzzy/all、停顿显示、4 个等价选项、复制；模型通过 assets 加载并在 README 说明下载步骤 | android/ios/macos/web `flutter run` 可用 |
| P4 CI | GitHub Actions：linux docker（codegen 导出、web、android）、macOS（ios/macos）；tag 触发发 Release + SHA256；golden 用上游 wasm 输出 | CI 全绿，hook 能从 Release 下载 |
| P5 第二批 | Linux（x64/arm64）、Windows（llvm-mingw，自带 libc++） | 示例 6 平台可跑 |

## 5. 风险

1. **libc++ 22 依赖**（gloop 政策性 `#error`，补丁关闭后只剩真实 API 缺口）：
   - Apple：Xcode 27.2 自带 libc++ 22（实测 220106）→ 本机与 CI 都要求 Xcode ≥ 27。部署目标下不可用的符号 → 按需提升 iOS/macOS 最低版本。
   - Android：稳定 NDK 都没有 libc++ 22（r28=19，r29/r30=21），不等 NDK 升级：先试 NDK 28 + 小补丁；不行则 NDK r30（clang 21）编译 LLVM 22.1 的 libc++/libc++abi，静态链接进 so 并隐藏符号（T08 路径 B）。必要时提升 minSdk。
   - Linux/Windows（后续）：同样规则，缺 libc++ 22 就自带并静态链接。
   - 最低版本只在编译证明必要时提升，提升到能通过的最低值，并在报告/README 中说明。
2. **上游迭代快**：2026-12 刚开源，Bazel 依赖 pin 在特定 commit + patch，升级 submodule 易坏。
3. **包体积**：native 库预计 4–8 MB/arch；模型 12–28 MB/个（用户自选）。
4. **32 位 Android 不支持**（gloop 64 位断言）。

## 6. 仍需输入

无。所有阻塞性输入已确认。
