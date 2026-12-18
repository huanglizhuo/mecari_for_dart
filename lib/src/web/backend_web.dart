/// Web (`dart:js_interop`) implementation of the internal backend interface.
///
/// Imports the T04 Emscripten ES module (`mecari_for_dart.js`, default
/// export `createMecariModule`) and marshals the C ABI exactly like
/// `native/test/web_smoke.mjs` (the T11 reference implementation):
///
/// - JS string -> `const char*`: `lengthBytesUTF8` + `_malloc` +
///   `stringToUTF8` (NUL-terminated).
/// - C string -> JS string: `UTF8ToString`, then `mecari_string_free` for
///   strings owned by the C ABI (never for the static revision string).
/// - `Uint8List` -> raw bytes: `_malloc` + write through `HEAPU8`; `HEAPU8`
///   is re-fetched after every allocation or call because memory growth
///   (`-sALLOW_MEMORY_GROWTH`) rebinds the view.
/// - `char**`/`MecariAnalysis**` out-params: 4-byte little-endian slots in
///   linear memory (wasm32 pointers).
/// - wasm32 pointers travel as JS numbers; the C ABI returns them as
///   signed i32, so they are normalized to unsigned 32-bit in Dart.
///
/// Every `_malloc` allocation is released in a `finally` block. The web has
/// no `NativeFinalizer`, so `Finalizer`s release dropped engines and
/// analyses as a fallback (explicit `dispose` is the primary path).
/// Internal only.
library;

import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import '../backend_stub.dart';
import '../types.dart';

export '../backend_stub.dart' show MecariBackend;

/// Default URL of the T04 Emscripten ES module, relative to the page.
const String _defaultModuleUrl = 'mecari_for_dart.js';

/// The ES module namespace of `mecari_for_dart.js`.
@JS()
extension type _ModuleNamespace._(JSObject _) implements JSObject {
  /// The `default` export: the `createMecariModule` factory.
  @JS('default')
  external _CreateMecariModule get createMecariModule;
}

/// The `createMecariModule` factory exported by `mecari_for_dart.js`.
@JS()
extension type _CreateMecariModule._(JSFunction _) implements JSFunction {
  /// Calls `createMecariModule(moduleArg)` via `Function.prototype.call`.
  @JS('call')
  external JSPromise<JSObject> invoke(JSObject? thisArg, JSObject moduleArg);
}

/// The module argument object of `createMecariModule`.
@JS()
extension type _ModuleArg._(JSObject _) implements JSObject {
  /// Emscripten `Module.locateFile`: resolves data file names.
  @JS('locateFile')
  external set locateFile(JSExportedDartFunction value);
}

/// The initialized Emscripten module: the C ABI exports plus the exported
/// runtime helpers. wasm32 pointers and sizes travel as JS numbers; the
/// `int` members convert implicitly.
@JS()
extension type _WasmModule._(JSObject _) implements JSObject {
  // Emscripten runtime (EXPORTED_FUNCTIONS / EXPORTED_RUNTIME_METHODS).

  /// The live wasm heap view; rebinds whenever the memory grows.
  @JS('HEAPU8')
  external JSUint8Array get heapU8;

  /// Reads the NUL-terminated UTF-8 C string at [ptr] (caller keeps
  /// ownership).
  @JS('UTF8ToString')
  external String utf8ToString(int ptr);

  /// Writes [str] plus a NUL as UTF-8 at [outPtr], at most [maxBytes].
  @JS('stringToUTF8')
  external void stringToUTF8(String str, int outPtr, int maxBytes);

  /// The number of UTF-8 bytes [str] occupies (excluding the NUL).
  @JS('lengthBytesUTF8')
  external int lengthBytesUTF8(String str);

  /// Allocates [size] bytes in the wasm heap.
  @JS('_malloc')
  external int malloc(int size);

  /// Releases a `_malloc` allocation.
  @JS('_free')
  external void free(int ptr);

  // C ABI (native/include/mecari_c_api.h).

  @JS('_mecari_init')
  external void init();

  /// The upstream revision; static string, never freed.
  @JS('_mecari_upstream_revision')
  external int upstreamRevision();

  /// Releases a `char*` owned by the C ABI.
  @JS('_mecari_string_free')
  external void stringFree(int s);

  @JS('_mecari_engine_new')
  external int engineNew();

  @JS('_mecari_engine_free')
  external void engineFree(int engine);

  @JS('_mecari_engine_load_model')
  external int engineLoadModel(
    int engine,
    int modelId,
    int data,
    int size,
    int errorOut,
  );

  @JS('_mecari_engine_load_pron_aligner')
  external int engineLoadPronAligner(
    int engine,
    int data,
    int size,
    int errorOut,
  );

  @JS('_mecari_engine_has_model')
  external int engineHasModel(int engine, int modelId);

  @JS('_mecari_engine_unload_model')
  external int engineUnloadModel(int engine, int modelId);

  @JS('_mecari_engine_has_pron_aligner')
  external int engineHasPronAligner(int engine);

  @JS('_mecari_engine_analyze')
  external int engineAnalyze(
    int engine,
    int modelId,
    int text,
    int textSize,
    int analysisOut,
    int errorOut,
  );

  @JS('_mecari_analysis_free')
  external void analysisFree(int analysis);

  @JS('_mecari_analysis_to_json')
  external int analysisToJson(int analysis);

  @JS('_mecari_analysis_align_token')
  external int analysisAlignToken(
    int engine,
    int analysis,
    int tokenIndex,
    int pronunciation,
    int mode,
    int flags,
    int jsonOut,
    int errorOut,
  );

  @JS('_mecari_analysis_align_all')
  external int analysisAlignAll(
    int engine,
    int analysis,
    int mode,
    int flags,
    int jsonOut,
    int errorOut,
  );

  @JS('_mecari_engine_align')
  external int engineAlign(
    int engine,
    int surface,
    int pronunciation,
    int mode,
    int flags,
    int jsonOut,
    int errorOut,
  );

  @JS('_mecari_to_katakana')
  external int toKatakana(int pron);

  @JS('_mecari_split_moras_json')
  external int splitMorasJson(int pron);

  @JS('_mecari_count_moras')
  external int countMoras(int pron);

  @JS('_mecari_is_special_pronunciation')
  external int isSpecialPronunciation(int pron);

  @JS('_mecari_is_foreign_script')
  external int isForeignScript(int text);
}

/// Creates the web backend: imports [moduleUrl] (default
/// `mecari_for_dart.js`, relative to the page), calls the
/// `createMecariModule` default export with a `locateFile` that resolves
/// the wasm binary next to the JS module, and waits for the wasm runtime
/// to initialize.
Future<MecariBackend> createMecariBackend({String? moduleUrl}) async {
  var url = moduleUrl ?? _defaultModuleUrl;
  // Dynamic import() rejects bare module specifiers (a URL without a
  // leading '/', './' or '../' — including `mecari_for_dart.js`), so
  // resolve page-relative URLs against the page first.
  final uri = Uri.parse(url);
  if (!uri.isAbsolute) {
    url = Uri.base.resolveUri(uri).toString();
  }
  final namespace = _ModuleNamespace._(await importModule(url.toJS).toDart);
  final moduleDir = url.substring(0, url.lastIndexOf('/') + 1);
  final moduleArg = _ModuleArg._(JSObject());
  moduleArg.locateFile = ((String path, String _) => '$moduleDir$path').toJS;
  final module = await namespace.createMecariModule
      .invoke(null, moduleArg)
      .toDart;
  final wasm = _WasmModule._(module);
  wasm.init();
  return MecariBackendWeb._(wasm);
}

/// A (wasm module, wasm32 pointer) pair used as a `Finalizer` token. The
/// attachment keeps the module reachable until the callback ran, so the
/// released object can never outlive the wasm instance that owns it.
final class _WasmRef {
  _WasmRef(this.module, this.ptr);

  final _WasmModule module;
  final int ptr;
}

/// Owns a wasm `MecariAnalysis*`; a `Finalizer` releases it when the
/// handle becomes unreachable (`dispose` is the primary release path).
final class _AnalysisHandle {
  _AnalysisHandle(this._module, this._ptr) {
    _finalizer.attach(this, _WasmRef(_module, _ptr), detach: this);
  }

  static final Finalizer<_WasmRef> _finalizer = Finalizer(
    (ref) => ref.module.analysisFree(ref.ptr),
  );

  final _WasmModule _module;
  final int _ptr;
}

/// `dart:js_interop` backend over the wasm C ABI of `mecari_for_dart.js`.
final class MecariBackendWeb implements MecariBackend {
  MecariBackendWeb._(this._module) {
    _engine = _module.engineNew().toUnsigned(32);
    _engineFinalizer.attach(this, _WasmRef(_module, _engine!), detach: this);
  }

  static final Finalizer<_WasmRef> _engineFinalizer = Finalizer(
    (ref) => ref.module.engineFree(ref.ptr),
  );

  final _WasmModule _module;
  int? _engine;

  // --- marshalling helpers (the T11 reference: web_smoke.mjs) -------------

  /// The live `HEAPU8` view; re-fetched on every use (growth-safe).
  Uint8List get _heap => _module.heapU8.toDart;

  /// Allocates [size] bytes; wasm i32 returns as a signed JS number, so
  /// the pointer is normalized to unsigned 32-bit.
  int _malloc(int size) => _module.malloc(size).toUnsigned(32);

  /// Releases an allocation made by [_malloc] (if any).
  void _free(int? ptr) {
    if (ptr != null) _module.free(ptr);
  }

  /// Writes [s] as a NUL-terminated UTF-8 string (caller frees).
  int _allocUtf8(String s) {
    final size = _module.lengthBytesUTF8(s) + 1;
    final ptr = _malloc(size);
    _module.stringToUTF8(s, ptr, size);
    return ptr;
  }

  /// Writes [bytes] into the wasm heap (caller frees). `HEAPU8` is
  /// re-fetched after `_malloc`, which may have grown the memory.
  int _allocBytes(Uint8List bytes) {
    final ptr = _malloc(bytes.length);
    if (bytes.isNotEmpty) _heap.setAll(ptr, bytes);
    return ptr;
  }

  /// Allocates a zeroed 4-byte slot for a `char**`/`MecariAnalysis**`
  /// out-param (wasm32 pointer, little-endian).
  int _allocSlot() {
    final slot = _malloc(4);
    _writePtr(slot, 0);
    return slot;
  }

  /// Reads the wasm32 pointer stored at [slot].
  int _readPtr(int slot) {
    final heap = _heap;
    return heap[slot] |
        heap[slot + 1] << 8 |
        heap[slot + 2] << 16 |
        heap[slot + 3] << 24;
  }

  /// Writes the wasm32 pointer [value] to [slot].
  void _writePtr(int slot, int value) {
    final heap = _heap;
    heap[slot] = value & 0xff;
    heap[slot + 1] = (value >> 8) & 0xff;
    heap[slot + 2] = (value >> 16) & 0xff;
    heap[slot + 3] = (value >> 24) & 0xff;
  }

  /// Reads `*error_out` after a failed call, frees the message, and throws
  /// it as a [MecariException].
  void _check(int code, int errSlot) {
    if (code == 0) return;
    final errPtr = _readPtr(errSlot);
    final message = errPtr == 0
        ? 'absl status code $code (no message)'
        : _takeString(errPtr);
    throw MecariException(code, message);
  }

  /// Reads and releases a malloc'd C string owned by the C ABI. [wasmPtr]
  /// may be a signed i32 as returned by the wasm exports.
  String _takeString(int wasmPtr) {
    final ptr = wasmPtr.toUnsigned(32);
    final result = _module.utf8ToString(ptr);
    _module.stringFree(ptr);
    return result;
  }

  /// Runs [fn] with [s] marshalled as `const char*` and frees it in a
  /// `finally` block.
  R _withUtf8<R>(String s, R Function(int ptr) fn) {
    int? ptr;
    try {
      ptr = _allocUtf8(s);
      return fn(ptr);
    } finally {
      _free(ptr);
    }
  }

  // --- MecariBackend ------------------------------------------------------

  @override
  String get upstreamRevision =>
      _module.utf8ToString(_module.upstreamRevision().toUnsigned(32));

  @override
  void loadModel(String modelId, Uint8List bytes) {
    final engine = _engine!;
    int? idPtr, dataPtr, errSlot;
    try {
      idPtr = _allocUtf8(modelId);
      dataPtr = _allocBytes(bytes);
      errSlot = _allocSlot();
      _check(
        _module.engineLoadModel(engine, idPtr, dataPtr, bytes.length, errSlot),
        errSlot,
      );
    } finally {
      _free(errSlot);
      _free(dataPtr);
      _free(idPtr);
    }
  }

  @override
  void loadModelFile(String modelId, String path) {
    throw UnsupportedError(
      'mecari_for_dart cannot read files on the web; load the model bytes '
      'with loadModel instead',
    );
  }

  @override
  Future<void> loadModelAsync(String modelId, Uint8List bytes) {
    // The wasm module is single-threaded: the load cannot leave the
    // calling (main) isolate; it runs synchronously here and the returned
    // future is already complete.
    loadModel(modelId, bytes);
    return Future<void>.value();
  }

  @override
  Future<void> loadModelFileAsync(String modelId, String path) {
    throw UnsupportedError(
      'mecari_for_dart cannot read files on the web; load the model bytes '
      'with loadModelAsync instead',
    );
  }

  @override
  void loadPronAligner(Uint8List bytes) {
    final engine = _engine!;
    int? dataPtr, errSlot;
    try {
      dataPtr = _allocBytes(bytes);
      errSlot = _allocSlot();
      _check(
        _module.engineLoadPronAligner(engine, dataPtr, bytes.length, errSlot),
        errSlot,
      );
    } finally {
      _free(errSlot);
      _free(dataPtr);
    }
  }

  @override
  void loadPronAlignerFile(String path) {
    throw UnsupportedError(
      'mecari_for_dart cannot read files on the web; load the aligner bytes '
      'with loadPronAligner instead',
    );
  }

  @override
  bool hasModel(String modelId) {
    final engine = _engine!;
    return _withUtf8(
      modelId,
      (ptr) => _module.engineHasModel(engine, ptr) != 0,
    );
  }

  @override
  bool unloadModel(String modelId) {
    final engine = _engine!;
    return _withUtf8(
      modelId,
      (ptr) => _module.engineUnloadModel(engine, ptr) != 0,
    );
  }

  @override
  bool get hasPronAligner => _module.engineHasPronAligner(_engine!) != 0;

  @override
  BackendAnalysis analyze(String modelId, String text) {
    final engine = _engine!;
    final units = utf8.encode(text);
    int? idPtr, textPtr, analysisSlot, errSlot;
    try {
      idPtr = _allocUtf8(modelId);
      textPtr = _allocBytes(units);
      analysisSlot = _allocSlot();
      errSlot = _allocSlot();
      _check(
        _module.engineAnalyze(
          engine,
          idPtr,
          textPtr,
          units.length,
          analysisSlot,
          errSlot,
        ),
        errSlot,
      );
      final handle = _AnalysisHandle(_module, _readPtr(analysisSlot));
      final json = _takeString(_module.analysisToJson(handle._ptr));
      return (handle: handle, json: json);
    } finally {
      _free(errSlot);
      _free(analysisSlot);
      _free(textPtr);
      _free(idPtr);
    }
  }

  @override
  Future<BackendDecodedAnalysis> analyzeAsync(String modelId, String text) {
    final result = analyze(modelId, text);
    return Future<BackendDecodedAnalysis>.value((
      handle: result.handle,
      data: decodeBackendAnalysis(text, result.json),
    ));
  }

  @override
  String alignToken(
    Object analysisHandle,
    int tokenIndex,
    String pronunciation,
    int mode,
    int flags,
  ) {
    final engine = _engine!;
    final handle = analysisHandle as _AnalysisHandle;
    int? pronPtr, jsonSlot, errSlot;
    try {
      pronPtr = _allocUtf8(pronunciation);
      jsonSlot = _allocSlot();
      errSlot = _allocSlot();
      _check(
        _module.analysisAlignToken(
          engine,
          handle._ptr,
          tokenIndex,
          pronPtr,
          mode,
          flags,
          jsonSlot,
          errSlot,
        ),
        errSlot,
      );
      return _takeString(_readPtr(jsonSlot));
    } finally {
      _free(errSlot);
      _free(jsonSlot);
      _free(pronPtr);
    }
  }

  @override
  String alignAll(Object analysisHandle, int mode, int flags) {
    final engine = _engine!;
    final handle = analysisHandle as _AnalysisHandle;
    int? jsonSlot, errSlot;
    try {
      jsonSlot = _allocSlot();
      errSlot = _allocSlot();
      _check(
        _module.analysisAlignAll(
          engine,
          handle._ptr,
          mode,
          flags,
          jsonSlot,
          errSlot,
        ),
        errSlot,
      );
      return _takeString(_readPtr(jsonSlot));
    } finally {
      _free(errSlot);
      _free(jsonSlot);
    }
  }

  @override
  Future<List<List<AlignedSpan>?>> alignAllAsync(
    Object analysisHandle,
    int mode,
    int flags,
  ) {
    return Future<List<List<AlignedSpan>?>>.value(
      decodeBackendAlignAll(alignAll(analysisHandle, mode, flags)),
    );
  }

  @override
  String align(String surface, String pronunciation, int mode, int flags) {
    final engine = _engine!;
    int? surfacePtr, pronPtr, jsonSlot, errSlot;
    try {
      surfacePtr = _allocUtf8(surface);
      pronPtr = _allocUtf8(pronunciation);
      jsonSlot = _allocSlot();
      errSlot = _allocSlot();
      _check(
        _module.engineAlign(
          engine,
          surfacePtr,
          pronPtr,
          mode,
          flags,
          jsonSlot,
          errSlot,
        ),
        errSlot,
      );
      return _takeString(_readPtr(jsonSlot));
    } finally {
      _free(errSlot);
      _free(jsonSlot);
      _free(pronPtr);
      _free(surfacePtr);
    }
  }

  @override
  void freeAnalysis(Object analysisHandle) {
    final handle = analysisHandle as _AnalysisHandle;
    _AnalysisHandle._finalizer.detach(handle);
    handle._module.analysisFree(handle._ptr);
  }

  @override
  String toKatakana(String pron) =>
      _withUtf8(pron, (ptr) => _takeString(_module.toKatakana(ptr)));

  @override
  String splitMorasJson(String pron) =>
      _withUtf8(pron, (ptr) => _takeString(_module.splitMorasJson(ptr)));

  @override
  int countMoras(String pron) =>
      _withUtf8(pron, (ptr) => _module.countMoras(ptr));

  @override
  bool isSpecialPronunciation(String pron) =>
      _withUtf8(pron, (ptr) => _module.isSpecialPronunciation(ptr) != 0);

  @override
  bool isForeignScript(String text) =>
      _withUtf8(text, (ptr) => _module.isForeignScript(ptr) != 0);

  @override
  void dispose() {
    final engine = _engine;
    if (engine == null) return;
    _engine = null;
    _engineFinalizer.detach(this);
    _module.engineFree(engine);
  }
}
