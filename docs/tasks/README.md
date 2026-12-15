# 任务索引与执行流程

分工：**opencode + GLM 5.3**（`zai-coding-plan/glm-5.3`）负责实现；**Claude** 负责任务划分、派发、验收、提交。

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
| T14 | 后续（暂缓） | GitHub Actions：CI + Release | T13 | `.github/workflows/` |
| T15 | 后续（暂缓） | 文档 & pub 发布就绪（dry-run） | T14 | `README.md`、`CHANGELOG.md`、`.pubignore` |
| T16 | 后续 | Linux（x64/arm64） | T15 | 暂不派发 |
| T17 | 后续 | Windows（llvm-mingw x64） | T15 | 暂不派发 |

关键路径：T02 → T03 → T05 → T06/T08。T06（macOS 用 Xcode clang）和 T08（NDK r28）是**最大风险点**：若因 libc++ 版本编不过，任务会以 BLOCKED 结束，由 Claude 决定是否改走“自带 LLVM 22 工具链”路线并追加任务。

可并行：T04 ∥ T05；T07 ∥ T08；T11 与 T12 早期部分。

## 派发命令（Claude 执行）

在仓库根目录：

```bash
docs/tasks/dispatch.sh T03                      # 新任务（后台运行）
docs/tasks/dispatch.sh T03 "验收未通过，见 docs/tasks/reviews/T03-1.md，修复后更新报告。"   # 返工，复用同名 session
```

`dispatch.sh` 处理模型 rate limit：输出出现 429 / usage limit 等即暂停，解析 `reset at <时间>` 等到重置（解析不到则 15→30→60 分钟退避），然后用同一 session 继续；opencode 卡在重试时由 watchdog（5 分钟无输出且尾部为限流信息）终止后进入等待。退出码：0 报告已写，2 非限流原因中止，3 重试次数用尽。日志 `build/logs/<Txx>.log`。

## 验收流程（Claude）

1. 读 `docs/tasks/reports/Txx.md`，确认 Status。
2. `git status` / `git diff`：检查改动是否越界（submodule 未改、无多余文件、无多余依赖）。
3. **亲自重跑**任务文件里的“验收命令”，全部通过。
4. 代码审查：正确性、最小化、与 AGENTS.md 约定一致（产物路径、符号导出、JSON schema）。
5. 通过 → 本地 commit `feat(Txx): ...`（不 push，push 前问用户）。
   不通过 → 写 `docs/tasks/reviews/Txx-N.md`（问题 + 期望），返工。
6. BLOCKED → Claude 评估，必要时修改后续任务文件或追加任务。
