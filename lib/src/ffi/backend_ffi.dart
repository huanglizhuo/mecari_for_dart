/// Native (`dart:ffi`) implementation of the internal backend interface.
///
/// Wraps the ffigen-generated `@Native` bindings (`bindings.g.dart`, asset
/// `package:mecari_for_dart/src/ffi/bindings.g.dart`) with malloc/Utf8
/// marshalling. A `NativeFinalizer` releases the engine when it becomes
/// unreachable. Internal only.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../backend_stub.dart';
import '../decode.dart';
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

/// `Isolate.run` body of `MecariBackendFfi.loadModel`: loads model bytes at
/// [dataAddr] into the engine at [engineAddr]; errors are thrown as
/// [MecariException] *inside* the background isolate, so they are sent back
/// to the caller.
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

/// `Isolate.run` body of `MecariBackendFfi.loadModelFile`.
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

/// `Isolate.run` body of `MecariBackendFfi.analyze`: analyze, optionally
/// align every token, decode, and free the native analysis, all in one
/// background call. Returns a plain Dart value.
MecariAnalysis _analyzeInBackground(
  int engineAddr,
  String modelId,
  String text,
  ({int mode, int flags})? furigana,
) {
  final engine = Pointer<bindings.MecariEngine>.fromAddress(engineAddr);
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
    final analysis = analysisOut.value;
    try {
      final json = _takeString(bindings.mecari_analysis_to_json(analysis));
      String? furiganaJson;
      if (furigana != null) {
        final jsonOut = arena<Pointer<Char>>();
        _check(
          bindings.mecari_analysis_align_all(
            engine,
            analysis,
            furigana.mode,
            furigana.flags,
            jsonOut,
            errorOut,
          ),
          errorOut,
        );
        furiganaJson = _takeString(jsonOut.value);
      }
      return decodeAnalysis(text, json, furiganaJson);
    } finally {
      bindings.mecari_analysis_free(analysis);
    }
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
  Future<void> loadModel(String modelId, Uint8List bytes) async {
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
  Future<void> loadModelFile(String modelId, String path) async {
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
  Future<MecariAnalysis> analyze(
    String modelId,
    String text, {
    ({int mode, int flags})? furigana,
  }) {
    final engineAddr = _engine!.address;
    return Isolate.run(
      () => _analyzeInBackground(engineAddr, modelId, text, furigana),
    );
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
