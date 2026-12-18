/// Native (`dart:ffi`) implementation of the internal backend interface.
///
/// Wraps the ffigen-generated `@Native` bindings (`bindings.g.dart`, asset
/// `package:mecari_for_dart/src/ffi/bindings.g.dart`) with malloc/Utf8
/// marshalling. `NativeFinalizer`s release the engine and analysis handles
/// when they become unreachable. Internal only.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../backend_stub.dart';
import '../types.dart';
import 'bindings.g.dart' as bindings;

export '../backend_stub.dart' show MecariBackend;

Future<void>? _icuInitialization;

Future<void> _initializeIcu() =>
    _icuInitialization ??= _initializeIcuInBackground();

Future<void> _initializeIcuInBackground() async {
  try {
    await Isolate.run(() => bindings.mecari_init());
  } catch (_) {
    bindings.mecari_init();
  }
}

/// Creates the native backend: initializes process-wide ICU data and
/// allocates a new engine.
///
/// [moduleUrl] has no meaning on native platforms.
Future<MecariBackend> createMecariBackend({String? moduleUrl}) async {
  if (moduleUrl != null) {
    throw ArgumentError.value(moduleUrl, 'moduleUrl', 'web-only parameter');
  }
  await _initializeIcu();
  return MecariBackendFfi();
}

/// Frees an error message reported through `error_out` (if any) and throws
/// it as a [MecariException].
Never _fail(int code, Pointer<Pointer<Char>> errorOut) {
  String message;
  final messagePtr = errorOut.value;
  if (messagePtr == nullptr) {
    message = 'absl status code $code (no message)';
  } else {
    message = messagePtr.cast<Utf8>().toDartString();
    bindings.mecari_string_free(messagePtr);
  }
  throw MecariException(code, message);
}

/// Throws [MecariException] when [code] is a non-zero `absl::StatusCode`.
void _check(int code, Pointer<Pointer<Char>> errorOut) {
  if (code != 0) _fail(code, errorOut);
}

/// Reads a heap-allocated C string and releases it with
/// `mecari_string_free` (the release function of the C ABI).
String _takeString(Pointer<Char> ptr) {
  final result = ptr.cast<Utf8>().toDartString();
  bindings.mecari_string_free(ptr);
  return result;
}

/// Owns a native `MecariAnalysis*`; a `NativeFinalizer` releases it when
/// the handle becomes unreachable (dispose is the primary release path).
final class _AnalysisHandle implements Finalizable {
  _AnalysisHandle(this._ptr) {
    _finalizer.attach(this, _ptr.cast<Void>(), detach: this);
  }

  static final NativeFinalizer _finalizer = NativeFinalizer(
    Native.addressOf<
          NativeFunction<Void Function(Pointer<bindings.MecariAnalysis>)>
        >(bindings.mecari_analysis_free)
        .cast(),
  );

  final Pointer<bindings.MecariAnalysis> _ptr;
}

/// `Isolate.run` body of `MecariBackendFfi.loadModelAsync`: loads model
/// bytes at [dataAddr] into the engine at [engineAddr] and, on failure,
/// takes the error string and throws it as a [MecariException] *inside*
/// the background isolate, so it is sent back to the caller.
///
/// Only sendable values cross the isolate boundary: the engine and data
/// pointers travel as raw addresses, reconstructed with
/// `Pointer.fromAddress` (a `Pointer` itself cannot be sent, and the
/// `Uint8List` would be copied again).
void _loadModelInBackground(
  int engineAddr,
  String modelId,
  int dataAddr,
  int size,
) {
  final engine = Pointer<bindings.MecariEngine>.fromAddress(engineAddr);
  final data = Pointer<Uint8>.fromAddress(dataAddr);
  using((arena) {
    final modelIdPtr = modelId.toNativeUtf8(allocator: arena).cast<Char>();
    final errorOut = arena<Pointer<Char>>();
    _check(
      bindings.mecari_engine_load_model(
        engine,
        modelIdPtr,
        data,
        size,
        errorOut,
      ),
      errorOut,
    );
  });
}

/// `Isolate.run` body of `MecariBackendFfi.loadModelFileAsync`: loads the
/// model file at [path] into the engine at [engineAddr]; errors are taken
/// and thrown inside the background isolate (see
/// [_loadModelInBackground]).
void _loadModelFileInBackground(int engineAddr, String modelId, String path) {
  final engine = Pointer<bindings.MecariEngine>.fromAddress(engineAddr);
  using((arena) {
    final modelIdPtr = modelId.toNativeUtf8(allocator: arena).cast<Char>();
    final pathPtr = path.toNativeUtf8(allocator: arena).cast<Char>();
    final errorOut = arena<Pointer<Char>>();
    _check(
      bindings.mecari_engine_load_model_file(
        engine,
        modelIdPtr,
        pathPtr,
        errorOut,
      ),
      errorOut,
    );
  });
}

({int handle, BackendAnalysisData data}) _analyzeInBackground(
  int engineAddr,
  String modelId,
  String text,
) {
  final engine = Pointer<bindings.MecariEngine>.fromAddress(engineAddr);
  final units = utf8.encode(text);
  Pointer<bindings.MecariAnalysis>? analysis;
  try {
    return using((arena) {
      final modelIdPtr = modelId.toNativeUtf8(allocator: arena).cast<Char>();
      final textPtr = arena<Uint8>(units.length);
      if (units.isNotEmpty) {
        textPtr.asTypedList(units.length).setAll(0, units);
      }
      final analysisOut = arena<Pointer<bindings.MecariAnalysis>>();
      final errorOut = arena<Pointer<Char>>();
      _check(
        bindings.mecari_engine_analyze(
          engine,
          modelIdPtr,
          textPtr.cast<Char>(),
          units.length,
          analysisOut,
          errorOut,
        ),
        errorOut,
      );
      analysis = analysisOut.value;
      final json = _takeString(bindings.mecari_analysis_to_json(analysis!));
      return (
        handle: analysis!.address,
        data: decodeBackendAnalysis(text, json),
      );
    });
  } catch (_) {
    if (analysis != null) {
      bindings.mecari_analysis_free(analysis!);
    }
    rethrow;
  }
}

List<List<AlignedSpan>?> _alignAll(
  int engineAddr,
  int analysisAddr,
  int mode,
  int flags,
) {
  final engine = Pointer<bindings.MecariEngine>.fromAddress(engineAddr);
  final analysis = Pointer<bindings.MecariAnalysis>.fromAddress(analysisAddr);
  return using((arena) {
    final jsonOut = arena<Pointer<Char>>();
    final errorOut = arena<Pointer<Char>>();
    _check(
      bindings.mecari_analysis_align_all(
        engine,
        analysis,
        mode,
        flags,
        jsonOut,
        errorOut,
      ),
      errorOut,
    );
    return decodeBackendAlignAll(_takeString(jsonOut.value));
  });
}

/// `dart:ffi` backend over the C ABI of `libmecari_for_dart`.
final class MecariBackendFfi implements MecariBackend, Finalizable {
  MecariBackendFfi() {
    final engine = bindings.mecari_engine_new();
    _engine = engine;
    _engineFinalizer.attach(this, engine.cast<Void>(), detach: this);
  }

  static final NativeFinalizer _engineFinalizer = NativeFinalizer(
    Native.addressOf<
          NativeFunction<Void Function(Pointer<bindings.MecariEngine>)>
        >(bindings.mecari_engine_free)
        .cast(),
  );

  Pointer<bindings.MecariEngine>? _engine;

  @override
  String get upstreamRevision =>
      bindings.mecari_upstream_revision().cast<Utf8>().toDartString();

  @override
  void loadModel(String modelId, Uint8List bytes) {
    final engine = _engine!;
    using((arena) {
      final modelIdPtr = modelId.toNativeUtf8(allocator: arena).cast<Char>();
      final dataPtr = arena<Uint8>(bytes.length);
      if (bytes.isNotEmpty) {
        dataPtr.asTypedList(bytes.length).setAll(0, bytes);
      }
      final errorOut = arena<Pointer<Char>>();
      _check(
        bindings.mecari_engine_load_model(
          engine,
          modelIdPtr,
          dataPtr,
          bytes.length,
          errorOut,
        ),
        errorOut,
      );
    });
  }

  @override
  void loadModelFile(String modelId, String path) {
    final engine = _engine!;
    using((arena) {
      final modelIdPtr = modelId.toNativeUtf8(allocator: arena).cast<Char>();
      final pathPtr = path.toNativeUtf8(allocator: arena).cast<Char>();
      final errorOut = arena<Pointer<Char>>();
      _check(
        bindings.mecari_engine_load_model_file(
          engine,
          modelIdPtr,
          pathPtr,
          errorOut,
        ),
        errorOut,
      );
    });
  }

  @override
  Future<void> loadModelAsync(String modelId, Uint8List bytes) async {
    final engineAddr = _engine!.address;
    // The bytes are copied once, here on the calling isolate; the
    // background isolate only sees the address (sending the Uint8List
    // would copy it again).
    final dataPtr = malloc<Uint8>(bytes.length);
    final dataAddr = dataPtr.address;
    final size = bytes.length;
    try {
      if (bytes.isNotEmpty) {
        dataPtr.asTypedList(size).setAll(0, bytes);
      }
      await Isolate.run(
        () => _loadModelInBackground(engineAddr, modelId, dataAddr, size),
      );
    } finally {
      malloc.free(dataPtr);
    }
  }

  @override
  Future<void> loadModelFileAsync(String modelId, String path) async {
    final engineAddr = _engine!.address;
    await Isolate.run(
      () => _loadModelFileInBackground(engineAddr, modelId, path),
    );
  }

  @override
  void loadPronAligner(Uint8List bytes) {
    final engine = _engine!;
    using((arena) {
      final dataPtr = arena<Uint8>(bytes.length);
      if (bytes.isNotEmpty) {
        dataPtr.asTypedList(bytes.length).setAll(0, bytes);
      }
      final errorOut = arena<Pointer<Char>>();
      _check(
        bindings.mecari_engine_load_pron_aligner(
          engine,
          dataPtr,
          bytes.length,
          errorOut,
        ),
        errorOut,
      );
    });
  }

  @override
  void loadPronAlignerFile(String path) {
    final engine = _engine!;
    using((arena) {
      final pathPtr = path.toNativeUtf8(allocator: arena).cast<Char>();
      final errorOut = arena<Pointer<Char>>();
      _check(
        bindings.mecari_engine_load_pron_aligner_file(
          engine,
          pathPtr,
          errorOut,
        ),
        errorOut,
      );
    });
  }

  @override
  bool hasModel(String modelId) {
    final engine = _engine!;
    return using((arena) {
      final modelIdPtr = modelId.toNativeUtf8(allocator: arena).cast<Char>();
      return bindings.mecari_engine_has_model(engine, modelIdPtr);
    });
  }

  @override
  bool unloadModel(String modelId) {
    final engine = _engine!;
    return using((arena) {
      final modelIdPtr = modelId.toNativeUtf8(allocator: arena).cast<Char>();
      return bindings.mecari_engine_unload_model(engine, modelIdPtr);
    });
  }

  @override
  bool get hasPronAligner => bindings.mecari_engine_has_pron_aligner(_engine!);

  @override
  BackendAnalysis analyze(String modelId, String text) {
    final engine = _engine!;
    final units = utf8.encode(text);
    return using((arena) {
      final modelIdPtr = modelId.toNativeUtf8(allocator: arena).cast<Char>();
      final textPtr = arena<Uint8>(units.length);
      if (units.isNotEmpty) {
        textPtr.asTypedList(units.length).setAll(0, units);
      }
      final analysisOut = arena<Pointer<bindings.MecariAnalysis>>();
      final errorOut = arena<Pointer<Char>>();
      _check(
        bindings.mecari_engine_analyze(
          engine,
          modelIdPtr,
          textPtr.cast<Char>(),
          units.length,
          analysisOut,
          errorOut,
        ),
        errorOut,
      );
      final handle = _AnalysisHandle(analysisOut.value);
      final json = _takeString(bindings.mecari_analysis_to_json(handle._ptr));
      return (handle: handle, json: json);
    });
  }

  @override
  Future<BackendDecodedAnalysis> analyzeAsync(
    String modelId,
    String text,
  ) async {
    final engineAddr = _engine!.address;
    final result = await Isolate.run(
      () => _analyzeInBackground(engineAddr, modelId, text),
    );
    final handle = _AnalysisHandle(
      Pointer<bindings.MecariAnalysis>.fromAddress(result.handle),
    );
    return (handle: handle, data: result.data);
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
    return using((arena) {
      final pronPtr = pronunciation.toNativeUtf8(allocator: arena).cast<Char>();
      final jsonOut = arena<Pointer<Char>>();
      final errorOut = arena<Pointer<Char>>();
      _check(
        bindings.mecari_analysis_align_token(
          engine,
          handle._ptr,
          tokenIndex,
          pronPtr,
          mode,
          flags,
          jsonOut,
          errorOut,
        ),
        errorOut,
      );
      return _takeString(jsonOut.value);
    });
  }

  @override
  String alignAll(Object analysisHandle, int mode, int flags) {
    final engine = _engine!;
    final handle = analysisHandle as _AnalysisHandle;
    return using((arena) {
      final jsonOut = arena<Pointer<Char>>();
      final errorOut = arena<Pointer<Char>>();
      _check(
        bindings.mecari_analysis_align_all(
          engine,
          handle._ptr,
          mode,
          flags,
          jsonOut,
          errorOut,
        ),
        errorOut,
      );
      return _takeString(jsonOut.value);
    });
  }

  @override
  Future<List<List<AlignedSpan>?>> alignAllAsync(
    Object analysisHandle,
    int mode,
    int flags,
  ) {
    final engineAddr = _engine!.address;
    final analysisAddr = (analysisHandle as _AnalysisHandle)._ptr.address;
    return Isolate.run(() => _alignAll(engineAddr, analysisAddr, mode, flags));
  }

  @override
  String align(String surface, String pronunciation, int mode, int flags) {
    final engine = _engine!;
    return using((arena) {
      final surfacePtr = surface.toNativeUtf8(allocator: arena).cast<Char>();
      final pronPtr = pronunciation.toNativeUtf8(allocator: arena).cast<Char>();
      final jsonOut = arena<Pointer<Char>>();
      final errorOut = arena<Pointer<Char>>();
      _check(
        bindings.mecari_engine_align(
          engine,
          surfacePtr,
          pronPtr,
          mode,
          flags,
          jsonOut,
          errorOut,
        ),
        errorOut,
      );
      return _takeString(jsonOut.value);
    });
  }

  @override
  void freeAnalysis(Object analysisHandle) {
    final handle = analysisHandle as _AnalysisHandle;
    _AnalysisHandle._finalizer.detach(handle);
    bindings.mecari_analysis_free(handle._ptr);
  }

  @override
  String toKatakana(String pron) {
    return using((arena) {
      final pronPtr = pron.toNativeUtf8(allocator: arena).cast<Char>();
      return _takeString(bindings.mecari_to_katakana(pronPtr));
    });
  }

  @override
  String splitMorasJson(String pron) {
    return using((arena) {
      final pronPtr = pron.toNativeUtf8(allocator: arena).cast<Char>();
      return _takeString(bindings.mecari_split_moras_json(pronPtr));
    });
  }

  @override
  int countMoras(String pron) {
    return using((arena) {
      final pronPtr = pron.toNativeUtf8(allocator: arena).cast<Char>();
      return bindings.mecari_count_moras(pronPtr);
    });
  }

  @override
  bool isSpecialPronunciation(String pron) {
    return using((arena) {
      final pronPtr = pron.toNativeUtf8(allocator: arena).cast<Char>();
      return bindings.mecari_is_special_pronunciation(pronPtr);
    });
  }

  @override
  bool isForeignScript(String text) {
    return using((arena) {
      final textPtr = text.toNativeUtf8(allocator: arena).cast<Char>();
      return bindings.mecari_is_foreign_script(textPtr);
    });
  }

  @override
  void dispose() {
    final engine = _engine;
    if (engine == null) return;
    _engine = null;
    _engineFinalizer.detach(this);
    bindings.mecari_engine_free(engine);
  }
}
