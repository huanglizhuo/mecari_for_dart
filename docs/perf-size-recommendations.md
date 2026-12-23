# 性能与产物体积优化建议

日期：2026-12-19，基线 v0.1.0-dev.5（含 T25/T26/T28/T30/T31）。
下文保留调研时的分析与建议，实施结果以本表和 T32–T37 报告为准。内存方向已在 `docs/memory-research.md` 详述，本文只在相关处引用。

测量环境：macOS arm64（M 系列），Dart JIT（`dart run`）。移动端真机预计慢 2–5 倍，结论方向不变，绝对值需真机复测（见 §6）。

## 实施状态

| 编号 | 建议 | 状态与结论 |
|---|---|---|
| P0-1 | analyze 移出 UI isolate | **已做（T33/T34）**：采用 `Isolate.run` 的 `analyzeAsync`，native 解码和对象构建也在后台完成；1 万字主 isolate 阻塞中位数 36 µs。example 已接入；Web Worker 不做，Web 异步 API 同步完成并返回已完成 Future。 |
| P0-2 | ICU 初始化移出 UI isolate / 预热 | **已做（T32/T33）**：新增 `mecari_init`，`Mecari.create` 预热；native 在后台 isolate 执行。 |
| P0-3 | example 模型裁剪与按需下载 | **已做（T34）**：打包资产 105 MiB → 30 MiB，release APK 142,567,733 → 71,326,558 B；备选模型校验 SHA-256 后按需加载。 |
| P1-1 | 一次 C 调用批量 align | **已做（T32/T33/T34）**：新增 `mecari_analysis_align_all` 和 `alignAllTokens(Async)`；330 字 native 批次 152.7 → 134.3 µs。 |
| P1-2 | JSON 改短键 / 紧凑二进制 | **不做**：`analyzeAsync` 已在后台解码，结果经 `Isolate.exit` 零拷贝转移，UI isolate 不再承担 JSON 成本。 |
| P1-3 | example 长文本懒渲染 | **已做（T34）**：按段落 `ListView.builder`，音调标记改用 `TextSpan`；10,000 字、100 段测试首帧只构建 1 段。 |
| P1-4 | protobuf lite / 去 full runtime | **评估后跳过（T35）**：完整改造至少 9 个上游文件、约 100–180 行 patch，超过 ≤6 个文件预算；预计收益 0.6–0.8 MB。 |
| P1-5 | arm64 `nthbit` 快路径 | **评估后跳过（T36），候选全部回退**：broadword 初次 −5.41% 未能复现，复测为 +0.58% / +1.08%；popcount 变体也未达到 analyze 快 ≥2%。 |
| P2-1 | 编译期裁 visualization | **已做（T35）**：macOS arm64 dylib 单项减少 132,448 B，24 份固定语料 JSON 逐字节一致。 |
| P2-1b | runfiles、foreign_to_kana、absl 等小块 | **部分已做，其余评估后跳过（T35）**：内嵌 ICU 配置移除 runfiles 回退，连同关联项再减 33,872 B；foreign_to_kana 仍可从模型加载路径到达，gloop status 转换已是 dead code，absl 诊断路径仍可达。 |
| P2-2 | ThinLTO | **部分采纳（T36）**：Android 采纳，arm64 减少 192,368 B；macOS 体积 +0.38%、加速仅 0.53%，回退；Web 因冻结缓存缺少 thinlto `libGL-getprocaddr.a` 链接失败，回退。Linux/Windows 已同步参数；reviewer 本地验证 linux-arm64 产物 4,621,816 B 且 smoke OK、windows-x64 产物 4,552,192 B 可构建。 |
| P2-3 | Web 原生 wasm 异常与去 FS | **已做（T36）**：统一 `-fwasm-exceptions`，`invoke_*` 25 → 0；`-sFILESYSTEM=0` 后 JS gzip -9 减少 12,673 B。浏览器最低版本为 Chrome 95+ / Firefox 100+ / Safari 15.2+。 |
| P2-3 | release 单独去掉 Node 环境 | **不做**：同一产物继续用于 Node web smoke；独立 release 变体的维护成本高于数 KB 收益。 |
| P2-3 | Brotli、长缓存、hash 文件名 | **已做（T37，文档建议）**：README 给出 Web 托管配置与 `moduleUrl` 配合方式。 |
| P2-3 | `-msimd128` | **不做**：未进行独立 A/B；PGO 已决定不做，本轮不新增指令集变体。 |
| P2-4 | 模型加载去掉多余拷贝 | **已做（T32/T34）**：`.bin` 文件直接读入对齐缓冲，readings_pitch 加载峰值 108,675,072 → 48,513,024 B；example 使用文件加载。 |
| P3 | PGO | **不做（T36 决策）**：profile 随上游版本失效，维护成本高。 |
| P3 | `-mcpu` / `-march` | **不做（T36 决策）**：API 24 和 iOS 15 的最低设备仍为 armv8.0，不能提高指令集要求。 |
| P3 | 特征串哈希算法改动 | **不做（T36 决策）**：属于上游核心算法范畴。 |
| P3 | `memmove` / `memset` 单点修复 | **评估后跳过（T36）**：主要来自 accent 特征串多处拼接与扩容，没有满足 ≤10 行 patch 且收益达标的单点修复。 |
| §6 | CI 体积预算 | **已做（T37）**：12 个产物按实测值 ×1.03 向上取整到 KiB 设预算，原生和 Web 构建 job 均执行检查。 |

---

## 0. 结论速览（按优先级）

| # | 建议 | 方向 | 预期收益 | 工作量 | 风险 |
|---|---|---|---|---|---|
| P0-1 | `analyzeAsync`：常驻 worker isolate 持有 engine，UI isolate 不再同步跑 analyze | Flutter 卡顿 | 消除 330 字 ≈9 ms（真机 30–50 ms）/1 万字 ≈255 ms 的 UI 阻塞 | 中 | 低 |
| P0-2 | ICU 数据初始化（首调 32 ms）移出 UI isolate / 预热 | Flutter 首帧 | 首次调用 −32 ms（真机 ~100 ms） | 小 | 低 |
| P0-3 | example 不再打包全部 5 个模型 + 无用的 `mecari_foreign_to_kana.bin` | 包体 | example 资产 113 MB → ≈30 MB（只带 1 个模型）或 ≈0（按需下载） | 小 | 低 |
| P1-1 | 批量 align：一次 C 调用对齐全部 token | Flutter CPU | 330 字 align 1.1 ms → 预计 <0.3 ms；FFI 往返 ×N → ×1 | 中 | 低 |
| P1-2 | 结果格式：JSON → 紧凑二进制/短键 | Flutter CPU | 长文本端到端约 −10%（jsonDecode+toDartString 占 ~11%） | 中 | 中（API 内部改动） |
| P1-3 | example 渲染：长文本懒加载（按段落 `ListView.builder`），去掉 `WidgetSpan` 标记 | Flutter 帧时间 | 长文本 build/layout 从 O(全部 token) → O(可见) | 中 | 低 |
| P1-4 | 去掉 protobuf full runtime（lite 或替换 TextFormat/反射路径） | 体积 | 原生库 −0.7~0.9 MB（≈ −20%） | 大 | 中（需 export patch） |
| P1-5 | arm64 `nthbit` 快路径 | 原生 CPU | Elias-Fano 解码占采样 ~40%，其中 NthbitSlow ~8%；预计 analyze −3~8% | 小~中 | 低 |
| P2-1 | 编译期裁掉可视化代码（T30 只在运行期关闭） | 体积 | ≈ −100 KB | 小 | 低 |
| P2-2 | ThinLTO（+ 冷代码 `-Oz`） | 体积+CPU | 体积 −5~10%，CPU 0~+5%（需实测） | 中 | 中（构建时间、调试） |
| P2-3 | Web：`-fwasm-exceptions` 替代 JS EH 蹦床；release 去掉 `node` 环境；服务端 brotli | Web 体积/速度 | wasm 传输 −20%（brotli）；去 25 个 `invoke_*` JS 蹦床 | 小 | 低~中 |
| P2-4 | 模型加载去掉多余拷贝（asset→文件→mmap，或直接读入对齐缓冲） | 内存峰值/加载 | 峰值少 1–2 份模型大小（readings_pitch 29.5 MB/份） | 中 | 中（需 patch 上游加载路径） |
| P3 | PGO、`-mcpu` 调优、上游特征串哈希算法优化、CI 体积预算 | 混合 | 见 §5 | 大 | — |

---

## 1. 现状测量

### 1.1 产物体积

| 产物 | 大小 |
|---|---|
| macOS arm64 dylib（stripped） | 3,838,472 B |
| iOS arm64 dylib | ≈4.5 MB |
| Android arm64 .so（静态 libc++） | ≈4.77 MB |
| Web wasm | 3,858,929 B；gzip -9 1,583,875；brotli -q11 1,269,776 |
| Web JS glue | 76 KB（gzip ≈20 KB） |

macOS dylib 段构成：`__text` 2.34 MB、`__TEXT,__const` 0.91 MB、`__eh_frame` 147 KB、`__unwind_info` 42 KB。

用 `-Wl,-map` 重链得到的各来源存活字节（合计 ≈3.75 MB）：

| 来源 | 字节 | 占比 |
|---|---|---|
| mecari 主体 | 1.27 MB | 34% |
| ICU（含内嵌数据 xz 336 KB） | 774 KB | 21% |
| protobuf | 685 KB | 18% |
| abseil | 336 KB | 9% |
| re2 | 147 KB | 4% |
| gen/mecari | 96 KB | |
| gen/external | 89 KB | |
| marisa | 64 KB | |
| xz | 60 KB | |
| gloop | 51 KB | |
| subako | 45 KB | |
| libunibreak | 25 KB | |
| rules_cc runfiles | 24.5 KB | |

可裁候选（存活但业务不需要或可替代）：

- protobuf runtime 764 KB，生成的 `*.pb.cc` 197 KB。
- 可视化 `LatticeToVizJson` / `AccentTrellisToVizJson` ≈101 KB（T30 后运行期从不调用）。
- foreign_to_kana 75 KB。
- absl/debugging 52 KB、absl/flags 28 KB、absl/log 21 KB。
- gloop status 27 KB。
- rules_cc runfiles 24.5 KB。

wasm 段：code 2.77 MB、data 1.08 MB（含 ICU 数据）。

### 1.2 模型文件

模型基本不可压缩。以 `readings_pitch.bin` 29.47 MB 为例：xz 25.9 MB、gzip 26.4 MB、brotli 26.2 MB、zstd -19 26.2 MB。所以发 `.bin` 加 HTTP 压缩，传输量与 `.bin.xz` 差不多，而且省掉了 xz 解压（T25：13 ms 对 496 ms）。

example 资产合计 ≈113 MB：

- 5 个模型：readings 17.3、readings_pitch 29.5、prons 17.3、prons_pitch 29.4、tenji ≈14.7 MB。
- aligner 0.56 MB。
- `mecari_foreign_to_kana.bin` 1.9 MB：lib、native、example 中都没有代码加载它，纯死重。

### 1.3 Analyze 耗时（µs，Dart JIT）

| 模型 | 字数 | token | 总计 | native analyze | to_json | toDartString | jsonDecode | align 全部 token |
|---|---|---|---|---|---|---|---|---|
| readings | 20 | 14 | 408 | 283 | 1 | 7 | 30 | 817 |
| readings | 330 | 209 | 4,008 | 3,516 | 25 | 100 | 304 | 1,098 |
| readings | 2,000 | 1,236 | 23,590 | 20,734 | 146 | 636 | 1,705 | 6,627 |
| readings | 10,000 | 6,136 | 123,321 | 121,282 | 761 | 3,282 | 10,563 | 23,951 |
| readingsPitch | 330 | — | 8,712 | 7,847 | | | | |
| readingsPitch | 2,000 | — | 48,897 | | | | | |
| readingsPitch | 10,000 | — | 255,503 | 226,948 | | | 10,213 | 23,810 |

- native analyze 占 88–98%，JSON 往返在长文本上占 ≈10%（330 字时 JSON ≈57.7 KB，1 万字时 ≈1.73 MB，每个 token 约 280 字符）。
- 小调用很便宜：`countMoras` 0.18 µs、`toKatakana` 0.22 µs、`splitMoras` 0.51 µs。`Isolate.run` 往返 ≈70 µs。
- 首次任意调用触发 `EnsureIcuDataInitialized`（解压内嵌 xz ICU 数据）：**32 ms**，之后每次调用 28 µs。

### 1.4 原生热点（`sample` mecari_bench，readings_pitch，1500 次迭代，共 6,631 个采样）

- Elias-Fano 解码 ≈40%：`LowerBound` 1336、`IteratorAt` 746、`NthbitSlow` 531、`BroadWordSearch`。
- `memmove`/`memset` ≈1240。
- 特征串构建与哈希：`FeatureIndexerImpl::idFromFingerprint` 554、`AppendPieces` 399、farmhash `Hash32` 246、`string::append` 213、`StrAppend` 119。
- accent 特征：`PopulateNodeAccentLabelFeatures`、`FeatureAdder::Add`。
- malloc 占比小。

---

## 2. Flutter 侧

### P0-1 analyze 移出 UI isolate

现状：

- `Mecari.analyze`（`lib/src/mecari_base.dart`）是同步的，FFI 调用 + `jsonDecode` 都跑在调用方 isolate 上。
- example `_onChanged` 做 200 ms 防抖后，直接在 UI isolate 上调 `mecari.analyze`。
- 默认模型 readings_pitch，330 字在 M 系列 Mac 上耗时 8.7 ms，真机估计 30–50 ms，已超过一帧 16 ms。1 万字 255 ms，必卡。

建议：

1. 新增 `Future<MecariAnalysis> analyzeAsync(String text)`。实现用**常驻** worker isolate（`Isolate.spawn` + `SendPort`）持有 `MecariEngine*`：
   - 模型加载、analyze、align、JSON 解码都在 worker 里完成；
   - 只把结果对象（或 `TransferableTypedData`）发回主 isolate。
2. 不建议每次都 `Isolate.run`：
   - 往返本身才 ≈70 µs，问题在 `MecariAnalysis` 大对象图跨 isolate 复制（1 万字约 6k token）；
   - 另一个问题是 engine 地址要在两个 isolate 间共享。
   - 若想先做最小改动，可以用 `Isolate.run`，回传紧凑二进制（见 P1-2），在主 isolate 解码。
3. `Mecari.analyze` 保持同步 API 不变（短文本仍可用），文档注明长文本用 async 版。
4. Web：浏览器主线程同理，可选 Web Worker 加载 wasm。这一项优先级低于 native。
5. 已有的 `_loading` 并发守卫要扩展为请求序列化或"只保留最新请求"，用来丢弃过期结果。example 输入时也应取消过期的分析。

`docs/memory-research.md` 里"多 engine 共享 worker isolate"一项可与本条合并实现。

### P0-2 ICU 初始化 32 ms

- 每个 C 入口都先调 `EnsureIcuDataInitialized()`，首调要解压内嵌的 xz ICU 数据切片，在 Mac 上耗时 32 ms。
- example 首次调用发生在 UI isolate（加载完模型后的首个 analyze，或 ruby 渲染时的 `countMoras`）。
- 该初始化是进程级的，在任何 isolate 里调一次都能预热所有 isolate。

建议（任选其一）：

- 在 `loadModelAsync` 的 `Isolate.run` 里顺带触发一次初始化（例如加一个 `mecari_init()` C 入口，或在 load 路径中先 Ensure）。这是零 API 变化的最小改法。
- 若 P0-1 已落地，worker 启动时预热即可。
- 体积换速度：内嵌未压缩的 ICU 切片会让体积增加几百 KB，不推荐。

### P0-3 example 包体

- 现在会把 5 个模型、aligner 和 `foreign_to_kana` 全部打进包（≈113 MB）。Android 默认的 fat APK 还会再带上多 ABI 的 .so。
- 建议：
  - 删掉 `mecari_foreign_to_kana.bin`（没有任何代码使用），立省 1.9 MB。
  - example 只打包 1 个默认模型（readings_pitch 29.5 MB，或更小的 readings 17.3 MB），其余在首次切换时下载到应用目录，然后调 `loadModelFileAsync`。
  - 写进 README 给库用户：模型应按需下载（或用 Play Asset Delivery / iOS Background Assets），不要塞进 app bundle。
  - Android 发布用 `flutter build appbundle`（按 ABI 拆分），或 `--split-per-abi`；`build.gradle.kts` 目前没有 `abiFilters`。
- 不建议把 `.bin` 换回 `.bin.xz` 来省包体：只省 12%（29.5→25.9 MB），加载却慢 38 倍。

### P1-1 批量 align

- 现状：`MecariRubyAlignmentProvider` 对每个 token 调一次 `alignToken`/`align`，每次都要分配 Utf8、经过 FFI、把结果 JSON 编码后再 `jsonDecode`。另外每个 token 还要调若干次 `splitMoras`/`countMoras`/`isSpecialPronunciation`/`toKatakana`。
- 330 字的 align 合计 1.1 ms，1 万字 24 ms，与 analyze 同在 UI 线程。
- 建议：
  - 加 C 入口 `mecari_align_analysis(engine, analysis)`，一次返回全部 token 的对齐结果（或在 analyze 时加选项直接附带）。
  - 莫拉切分在 C 端一并算好放进结果，Dart 端不再逐 token 回调。
  - 这样 FFI 往返从 N 次降到 1 次，JSON 也只解一次。

### P1-2 结果格式

- 现状：`mecari_analysis_to_json` 手拼 JSON，键名长，每 token ≈280 字符。之后 `toDartString`（UTF-8→UTF-16）→ `jsonDecode` 成 Map → `MecariToken.fromJson` → 再算一遍 UTF-16 offset。
- 1 万字时 to_json 761 + toDartString 3,282 + jsonDecode 10,563 µs，合计 ≈14.6 ms（≈11%）。
- 建议（由易到难）：
  1. 短键 + 直接在 C 端输出 UTF-16 offset（省掉 Dart 端的 offset 计算）。改动小，大约 −30% JSON 体积。
  2. 扁平二进制：`Uint32` 数组存 offset/len/枚举，字符串集中放在一个 UTF-8 blob 里，Dart 端用 `ByteData` 视图懒解码。可以和 P0-1 的 `TransferableTypedData` 零拷贝配合。
- 收益只有 ≈10%，所以排在 P0-1 后面。真正的大头是 native analyze 本身。

### P1-3 example 渲染

- 现状：`RubyFlowView` 是单个 `Wrap`，每个分段一个 `Column`，里面有 `SizedBox`、`Align`、带 `WidgetSpan`（`^`/`!` 标记）的 `Text.rich` 和读音 `Text`。外层是非 builder 的 `ListView`，所以全部 token 一次性 build 和 layout。
- 1 万字约 6k token，约 3 万个 widget。
- 建议：
  - 按段落或换行拆块，用 `ListView.builder`/`SliverList` 懒构建，只渲染可见块。
  - `WidgetSpan` 改为普通 `TextSpan` 加字符或 `CustomPainter` 画标记。`WidgetSpan` 会为每个标记建一个子 RenderBox。
  - 结果区包一个 `RepaintBoundary`，输入框打字时不重绘结果区。
  - 加输入长度预算（例如超过 N 字时分段增量分析，只分析改动的段落）。

### 其它 Dart 小项（低优先级）

- 同步 `loadModel(Uint8List)` 会 malloc 一份副本。可用 `Uint8List.address`（Dart 3.5+）配合 `@Native(isLeaf: true)` 直接传指针，省一次拷贝。不过上游还会再拷一次（见 P2-4），所以收益有限。
- 小调用每次都开 arena 并分配 Utf8：实测 0.2–0.5 µs，不值得优化。

---

## 3. 原生库体积

### P1-4 protobuf 瘦身（最大一块）

- 依赖来源：
  - `mecari_web_demo_core` 使用 `mecari::Token` 等 protobuf message（`corpus.pb.cc`）和 `google::protobuf::Utf8Format`/TextFormat，后者会拉进反射和 descriptor 全套。
  - gloop 的 `status_to_from_proto`/`status.pb` 和 googleapis 的 `rpc/status.pb` 也有引用。
- 方案：
  1. 在 export 阶段给相关 `.proto` 加 `option optimize_for = LITE_RUNTIME;` 并链 `protobuf-lite`。前提是没有代码用到 TextFormat 或反射；如果有，要把那几处 patch 成手写格式化。
  2. 把 gloop 的 status↔proto 转换 stub 掉（我们的 C API 不需要）。
- 预期：protobuf 685 KB 加 pb.cc 197 KB 中能省 0.7–0.9 MB。lite runtime 自身约 150–200 KB。
- 风险：需要维护 `native/patches/export/*.patch`（AGENTS.md 要求 ≤50 行，可能超）；每次升级上游都要重新核对。建议先跑一次"只改 optimize_for、看链接报错"的探针来评估改动面。

### P2-1 编译期裁可视化

- T30 只把运行期的 `include_visualizations` 设成 false，`LatticeToVizJson`/`AccentTrellisToVizJson` 等 ≈101 KB 仍然被链接进来（被 `Analyze` 的分支引用）。
- 用 export patch 加 `#if MECARI_FOR_DART_NO_VIZ` 包住即可，−100 KB。
- 同理：foreign_to_kana 代码 75 KB，如果 C API 不暴露这个功能，也可以裁掉。

### P2-1b 其它小块

- rules_cc runfiles 24.5 KB：它只用于在 Bazel 测试中找数据文件，在库里无用，可以用 stub 替换。
- absl/flags 28 KB、absl/log 21 KB、absl/debugging 52 KB：看是谁引用的（多半是 `CHECK` 失败路径和 symbolizer）。可以用 `ABSL_MIN_LOG_LEVEL` 或 stub symbolizer 来减。合计 ≈100 KB，收益小，排在后面。
- `__eh_frame` 147 KB：除 marisa 外都是 `-fno-exceptions`，但仍会生成 unwind 表。Apple 上 `-fno-asynchronous-unwind-tables` 不安全（会影响崩溃回溯和 `__unwind_info`），**不建议**动。

### P2-2 ThinLTO

- T26 刻意没开 LTO。现在 `-Oz` 分组策略已稳定，可以试 `-flto=thin`（编译和链接都加），配合 `-Wl,-mllvm,-import-instr-limit=…` 控制内联膨胀。
- 预期：跨 TU 死代码消除 + ICF 更彻底，体积 −5~10%；跨模块内联可能让热点（Elias-Fano、特征哈希）快一些。
- 风险：构建时间变长，Android（NDK lld）、Apple（ld64/ld-prime）、wasm（emcc `-flto`）三套工具链要分别验证。
- 判定：在 macOS dylib 上做 A/B，体积和 `mecari_bench` 都不退化才推广。

### Android 专项

- 4.77 MB 比 macOS 多 ≈0.9 MB，主要是静态 libc++/libc++abi。已有 `--gc-sections --icf=all --exclude-libs,ALL` 和 version script，基本到位。
- 可选：用 `-Wl,--print-gc-sections` 或 bloaty 看 libc++ 存活部分，其中 locale/iostream 往往是大头，查是谁拉进来的（例如 `std::ostringstream`）。
- 不建议改用 `c++_shared`：会和其它插件的 libc++ 版本冲突，而且我们需要 libc++ 22 特性。

### Apple 专项

- 已有 `-dead_strip`、导出表和 `strip -x`。剩余收益来自 P1-4/P2-1/P2-2。
- iOS 必须是 dylib/framework（hooks 的 `DynamicLoadingBundled`）。App Store 会对二进制做 bitcode-free 的 thinning，ABI 层面已最小。

---

## 4. Web 专项（P2-3）

1. **服务端压缩**：
   - GitHub Pages 目前只给 gzip：wasm 实测 `content-encoding: gzip` 1,599,610 B，`cache-control: max-age=600`。
   - brotli 可以再省 20%（1.27 MB）。这需要托管方支持（Cloudflare 或 Netlify）；也可以预压 `.br`，由支持的 CDN 提供。Pages 本身无法配置。
   - 缓存只有 10 分钟：模型 26 MB、wasm 1.6 MB 都应该用长缓存。做法是文件名带 hash，配合 `immutable`。Pages 不可控，同样需要换 CDN。
   - 库层面可以做的：在 README/文档中给出推荐的托管头配置。
2. **`-fwasm-exceptions`**：
   - marisa 带 `-fexceptions`，Emscripten 默认用 JS 模拟的 EH。结果是 JS glue 里有 25 个 `invoke_*` 蹦床，每次可能抛异常的调用都要绕道 JS，慢且占体积。
   - 换成原生 wasm EH 后，所有主流浏览器（Chrome 95+、Firefox 100+、Safari 15.2+）都支持，调用开销和 glue 体积都会下降。
   - 需要整个链接统一加这个标志并实测。
3. **release 环境去 `node`**：
   - 现在是 `-sENVIRONMENT=web,worker,node`，加 node 是为了在 Node 里跑测试。
   - 可以分两套产物：测试用一套，发布用 `web,worker`。glue 会去掉 node 分支（几 KB），收益小，顺手做即可。
4. **FS 层**：
   - glue 包含完整 MEMFS（`FS.*` 调用上百处），来源是 `mecari_load_model_file` 的 stdio 路径和 `fd_write`。
   - Web 端只用 bytes 加载，可以在 web 构建里不导出文件加载入口，再试 `-sFILESYSTEM=0`。如果 `printf` 仍需 `fd_write`，可以保留最小 stdout。
   - 预期 glue 76 KB 减到约 30 KB，gzip 后约 −10 KB。
5. `-msimd128`：热点是位运算加查表，未必能自动向量化，排在 PGO 之后评估。

---

## 5. 原生 CPU（所有平台受益）

### P1-5 arm64 nthbit 快路径

- `gloop/util/coding/elias_fano/nthbit.h` 只在 `__x86_64__` 下走 `pdep`（BMI2）快路径。arm64（所有手机和 Apple Silicon）恒走 out-of-line 的 `nthbit_internal::NthbitSlow`，即逐字节 `kBitOffset` 查表。
- 采样中 `NthbitSlow` 占 531/6631 ≈ 8%，所属的 Elias-Fano 解码整体占 ≈40%。
- 方案：export patch 给 aarch64 加 inline 快路径，两种做法：
  - 用 `__builtin_popcountll`（`cnt` 指令）逐字节定位，再查表；
  - 用 broadword select（Vigna 算法）。
- 收益：analyze 预计 −3~8%。改动 <30 行，可以用上游现有的 nthbit 测试向量验证。
- 也可以提给上游（gloop），这样就不用长期维护 patch。

### P2 / P3

- **PGO**：用 `mecari_bench` 生成 profile（`-fprofile-generate`/`-fprofile-use`），对 Elias-Fano 和特征哈希这类分支密集代码通常能快 10–20%。代价是每次升级上游都要重新生成 profile，CI 也要多一步。等 P1-5 和 ThinLTO 落地后再评估。
- **`-mcpu`/`-march`**：
  - Android arm64 可以设 `-march=armv8.2-a`。API 24 设备里仍有 armv8.0（如 A53 老机），设了有兼容风险，**不建议**。
  - iOS 15 的最低设备是 A9（armv8.0），同样不建议。
  - macOS arm64 可以安全使用 `-mcpu=apple-m1`，但桌面端不是瓶颈，收益小。
- **特征串哈希**（`AppendPieces`、`StrAppend`、`Hash32`、`idFromFingerprint` 约占 20%）：属于上游算法层面（先拼字符串再哈希）。改成增量哈希能省掉中间串，但要动上游核心，建议只作为 issue 反馈上游。
- **`memmove`/`memset` ≈19%**：需要 `-g` 构建来区分调用者。可能来自 lattice 节点向量扩容或特征缓冲清零。值得用带符号的 profile 再看一眼；若是 `std::vector` 扩容，`reserve` 一行 patch 就能解决。

### P2-4 模型加载拷贝

- 现状：
  - asset 路径会有 3 份模型数据同时存在：Flutter `ByteData`、Dart malloc 副本、上游 `AlignedByteBuffer` 的 `operator new` 副本（因为对齐要求，上游总会 memcpy）。
  - 文件路径有 2 份：`std::string` 加 `AlignedByteBuffer`。（已解决：T32 降到 1 份；0.1.1 起 POSIX 平台对 `.bin` 使用只读 mmap，堆上 0 份。）
  - readings_pitch 加载峰值 ≈3×29.5 MB。
- 建议：
  1. **不改原生**：example/文档推荐首次把 asset 落盘，之后一律 `loadModelFileAsync`，峰值降到 2 份，且没有 Dart 堆压力。
  2. **改原生**：`ReadFileToString` 直接读进 8 字节对齐的缓冲，并交给上游一个"接管所有权"的入口；或者 mmap（只读、页对齐，天然满足 8 字节对齐），峰值降到约 1 份，常驻内存还可被系统回收。这需要上游 `LoadUncompressedModelBytes` 有不拷贝的变体，要写 patch。`memory-research.md` 已列出 mmap，本条与其合并。

---

## 6. 测量与回归防护（建议同时做）

1. **真机 profile 模式基准**：本文数字都来自 Mac JIT。应在 Android arm64 真机上用 `flutter run --profile` 和 DevTools 时间线测 example 输入 330 字时的帧耗时，作为 P0-1/P1-3 的验收基线。
2. **CI 体积预算**：在 release workflow 里对每个 `build/out/<target>` 产物记录大小，比上一版增长超过 3% 就失败或告警。T26/T28 的成果需要防回退。
3. 复现工具（都在 gitignored 的 `build/` 或 scratch 下，没有进仓库）：
   - `dart run build/perf_probe.dart [pitch]`：分阶段统计 analyze/align/小调用/`Isolate.run` 的耗时。
   - `dart run build/icu_init_probe.dart`：测 ICU 首调成本。
   - 原生热点：`sample <pid> 10` 采样 `mecari_bench <model.bin>` 循环。
   - 体积归因：用 `-Wl,-map,link.map` 重链 dylib，按目标文件路径前缀汇总存活字节。

---

## 7. 不建议做的

- 模型回到 `.bin.xz` 打包：省 12% 体积，换来加载慢 38 倍。
- abseil 改 `-Oz`：T26 实测 analyze 慢 12.3%。
- Android 换 `c++_shared`，或 `-march` 抬到 armv8.2：有兼容和冲突风险。
- 关 unwind 表：会破坏崩溃回溯，收益只有约 150 KB。
- 每次 analyze 都 `Isolate.run` 并传回完整对象图：大结果的跨 isolate 复制会抵消收益，应该用常驻 worker 或紧凑二进制。
