/// Internal backend seam of `package:mecari_for_dart`.
///
/// Defines the [MecariBackend] interface (implemented by `ffi/backend_ffi.dart`
/// and `web/backend_web.dart`) and the fallback [createMecariBackend] that
/// `backend.dart` selects when neither `dart:ffi` nor `dart:js_interop` is
/// available. Not part of the public API.
library;

import 'dart:typed_data';

import 'types.dart';

/// Creates the platform backend for a `Mecari` engine.
///
/// On native platforms this loads the bundled dynamic library; on the web
/// [moduleUrl] locates the `mecari_for_dart.js` module.
Future<MecariBackend> createMecariBackend({String? moduleUrl}) {
  throw UnsupportedError('mecari_for_dart is not supported on this platform');
}

/// The platform-independent engine interface used by `mecari_base.dart`.
///
/// Callers (`Mecari`) guarantee that [Future]-returning methods never overlap
/// with each other or with the synchronous mutating calls. [mode] and
/// [flags] are the `MECARI_PRON_COMPARE_*` / `MECARI_ALIGN_*` values of the
/// C ABI. Errors are reported as `MecariException`.
abstract interface class MecariBackend {
  /// The upstream google/mecari commit sha.
  String get upstreamRevision;

  /// Loads a model (`.bin` or `.bin.xz` bytes) under [modelId]; native
  /// platforms load in a background isolate.
  Future<void> loadModel(String modelId, Uint8List bytes);

  /// Loads a model from the file at [path] under [modelId]; unsupported on
  /// the web.
  Future<void> loadModelFile(String modelId, String path);

  /// Loads the pronunciation aligner from `mecari_pron_aligner.bin` bytes.
  void loadPronAligner(Uint8List bytes);

  /// Loads the pronunciation aligner from the file at [path]; unsupported
  /// on the web.
  void loadPronAlignerFile(String path);

  /// Whether the pronunciation aligner is loaded.
  bool get hasPronAligner;

  /// Unloads the model [modelId]; returns whether it was loaded.
  bool unloadModel(String modelId);

  /// Analyzes [text] with [modelId] and, when [furigana] is set, aligns
  /// every token; the native analysis handle is freed before returning.
  Future<MecariAnalysis> analyze(
    String modelId,
    String text, {
    ({int mode, int flags})? furigana,
  });

  /// Aligns a bare [surface]/[pronunciation] pair; returns the AlignedSpan
  /// JSON array.
  String align(String surface, String pronunciation, int mode, int flags);

  /// Converts hiragana in [pron] to katakana.
  String toKatakana(String pron);

  /// Splits [pron] into moras; returns the JSON array of strings.
  String splitMorasJson(String pron);

  /// Counts the moras of [pron].
  int countMoras(String pron);

  /// Whether [pron] is a special Mecari pronunciation.
  bool isSpecialPronunciation(String pron);

  /// Whether [text] is written in a foreign script.
  bool isForeignScript(String text);

  /// Releases the backend's native resources.
  void dispose();
}
