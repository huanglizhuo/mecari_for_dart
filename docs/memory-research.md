# mecari_for_dart 内存消耗与释放调研

## 结论摘要

当前内存消耗主要由两部分决定：**已加载模型常驻内存**和**仍存活的分析结果**。没有一个固定的“项目内存大小”。

- 空原生引擎只增加约 **0.05 MiB** malloc 活跃量。
- 五个模型全部加载后，模型自身及分析器资源约占 **108.3 MiB**；连同 ICU、aligner 和少量运行时分配，malloc 活跃量比初始值增加 **110.2 MiB**。
- Flutter 示例默认只加载 `readingsPitch + aligner` 时，可估算原生常驻部分约 **31.1 MiB**，另加一份分析结果、Dart/Flutter 对象和渲染资源。
- 最大热点是分析调试数据：10,000 字的一份结果增加约 **33.4 MiB**（readings）或 **119.6 MiB**（readingsPitch）malloc 活跃量。当前 C ABI 不使用上游生成的 lattice/accent 可视化 JSON，却仍为每份结果保存它们。
- macOS 上显式 `dispose` 后，模型和分析对应的 malloc 活跃量均能释放。1,000 次 create/load/analyze/dispose 的 RSS 增长为 **11.6 MiB**，通过现有 20 MiB 压力测试阈值；本次没有发现 macOS 原生持续泄漏证据。
- `Mecari.dispose()` **不会级联释放仍存活的 `MecariAnalysis`**。必须先释放所有分析，再释放引擎。
- RSS 不回落不等于泄漏：原生分配器会保留空闲页。Web 更明确：Wasm 线性内存只能增长，不能缩小。实测 Web 释放引擎后堆容量完全不变。
- 最优先做两件事：**绑定层关闭 debug/visualization 数据生成**，以及**缩短 analysis 生命周期、限制长文本峰值**。模型卸载、`.bin` 文件加载和 Web 实例重建属于后续手段。

## 调研范围与测量方法

### 环境

- macOS arm64，Dart 3.13.7，本地 `build/out/macos-arm64/libmecari_for_dart.dylib`。
- Native 测量是纯 Dart CLI 进程，不包含 Flutter engine；Flutter 应用的完整 RSS 会更高。
- Web 测量使用 Node 26 和当前 `build/out/web` 的 Emscripten C ABI；它准确反映 Wasm 线性内存，但不包含浏览器中额外的 Dart/JS 对象和渲染开销。
- 模型为仓库当前 `models-20261212` 文件；长文本为 `test/fixtures/sentences.txt` 拼接后的 10,000 个 UTF-16 code units，产生 6,748 个 token。

### 指标

1. `ProcessInfo.currentRss`：进程当前 RSS，包含 Dart VM、动态库、栈、共享页等，不能全部归因于 Mecari。
2. `ProcessInfo.maxRss`：进程 RSS 高水位，释放后不会下降。
3. macOS `malloc_zone_statistics(nullptr, ...)` 的 `size_in_use`：所有 malloc zone 的活跃分配，仍可能包含 Dart VM 的 native 分配；在相同进程内做前后差分，可近似观察引擎原生对象的生命周期。
4. Web `HEAPU8.byteLength`：Wasm 线性内存容量，包含已释放但留给分配器复用的块，不是当前存活对象大小。

临时探针位于被 git 忽略的 `build/memory_probe.dart` 和 `build/web_memory_probe.mjs`。所有数字均为本机单次测量，适合判断数量级和释放行为，不应直接当作其他平台的固定预算。

## 所有权与释放路径

| 资源 | 分配位置 | 当前释放路径 | 生命周期结论 |
|---|---|---|---|
| 引擎 | `native/src/mecari_c_api.cc:187` | `Mecari.dispose` → `mecari_engine_free` → `delete`；finalizer 兜底 | 显式释放后引擎析构 |
| 模型 FlatBuffer | 上游 `AlignedByteBuffer` 完整复制输入，`mecari_web_demo_core.cc:82-130` | 引擎的 `models_` map 持有 `unique_ptr`，引擎析构时释放 | 没有单模型 unload API |
| aligner | `mecari_web_demo_core.cc:618-627` | 引擎析构 | 约 0.53 MiB |
| ICU 公共数据 | `wasm_icu_init.cc:49-97` | 进程生命周期，要求一直有效 | 引擎 dispose 不能回收，约 1.38 MiB |
| 原生 analysis | `mecari_c_api.cc:171-174,292-301` | `MecariAnalysis.dispose` → `delete`；finalizer 兜底 | 独立于引擎分配，不会随引擎自动 delete |
| analysis 调试字符串 | `WebDemoAnalysisResult.lattice_json/accent_lattice_json` | analysis 析构 | 当前 Dart API 不读取，却占据大量内存 |
| Dart token/result 对象 | JSON decode 后的 `MecariAnalysis`、`MecariToken` 等 | Dart GC | analysis dispose 只释放 native handle，不立即销毁 Dart 字段 |
| FFI 临时字符串/字节 | `backend_ffi.dart` 的 arena、`malloc` | `using` 或 `finally` | 路径完整 |
| C ABI 返回字符串 | `CopyCString` | `mecari_string_free` | Dart Native/Web 均有对应释放 |
| Web 临时 `_malloc` | `backend_web.dart` | 各调用 `finally` 中 `_free` | 路径完整，但 Wasm heap 不缩小 |

### finalizer 的正确定位

- Native 使用 `NativeFinalizer`，显式 dispose 时先 `detach` 再 free，避免二次释放：`lib/src/ffi/backend_ffi.dart:358-362,405-411`。
- Web 使用普通 `Finalizer`：`lib/src/web/backend_web.dart:221-245,524-528,551-557`。
- Dart 官方说明 `NativeFinalizer` 会尽可能早运行，但没有确定的时间点；普通 `Finalizer` 甚至不保证最终运行。因此二者都只能兜底，不能代替 `dispose`。
- 两处 `NativeFinalizer.attach` 当前没有传 `externalSize`，VM 没有得到这些大对象的 native 大小提示。不过补上该提示也只能改善 GC 调度，不能提供确定释放。

官方来源：[NativeFinalizer](https://api.dart.dev/dart-ffi/NativeFinalizer-class.html)、[NativeFinalizer.attach](https://api.dart.dev/dart-ffi/NativeFinalizer/attach.html)、[Finalizer](https://api.dart.dev/dart-core/Finalizer-class.html)。

## Native 实测

### 模型常驻内存

下表的“活跃量增量”是在 ICU 已初始化后逐个加载模型的 malloc 差分；文件大小使用精确字节换算为 MiB。

| 内容 | 文件大小 | malloc 活跃量增量 | 说明 |
|---|---:|---:|---|
| 空引擎 | — | 0.05 MiB | 空引擎 dispose 后回到基线 |
| ICU 公共数据 | — | 1.38 MiB | 进程生命周期，不能随引擎释放 |
| pron aligner | 0.53 MiB | 0.53 MiB | 基本是完整 FlatBuffer 副本 |
| readings | 16.47 MiB | 18.70 MiB | FlatBuffer + analyzer 资源 |
| readingsPitch | 28.10 MiB | 29.14 MiB | 同上 |
| prons | 16.46 MiB | 17.31 MiB | 同上 |
| pronsPitch | 28.01 MiB | 29.05 MiB | 同上 |
| tenji | 14.02 MiB | 14.06 MiB | 同上 |
| 五模型合计 | 103.07 MiB | **108.26 MiB** | 每个模型一直保留到引擎释放 |

五模型和 aligner 全部加载时：

- 进程 RSS：约 **374.7 MiB**，初始约 197.1 MiB，增量约 177.6 MiB。
- malloc 活跃量：约 **112.1 MiB**，比初始增加 **110.2 MiB**。
- 引擎 dispose 后：malloc 活跃量降到约 **4.7 MiB**；RSS 仍约 **374.8 MiB**。

RSS 与 malloc 的差额包含运行时、动态库、ICU 其他数据、分配器空闲容量等。释放后 RSS 不降不能据此判定泄漏。

### 分析结果内存

| 场景 | malloc 活跃量增量 | 释放行为 |
|---|---:|---|
| 第一份短文本 readingsPitch 分析 | 145.1 KiB | dispose 后释放 |
| 1,000 份短文本分析同时保留 | 67.60 MiB | 全部 dispose 后回到模型基线 +0.32 MiB |
| 一份 10,000 字 readings 分析 | **33.37 MiB** | dispose 后释放 |
| 一份 10,000 字 readingsPitch 分析 | **119.56 MiB** | dispose 后释放 |
| 100 份 10,000 字 readingsPitch 分析 | **12.67 GiB** | 全部 dispose 后回到模型基线 +0.79 MiB |

长文本 readingsPitch 的进程表现：

- 模型加载后 RSS 约 292.9 MiB。
- 一份分析保留时 RSS 约 438.1 MiB，期间 `maxRss` 约 531.0 MiB。
- 100 份保留时 RSS 峰值约 **9.73 GiB**。
- 100 份全部 dispose 后，malloc 活跃量已经回落，但 RSS 仍约 **3.57 GiB**，说明分配器保留了大量空闲页。

声调版一份长文本比非声调版多约 **86.2 MiB**，与上游 accent trellis/debug 数据路径一致。

### 根因：当前绑定生成了不需要的可视化数据

上游 `MecariWebDemoEngine::Analyze` 当前执行：

- `JapaneseLatticeMecari lattice(/*debug=*/true)` 或对应的 PronOnly debug lattice：`mecari_web_demo_core.cc:666-710`。
- 为每份结果生成并保存 `result.lattice_json`。
- 声调模型还生成并保存 `result.accent_lattice_json`。

这些字符串定义在 `mecari_web_demo_core.h:102-110`。当前 `native/src/mecari_c_api.cc:303-355` 只序列化 token、normalization 和 pronunciation，完全不读取这两个 JSON 字段。上游 debug 开关还会记录 feature vector/score 调试信息，例如 `japanese_feature_extractor.h:769-771` 和 `japanese_analyzer_with_linear_accent_scorer.h:663-666`。

因此当前既支付 debug lattice 的瞬时分配，又支付可视化 JSON 的常驻分配。这是长文本内存异常高的首要优化对象。

### dispose 顺序

实测一份长文本 readingsPitch 分析存活时：

1. 模型加载后的 malloc 活跃量为 35.50 MB（十进制）。
2. 分析后为 160.87 MB。
3. 先执行 `mecari.dispose()` 后降到 130.31 MB，下降的是模型部分；analysis 的约 125.37 MB 仍然存活。
4. 再执行 `analysis.dispose()` 后降到 5.38 MB。

这与 C ABI 的所有权实现一致。`native/include/mecari_c_api.h:31` 还规定 analysis 不得比 engine 活得更久，所以正确顺序是：

```dart
final mecari = await Mecari.create();
try {
  mecari.loadModelFile(MecariModel.readings, 'mecari_readings.bin');
  final analysis = mecari.analyze('東京へ行く', model: MecariModel.readings);
  try {
    // 使用 analysis。
  } finally {
    analysis.dispose();
  }
} finally {
  mecari.dispose();
}
```

### 重复生命周期与重复加载

现有压力测试实际启用后通过：

```text
dart test -P stress test/stability_test.dart
STRESS rss_100_bytes=386924544 rss_1000_bytes=399114240 growth_bytes=12189696
All tests passed
```

即第 100 到第 1,000 次 create/load/analyze/dispose 之间 RSS 增长 **11.63 MiB**，低于 20 MiB 阈值。默认 `dart test` 会跳过该测试，必须加 `-P stress`。

同一引擎重复加载 readingsPitch 20 次：

- 第 1、2、20 次后的 malloc 活跃量完全相同，未累积常驻模型。
- 第 2 次出现约 30 MiB 的额外 RSS 高水位，符合“新 holder 构造完成后才替换旧 holder”的瞬时旧+新峰值。
- 引擎 dispose 后模型活跃分配释放。

`dart_test.yaml:4-6` 另记录 Linux 上该生命周期测试曾增长 43.5 MiB，尚未调查；本次没有重测 Linux，因此不能把 macOS 结论扩展为所有平台无泄漏。

### `.bin` 与 `.bin.xz`

以 readingsPitch 为例，使用独立进程测量 `loadModelFile`：

| 输入 | 加载耗时 | 加载后 malloc 活跃量 | 进程 RSS 高水位 |
|---|---:|---:|---:|
| 未压缩 `.bin` | 66 ms | 35.49 MB | 295.2 MiB |
| `.bin.xz` | 555 ms | 35.49 MB | 345.9 MiB |

两者常驻大小相同；xz 本例峰值高约 **50.6 MiB**，加载约 **8.4 倍**耗时。现有 README 推荐 `.bin` 的方向正确。Native 可读取文件时，`loadModelFileAsync` 还可避免 Dart bytes 和 FFI 输入副本；Flutter asset 的 bytes API 在加载期间会同时存在 asset bytes、FFI 副本和引擎 FlatBuffer 副本。

## Web / WebAssembly 实测

当前链接配置为 `INITIAL_MEMORY=67108864` 和 `ALLOW_MEMORY_GROWTH=1`：`native/bazel/BUILD:95-98`。

| 场景 | Wasm heap 容量 | dispose 后容量 |
|---|---:|---:|
| 模块初始化、空引擎 | 64 MiB | 64 MiB |
| 五模型 + aligner 加载 | 167.06 MiB | **167.06 MiB** |
| readingsPitch + 一份 10,000 字分析 | 330.5 MiB | **330.5 MiB** |

Node RSS 在五模型场景约 299.5 MiB，在长文本分析场景约 417.3 MiB，释放引擎后同样没有明显下降。

这是平台语义，不是 C++ delete 未执行：

- WebAssembly 有 `memory.size`、`memory.grow`，没有 shrink 指令：[WebAssembly Core：Memory Instructions](https://webassembly.github.io/spec/core/syntax/instructions.html#memory-instructions)。
- Emscripten 的 dlmalloc 设置 `MORECORE_CANNOT_TRIM=1`：[Emscripten dlmalloc.c](https://github.com/emscripten-core/emscripten/blob/main/system/lib/dlmalloc.c)。
- `ALLOW_MEMORY_GROWTH` 会更换增长后的 buffer/view：[Emscripten 设置](https://emscripten.org/docs/tools_reference/settings_reference.html#allow-memory-growth)。当前 Dart 每次重新读取 `HEAPU8` 的处理正确。

所以 Web 优化目标应是**压低历史最高峰值**和**让相同工作负载在预热后进入平台期**，不是要求每次 dispose 后 heap 缩小。若必须重置容量，需要丢弃整个 Emscripten 实例的全部引用并在下次重新创建；实际回收时间由浏览器 GC 决定。当前 dispose 只 free engine，不销毁 module。只要仍保留 backend 或 analysis/module 引用，实例也不能被 GC。

## Flutter 示例的具体问题

`example/lib/main.dart` 的正常输入路径已经会释放旧 analysis，State dispose 也会释放当前 analysis 和 engine，这是正确基础。

仍有四个内存问题：

1. **模型只加载不卸载**：`_ensureModelLoaded` 在 `hasModel` 为 false 时加载，所有切换过的模型都留在同一个引擎中。遍历五个模型后，仅模型就从默认约 29.1 MiB 增至合计约 108.3 MiB。
2. **新旧 analysis 短暂同时存活**：新分析在第 171 行创建，旧分析到第 176 行才 dispose。长文本时会出现至少两份大结果，加上新分析自身的瞬时分配。
3. **为保留工具栏重新对齐而长期持有 native analysis**：`_analysis` 一直保留到下次输入或页面退出。其 Dart tokens 已经解码，但 native debug JSON 也一直保留。
4. **加载中退出依赖 finalizer**：`State.dispose` 捕获 engine 的 `StateError` 后依赖 finalizer。该路径不具备及时释放保证。

此外，应用没有输入长度或并发分析预算；粘贴长文本会触发上述数十到数百 MiB 的单次结果。

## 优化建议（按优先级）

### P0：关闭绑定层不需要的 debug/visualization 数据

通过 `native/patches/` 或 staging overlay 给上游 `Analyze` 增加类似 `include_visualizations` 的参数，默认保持上游 web demo 行为；C ABI 调用时传 false：

- 使用 `debug=false` 构造 lattice。
- 不调用 `LatticeToVizJson`。
- 不调用 `AccentTrellisToVizJson`。
- 保持 token、accent 预测结果和 normalization edits 不变。

这同时减少 CPU、瞬时分配和结果常驻内存。当前基线是 10,000 字一份结果 33.4/119.6 MiB；补丁后应复测并建立预算，预期是数量级改善，准确节省量由 A/B 结果确定。所有 golden、token position、pitch 和 align 测试都应通过。

在补丁落地前，应用侧立即采取：

- 按自然句边界分批处理并逐份 dispose；不要任意切断可能改变分词/声调的上下文。
- 对可粘贴输入设置长度预算，长文本限制并发为 1。
- 提取所需 Dart 数据后立刻 dispose，不保留 analysis 列表。

### P0：把显式生命周期作为正式契约

- 文档明确“先 dispose 所有 analysis，再 dispose engine”，示例统一使用嵌套 `try/finally`。
- 可考虑让 `Mecari` 跟踪 live analyses，在引擎 dispose 时级联释放；至少增加调试断言，避免违反 C ABI 的 engine/analysis 顺序。
- 页面在模型加载中退出时，注册 `_modelLoad` 完成后的异步清理，而不是仅捕获 `StateError` 后等待 finalizer。
- 对 Flutter 示例，在内存优先模式下先释放旧 analysis 再创建新分析；代价是新分析失败时旧结果已无法保留。

### P1：提供模型卸载或只保留当前模型

两个可行方案：

1. 新增 `mecari_engine_unload_model` 和 `Mecari.unloadModel`，内部 `models_.erase(model_id)`；unload 与 load/analyze 的并发规则必须和 load 一致。
2. 不改原生代码，在切换模型时先释放 analyses，再销毁旧引擎、创建新引擎并只加载当前模型。

对当前示例，只保留 readingsPitch 而不是五个模型，可减少约 **79.1 MiB** 模型常驻量。重建引擎的成本是重新加载模型；ICU 的约 1.38 MiB 仍在进程内。长期复用一个只加载所需模型的引擎，比每次分析都重建引擎更能减少分配器抖动。

### P1：缩短 analysis 的 native 生命周期

关闭 debug 数据后，进一步减少原生/Dart 双份结果：

- Flutter 示例可只保存 `RubyFlow` 等纯 Dart 渲染结果，渲染完成立即 dispose analysis；工具栏选项变化时重新 analyze。代价是增加 CPU。
- 或提供 `releaseNative()`：释放 handle 后仍允许读取已解码 Dart tokens，但禁止 `alignToken`。这样调用方可在“不再对齐”时提前释放。
- 对批处理提供“分析并提取/对齐后自动释放”的 API，避免调用方遗漏。

不建议为了省内存立即销毁仍要对齐的 handle；应先确定调用路径是否还需要 `alignToken`。

### P1：继续优先未压缩文件加载，减少加载期副本

- 沿用示例的 `.bin` 选择，避免 xz 的解压输出和压缩输入同时存在。
- Native 文件可用时优先 file API，避免 Dart → FFI 的整份模型复制。
- 已调用 `hasModel` 的模型不要重复加载；重复加载虽不累积，但会产生旧+新峰值。

### P1：Web 以峰值预算和实例生命周期为主

- 首先落地 P0，否则一次长文本就把 heap 推至数百 MiB，之后无法缩回。
- 稳态复用 engine/module，让释放块被后续调用复用。
- 页面/功能永久退出时，释放 analyses 和 engine，并丢弃 `Mecari`、backend、analysis 以及 module 的全部引用。
- 如果业务要求硬重置，可将引擎放入专用 Web Worker，在结束时 terminate worker，下次重新实例化；需要权衡模型重新下载/加载和 Wasm 编译成本。

### P2：模型文件 mmap 与跨引擎共享

Native 未压缩模型目前会完整复制到 anonymous heap。后续可研究对 `.bin` 使用只读 mmap：

- FlatBuffer 可引用 page-aligned 文件映射，减少 heap 副本，文件页在内存压力下更容易由系统回收。
- 必须保证映射寿命覆盖 analyzer 和全部使用路径，并处理 iOS/Android 文件访问及 Windows 差异。
- RSS 仍会随着实际访问页面而增加，不能把 mmap 当作“零内存”。

多个 engine/isolate 各自加载同一模型会复制多份。应用可用一个专用 worker isolate 串行处理请求，向其他 isolate 传递纯数据结果，避免每 isolate 一份模型。跨 engine 的 C++ 共享模型 registry 也能去重，但所有权、并发和卸载复杂度更高，应排在后面。

### P2：测量、压力测试与内存压力响应

- 增加可选的 native 使用量统计：模型 buffer 字节、analysis token/debug 字节、live handle 数，避免只看 RSS。
- 压力测试同时断言“重复工作后的活跃分配进入平台期”和 RSS 预算；RSS 单独不足以定位泄漏。
- 增加长文本 readings/readingsPitch 回归、先 engine 后 analysis 的生命周期测试、模型 unload/reload 测试。
- Web 记录 `HEAPU8.byteLength`，调试构建增加 `mallinfo()` 或 `--memoryprofiler`；预热后重复负载应趋于平台期，而不是要求 heap shrink。
- 使用 ASan/LSan 做真正的泄漏检查，并补测 Linux 已记录的 43.5 MiB RSS 增长。
- Flutter 可在 `didHaveMemoryPressure` 中清理可重建模型缓存和不再使用的 analyses，不要销毁仍在执行调用的引擎。
- `externalSize` 可作为最后的 GC 调度改进，但应由真实 native 统计驱动，并继续以显式 dispose 为主路径。

官方测量与平台资料：[ProcessInfo.currentRss](https://api.dart.dev/dart-io/ProcessInfo/currentRss.html)、[ProcessInfo.maxRss](https://api.dart.dev/dart-io/ProcessInfo/maxRss.html)、[Flutter DevTools Memory](https://docs.flutter.dev/tools/devtools/memory)、[Flutter State.dispose](https://api.flutter.dev/flutter/widgets/State/dispose.html)、[Flutter memory pressure](https://api.flutter.dev/flutter/widgets/WidgetsBindingObserver/didHaveMemoryPressure.html)、[Emscripten 内存调试](https://emscripten.org/docs/porting/Debugging.html#memory)。

## 建议落地顺序

1. 先加输入长度/分批与严格 dispose，控制线上峰值。
2. 做 visualization-off 原生补丁并 A/B 测量，这是最大收益点。
3. 示例改为只保留当前模型，减少新旧 analysis 重叠。
4. 增加单模型 unload，完善加载中退出清理。
5. 为 Web 设计 module/worker 的最终退出策略。
6. 最后评估 mmap、跨引擎共享和 GC `externalSize` 提示。

## 复现命令

```bash
# 现有生命周期压力测试（默认预设会跳过 stress）
dart test -P stress test/stability_test.dart

# Native 模型、分析和加载对比
dart run build/memory_probe.dart models
dart run build/memory_probe.dart analysis
dart run build/memory_probe.dart short readingsPitch
dart run build/memory_probe.dart engineFirst
dart run build/memory_probe.dart load readingsPitch
dart run build/memory_probe.dart load readingsPitch xz
dart run build/memory_probe.dart reload readingsPitch

# Web C ABI / Wasm heap
node build/web_memory_probe.mjs models
node build/web_memory_probe.mjs analysis
```

## 修复结果（T30/T31）

两项最高优先级建议已按 T30/T31 落地，原始基线数据保留在上文不动。

### T30：关闭绑定层不需要的 visualization 数据 + C ABI 单模型 unload

`native/patches/mecari_web_demo_optional_visualizations.patch`（经 staging
overlay 应用，不改 `third_party/mecari/`）给上游 `Analyze` 增加
`include_visualizations` 参数（默认 true，上游 web demo 行为不变），C ABI 以
false 调用：lattice 以 `debug=false` 构造，不再生成
`lattice_json`/`accent_lattice_json`。token、声调预测和 normalization 结果
不变（smoke golden、Dart golden 全过）。同时新增 C ABI
`mecari_engine_unload_model`（wasm 导出已同步），对应上文 P0（可视化数据）
与 P1（单模型 unload）。

10,000 字一份结果保留时的前后对比（macOS arm64 malloc 活跃量 / Node
`HEAPU8.byteLength`，详见 `docs/tasks/reports/T30.md`）：

| 指标 | 修复前 | 修复后 |
|---|---:|---:|
| readings `delta_mallocInUse` | 33.37 MiB | 1.25 MiB |
| readingsPitch `delta_mallocInUse` | 119.56 MiB | 1.33 MiB |
| Web 峰值 wasm heap | 330.5 MiB | 64 MiB（回到初始值，dispose 后无变化） |

剩余的 ~1.3 MiB 是真实的 token/JSON 载荷，进一步下降需要缩短 analysis
生命周期（下文 P1），而不是继续关数据。长文本分析的常驻内存不再是首要
矛盾，但 Web 线性内存只增不减的语义没变：足够大的输入仍会永久抬高高水位，
峰值预算指引仍适用。

### T31：Dart unload API 与 example 生命周期

**Dart/JS 绑定**：`MecariBackend.unloadModel`（FFI 参照 `hasModel`，Web 走
`_mecari_engine_unload_model`），公开为 `Mecari.unloadModel(model)` 与
`unloadModelById(id)`。先 `_ensureUsable()`：dispose 后或 async load 进行中
抛 `StateError`。返回是否实际卸载，重复 unload 返回 false。dartdoc 明确：
unload 不得与其他调用并发；engine 不级联释放 analysis（调用方仍须先 dispose
全部 analysis 再 dispose engine）。没有引入 engine/analysis 强引用追踪或级联
delete——那会使 analysis finalizer 失效或产生二次释放。

**example 决策**（`example/lib/main.dart`）：

1. 只保留当前模型：`_ensureModelLoaded` 在目标模型加载成功（或已加载）后
   遍历 `MecariModel.values`，卸载所有非目标且已加载的模型。选择"新模型
   成功后再卸载旧模型"——切换失败时旧模型仍可用；切换期间允许短暂两份
   模型共存，不重建引擎。切换五次后常驻模型从合计约 108.3 MiB 回到单份
   （readingsPitch 约 29.1 MiB）。
2. 缩短 analysis 重叠：`_rerun` 把旧 analysis 保留到新模型加载完成、序号
   和 mounted 检查通过之后，在真正 `analyze` 前 dispose——不再出现两份长
   文本结果加新分析瞬时分配的重叠。新 analyze 或模型加载失败时清空对已
   disposed analysis 的引用和旧 RubyFlow，只显示错误，工具栏回调不会再对
   已 disposed analysis 调 align。
3. 退出清理不再依赖 finalizer：`State.dispose` 仍同步释放当前 analysis；
   engine 在 async load 进行中不能立即 dispose 时，捕获 engine 与已记录的
   `_modelLoad`，在成功/失败两条路径完成后 dispose（`unawaited` 丢弃
   Future）。该链条同时覆盖其后排队的加载。排队中的加载在 unmount 后直接
   返回：不 `setState`、不启动新加载。
4. 保留为工具栏对齐持有的一份 analysis 不变（T30 已使其紧凑到 ~1.3 MiB
   量级），未做输入分句、Worker 隔离或 `releaseNative`。

对应测试：`test/mecari_test.dart` 的 model unloading 组（Native/Web 共用），
`example/integration_test/app_test.dart` 的"模型加载中移除 app"用例。
