# dev5 report

## Status: DONE

## Summary

已发布 `mecari_for_dart 0.1.0-dev.5`，包含 T30/T31 的内存优化和生命周期修复：

- C ABI 不再生成 Dart 不使用的 lattice/accent visualization；10,000 字单份分析 malloc 增量从 33.37/119.56 MiB 降至约 1.25/1.33 MiB（readings/readingsPitch），Web 同场景 Wasm heap 从 330.5 MiB 降至初始 64 MiB。
- 新增 C ABI `mecari_engine_unload_model` 和 Dart `unloadModel` / `unloadModelById`，Native、dart2js、dart2wasm 均可用。
- Flutter example 只保留当前模型，新分析前释放旧 analysis，页面在加载中退出时等待加载链结束后释放引擎。
- 发布提交：`02d43a0`（功能）、`ec3cd45`（版本）、`857e6e2`（发布工作流回写哈希）。
- 标签 `v0.1.0-dev.5` 指向 `ec3cd45`。GitHub Release 已公开，含 12 个资产和 `SHA256SUMS`；pub.dev latest 已是 `0.1.0-dev.5`。
- 发布后使用全新 Dart 应用从 pub.dev hosted 安装，真实完成模型加载、東京→とうきょう分析、analysis/engine dispose 和模型 unload；`setup_web` 下载及哈希校验通过。

发布链接：

- https://github.com/huanglizhuo/mecari_for_dart/releases/tag/v0.1.0-dev.5
- https://pub.dev/packages/mecari_for_dart
- 全量 CI：https://github.com/huanglizhuo/mecari_for_dart/actions/runs/50086860965
- 发布演练：https://github.com/huanglizhuo/mecari_for_dart/actions/runs/50097565107
- 正式发布：https://github.com/huanglizhuo/mecari_for_dart/actions/runs/50098875387

## Files changed (path — one line why)

- `pubspec.yaml`、`lib/src/release_info.dart` — 版本更新为 `0.1.0-dev.5`。
- `CHANGELOG.md` — dev.5 用户可见发布说明。
- `lib/src/native_hashes.dart` — 发布工作流根据正式 12 个资产自动回写 SHA-256。
- `docs/tasks/reports/dev5.md` — 本发布与验收报告。
- T30/T31 的功能、测试和文档文件详见 `docs/tasks/reports/T30.md`、`docs/tasks/reports/T31.md`。

## Acceptance commands (each command + exit code + key output lines)

### T30 独立验收

- `native/scripts/bazel.sh test --config=opt ...` → exit 0，`MECARI SMOKE OK`。
- `native/scripts/bazel.sh test --config=asan ...` → exit 0，无 ASan/LSan findings。
- `native/scripts/export.sh && native/scripts/build_apple.sh macos-arm64 && native/scripts/build_android.sh android-arm64 && native/scripts/build_web.sh` → exit 0。
- `build/cmake-macos-arm64/mecari_smoke .cache/models` → exit 0，45 项检查通过。
- `node native/test/web_smoke.mjs .cache/models` → exit 0，40 项检查通过。
- `dart test` → exit 0，120 项通过，1 个 opt-in stress 跳过。
- 内存探针：readings `delta_mallocInUse=1313344`，readingsPitch `1379056`，Web `wasmHeap=67108864`，均低于任务阈值。

### T31 独立验收

- `dart run ffigen --config ffigen.yaml` → exit 0，只新增 unload binding。
- `dart format --output=none --set-exit-if-changed lib test example/lib example/integration_test` → exit 0，0 changed。
- `dart analyze --fatal-infos` 和 `cd example && flutter analyze` → exit 0，`No issues found!`。
- `dart test` → exit 0，123 项通过。
- `dart test -P stress test/stability_test.dart` → exit 0，`growth_bytes=6471680`（6.17 MiB ≤ 20 MiB）。
- `tool/test_web.sh` → exit 0，dart2js 和 dart2wasm 各 64 项通过。
- `cd example && flutter test integration_test/app_test.dart -d macos` → exit 0，模型切换和加载中 unmount 两项通过。

### 发布与产物验收

- `dart pub publish --dry-run` → exit 0，干净工作区 0 warnings。
- `git push origin main` → exit 0，推送 `02d43a0` 和 `ec3cd45`。
- `gh workflow run ci.yml --ref main -f full=true -f examples=true` → run `50086860965` 最终 success；首次 Apple job 未分配 runner 即 cancelled，按发布文档 `gh run rerun 50086860965 --failed` 后 Apple/example-apple 成功，其余所有 job 成功。
- `gh workflow run release.yml --ref main` → run `50097565107` success，发布演练和 pub dry-run 通过。
- 下载演练 `release-bundle` 并运行 `shasum -a 256 -c SHA256SUMS` → exit 0，12 个资产全部 `OK`。
- `git tag v0.1.0-dev.5 ec3cd45... && git push origin v0.1.0-dev.5` → exit 0，正式发布 run `50098875387` success。
- `gh release view v0.1.0-dev.5` → `isDraft=false`、`isPrerelease=true`、13 个文件（12 资产 + SHA256SUMS）。
- `curl https://pub.dev/api/packages/mecari_for_dart` → latest/version 均为 `0.1.0-dev.5`。
- 新应用 `dart pub add mecari_for_dart:0.1.0-dev.5` → lock 中 `source: hosted`、version `0.1.0-dev.5`。
- 新应用 `dart run bin/dev5.dart <mecari_readings.bin>` → exit 0，输出 `published_reading=とうきょう`、`published_unload=true`。
- 新应用 `dart run mecari_for_dart:setup_web` → exit 0，Web JS/wasm 下载及发布哈希验证成功。

## Deviations from task file (and why)

无单独 dev.5 任务文件；按用户指令在 T30/T31 验收后提交、推送并发布。首次全量 CI 的 Apple runner 取消通过 `--failed` 重跑解决，未修改代码或放宽任何验收标准。

## Open issues / risks for later tasks

- WebAssembly 线性内存仍为 grow-only；更大输入仍会抬高高水位，后续可评估输入预算/分句。
- Linux 历史记录的 43.5 MiB RSS 增长未在本次专项调查；本次 Linux 构建和测试均通过。
- 发布后的真实调用验证覆盖 macOS Native 和 Web 资产下载；其他平台产物由全量 CI 和发布资产校验覆盖。
