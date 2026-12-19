# 任务索引与执行流程

分工：**opencode + GLM 5.3** 实现 T01–T26，**Kimi Code CLI**（`kimi -p`，默认模型 kimi-for-coding）实现 T27–T29；T30–T31 按用户指定由 **opencode + GLM 5.3** 实现、Kimi 规划和验收。 reviewer 负责验收、提交。T38 起实现者为 **Sonnet 5.5 subagent**（Claude 用 Agent 工具派发，返工用 SendMessage），Claude（Opus）只负责划分任务和最终验收。

## 任务列表

| ID | 阶段 | 任务 | 依赖 | 主要产物 |
|---|---|---|---|---|
| T01 | P0 | 仓库骨架、上游 submodule、模型下载脚本 | — | `third_party/mecari`、`tool/download_models.sh` |
| T02 | P0 | Docker 内 Bazel 环境 + overlay staging + gloop 可移植补丁 | T01 | `native/scripts/{stage,bazel}.sh`、`native/patches/gloop_portable.patch` |
| T03 | P1 | C ABI 实现 + Bazel 构建 + C 冒烟测试 | T02 | `native/include/mecari_c_api.h`、`native/src/`、`native/test/mecari_smoke.c` |
| T04 | P1 | Web：C ABI → wasm ES module + Node 冒烟测试 | T03 | `build/out/web/*`、`native/test/web_smoke.mjs` |
| T05 | P2 | 源码导出（aquery → 自包含源码树 + CMake），Linux 验证 | T03 | `native/scripts/export_sources.py` |
| T06 | P2 | macOS dylib（arm64/x64） | T05 | `build/out/macos-*` |
| T07 | P2 | iOS dylib（device + simulator） | T06 | `build/out/ios-*` |
| T08 | P2 | Android so（arm64-v8a/x86_64）；NDK 28 不行则 NDK r30 + 自编 libc++ 22 静态链接 | T05 | `build/out/android-*` |
| T09 | P3 | Dart 包骨架 + build hook + ffigen 绑定 | T06 | `pubspec.yaml`、`hook/build.dart`、`lib/src/ffi/` |
| T10 | P3 | Dart 公共 API + FFI 实现 + 测试 | T09 | `lib/mecari_for_dart.dart`、`test/` |
| T11 | P3 | Dart Web 实现（js_interop）+ chrome 测试 | T10, T04 | `lib/src/web/` |
| T12 | P4 | Flutter 示例：骨架、模型加载、基础结果 | T10, T11, T07, T08 | `example/` |
| T13 | P4 | Flutter 示例：振假名/声调渲染 + 选项（复刻 web demo） | T12 | `example/lib/ruby/` |
| T14 | P5 | GitHub Actions：CI + Release（draft，预编译资产）+ RELEASING.md | T16, T17, T18 | `.github/workflows/` |
| T15 | P6 | README/CHANGELOG/.pubignore/pubspec/THIRD_PARTY_NOTICES/Apple 隐私/pana | T14, T19 | 发布就绪（dry-run 0 warning） |
| T16 | P5 | Linux 原生库（x64 + arm64）+ 容器内 dart test | T05 | `build/out/linux-*` |
| T17 | P5 | Windows x64（llvm-mingw LLVM≥22 交叉编译），不可行则 BLOCKED | T05 | `build/out/windows-x64` |
| T18 | P5 | `bin/setup_web.dart` + `tool/package_release.sh` + `tool/update_native_hashes.dart` | T09 | web 分发与哈希工具 |
| T19 | P5 | Example 加 linux/windows + `tool/test_local_all.sh`（全模拟器/web 集成测试） | T13, T16, T17, T18 | 本地全平台验证 |
| T20 | P7 | **Claude 执行**：push、CI 绿、tag、Release、写哈希、`dart pub publish` | T15 | pub.dev `0.1.0-dev.1` |
| T22 | P5 | Web demo 部署到 GitHub Pages（ci.yml `pages` job） | T14 | https://huanglizhuo.github.io/mecari_for_dart/ |
| T23 | P5 | CI 提速：按需构建、原生产物/导出树/ccache/pub/Gradle 缓存、job 重排、只取消 PR 运行 | T14, T22, T15 | 非原生改动 ≤ 12 min，ccache 热 ≤ 25 min |
| T24 | P5 | CI 第二轮：修 Bazel 缓存保存、缓存只在 main 写、发版复用产物缓存 + 发版演练、缓存瘦身/清理 | T23 | 发版不必排 macOS runner；缓存总量 < 7 GB |
| T25 | P6 | 模型加载提速：`loadModelAsync`/`loadModelFileAsync`（后台 isolate）+ example 改用未压缩 `.bin` | T21 | 加载不阻塞 UI；.bin 加载约快 10× |
| T26 | P6 | 原生库瘦身：第三方模块 -Oz、热路径 -O3 + `mecari_bench` | T25 | dylib −15% 以上，速度回退 ≤5% |
| T27 | P7 | pub.dev 自动发布（OIDC，environment `pub.dev` 审批后自动发布 release、写 hash、publish、推回 main） | T24 | 发版无需本地操作 |
| T28 | P6 | 体积第二轮：wasm 链接 -O/-Oz（wasm-opt）+ lld `--icf=all` | T26 | wasm gzip 变小，速度回退可控 |
| T29 | P7 | 删除自托管 runner 开关 + 准备 0.1.0-dev.3（版本号、CHANGELOG） | T27, T28 | 发 dev.3，首次验证 OIDC 自动发布 |
| T30 | P8 | 原生内存优化：关闭无用 visualization + 单模型卸载 | 0.1.0-dev.4 | 长文本内存达标，Native/Web C ABI + 冒烟测试 |
| T31 | P8 | Dart/Flutter 内存生命周期：unload bindings + example 优化 | T30 | Native/Web unload API、example 单模型与确定性清理 |
| T32 | P9 | C ABI 性能入口：ICU 预热、批量对齐、文件加载少拷贝 | dev.5 | `mecari_init`、`mecari_analysis_align_all`、LoadModelFile 峰值 −1 份 |
| T33 | P9 | Dart API：analyzeAsync、alignAllTokens(Async)、ICU 预热 | T32 | 主 isolate 1 万字阻塞 <5 ms |
| T34 | P9 | Flutter example：后台分析、懒渲染、按需模型、包体 | T33 | assets ≤31 MB、懒构建、APK 缩小 |
| T35 | P9 | 原生体积：裁不可达代码 + protobuf 瘦身（预算制） | T32 | 输出逐字节一致，dylib ≥ −100 KB |
| T36 | P9 | 原生 CPU/构建：arm64 nthbit、ThinLTO、wasm EH/FS | T35 | 每项 A/B 数据 + 采纳结论 |
| T37 | P9 | CI 体积预算 + 文档收尾 | T32–T36 | check_sizes.sh + 实施状态表 |
| T38 | P10 | 上游升级到 `models-20261217`（00416d6d），全平台重建 | dev.6 | submodule、补丁 rebase、10 目标 + web |
| T39 | P10 | API 精简（全部 Future + 内部排队、analyze(furigana)）+ 代码清理 | T38 | 新公共 API、删 align_token C ABI、删除清单 |
| T40 | P10 | CI 精简：example 只建 Pages；Dart 3.10 最低 SDK 测试 | T39 | ci.yml 去 3 个 example job |
| T41 | P10 | README 精简 + 中/日文 README + CHANGELOG/版本 0.1.0 | T38–T40 | `README.{zh,ja}.md`、`## 0.1.0` |
| R01 | P10 | **Claude 执行**：CI full、演练、tag `v0.1.0`、发布后全模拟器验证 | T41 | pub.dev `0.1.0` |
| T21 | P8 | 发布后验证：从 pub.dev 安装到新 app，全平台跑通，修 README | T20 | 验证报告 |

发布决定（用户 2026-12-16）：推送 GitHub；版本 `0.1.0-dev.1`；个人 Google 账号发布；不做真机测试，模拟器/本机能测的全测；Linux/Windows 能在 GitHub Actions 构建就纳入。

关键路径：T02 → T03 → T05 → T06/T08。T06（macOS 用 Xcode clang）和 T08（NDK r28）是**最大风险点**：若因 libc++ 版本编不过，任务会以 BLOCKED 结束，由 Claude 决定是否改走“自带 LLVM 22 工具链”路线并追加任务。

可并行：T04 ∥ T05；T07 ∥ T08；T11 与 T12 早期部分。

## 派发命令（Claude 执行）

在仓库根目录：

```bash
docs/tasks/dispatch.sh T03                      # 新任务（后台运行）
docs/tasks/dispatch.sh T03 "验收未通过，见 docs/tasks/reviews/T03-1.md，修复后更新报告。"   # 返工，复用同名 session
```

`dispatch.sh` 处理模型 rate limit：输出出现 429 / usage limit 等即暂停，解析 `reset at <时间>` 等到重置（解析不到则 15→30→60 分钟退避），然后用同一 session 继续；实现者卡在重试时由 watchdog（5 分钟无输出且尾部为限流信息）终止后进入等待。退出码：0 报告已写，2 非限流原因中止，3 重试次数用尽。日志 `build/logs/<Txx>.log`。

## 验收流程（Claude）

1. 读 `docs/tasks/reports/Txx.md`，确认 Status。
2. `git status` / `git diff`：检查改动是否越界（submodule 未改、无多余文件、无多余依赖）。
3. **亲自重跑**任务文件里的“验收命令”，全部通过。
4. 代码审查：正确性、最小化、与 AGENTS.md 约定一致（产物路径、符号导出、JSON schema）。
5. 通过 → 本地 commit `feat(Txx): ...`，push 到 origin/main（用户已授权）。
   不通过 → 写 `docs/tasks/reviews/Txx-N.md`（问题 + 期望），返工。
6. BLOCKED → Claude 评估，必要时修改后续任务文件或追加任务。

P9（性能/体积，来源 `docs/perf-size-recommendations.md`）决定：
- P1-2（JSON→二进制）不做：`analyzeAsync` 用 `Isolate.run`，解码在后台，结果经 `Isolate.exit` 零拷贝转移，UI 侧不再承担 JSON 成本。
- 常驻 worker isolate 不做：`Isolate.run` 往返约 70 µs。
- Web Worker、PGO、`-mcpu` 调优不做。
- 执行顺序：T32 → T33 → T34 → T35 → T36 → T37，串行（共享 build/out）。
