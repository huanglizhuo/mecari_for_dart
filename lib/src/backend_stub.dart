/// Internal backend seam of `package:mecari_for_dart`.
///
/// This library defines the [MecariBackend] interface and the default
/// (no-op) [createMecariBackend] factory. It is the fallback selected by
/// `backend.dart` when neither `dart:ffi` nor `dart:js_interop` is
/// available. Not part of the public API.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'types.dart';

/// Result of [MecariBackend.analyze]: the opaque analysis handle (native
/// pointer or web object, freed with [MecariBackend.freeAnalysis]) and the
/// analysis JSON string (`docs/tasks/T03.md`).
typedef BackendAnalysis = ({Object handle, String json});

typedef BackendAnalysisData = ({
  String normalizedText,
  bool hasNormalizationChanges,
  bool hasPitchAccent,
  String trailingWhitespace,
  List<MecariToken> tokens,
});

typedef BackendDecodedAnalysis = ({Object handle, BackendAnalysisData data});

BackendAnalysisData decodeBackendAnalysis(String text, String json) {
  final decoded = jsonDecode(json) as Map<String, Object?>;
  final tokens = [
    for (final token in decoded['tokens'] as List)
      MecariToken.fromJson(token as Map<String, Object?>),
  ];
  _resolveUtf16Offsets(text, tokens);
  return (
    normalizedText: decoded['normalizedText'] as String,
    hasNormalizationChanges: decoded['hasNormalizationChanges'] as bool,
    hasPitchAccent: decoded['hasPitchAccent'] as bool,
    trailingWhitespace: decoded['trailingWhitespace'] as String,
    tokens: tokens,
  );
}

List<List<AlignedSpan>?> decodeBackendAlignAll(String json) => [
  for (final spans in jsonDecode(json) as List)
    spans == null
        ? null
        : [
            for (final span in spans as List)
              AlignedSpan.fromJson(span as Map<String, Object?>),
          ],
];

void _resolveUtf16Offsets(String text, List<MecariToken> tokens) {
  final units = text.codeUnits;
  var unitIndex = 0;
  var byteIndex = 0;

  void step() {
    final unit = units[unitIndex];
    if (unit < 0x80) {
      byteIndex += 1;
      unitIndex += 1;
    } else if (unit < 0x800) {
      byteIndex += 2;
      unitIndex += 1;
    } else if (unit >= 0xD800 &&
        unit <= 0xDBFF &&
        unitIndex + 1 < units.length &&
        units[unitIndex + 1] >= 0xDC00 &&
        units[unitIndex + 1] <= 0xDFFF) {
      byteIndex += 4;
      unitIndex += 2;
    } else {
      byteIndex += 3;
      unitIndex += 1;
    }
  }

  for (final token in tokens) {
    while (byteIndex < token.origByteBegin && unitIndex < units.length) {
      step();
    }
    token.start = unitIndex;
    while (byteIndex < token.origByteEnd && unitIndex < units.length) {
      step();
    }
    token.end = unitIndex;
  }
}

/// Creates the platform backend for a `Mecari` engine.
///
/// On native platforms this loads the bundled dynamic library; on the web
/// [moduleUrl] locates the `mecari_for_dart.js` module. Internal only.
Future<MecariBackend> createMecariBackend({String? moduleUrl}) {
  throw UnsupportedError('mecari_for_dart is not supported on this platform');
}

/// The internal, platform-independent engine interface used by
/// `mecari_base.dart`.
///
/// Strings and bytes go in; JSON strings, decoded results, and opaque handles
/// come out. Errors are reported as [MecariException]. Internal only.
abstract interface class MecariBackend {
  /// The upstream google/mecari commit sha.
  String get upstreamRevision;

  /// Loads a model (`.bin` or `.bin.xz` bytes) under [modelId].
  void loadModel(String modelId, Uint8List bytes);

  /// Loads a model from the file at [path] under [modelId].
  void loadModelFile(String modelId, String path);

  /// Loads a model (`.bin` or `.bin.xz` bytes) under [modelId] without
  /// blocking the calling isolate.
  ///
  /// Native platforms run the load in a background isolate; the web is
  /// single-threaded, so the load runs synchronously and the returned
  /// future is already complete. Callers must not issue any other call on
  /// this backend while the returned future is pending.
  Future<void> loadModelAsync(String modelId, Uint8List bytes);

  /// Loads a model from the file at [path] under [modelId] without
  /// blocking the calling isolate; like [loadModelFile], unsupported on
  /// the web.
  Future<void> loadModelFileAsync(String modelId, String path);

  /// Loads the pronunciation aligner from `mecari_pron_aligner.bin` bytes.
  void loadPronAligner(Uint8List bytes);

  /// Loads the pronunciation aligner from the file at [path].
  void loadPronAlignerFile(String path);

  /// Whether the model [modelId] is loaded.
  bool hasModel(String modelId);

  /// Unloads the model [modelId]; returns whether it was loaded. Must not
  /// run concurrently with other calls on the same engine. Existing
  /// analyses stay alive (owned by the caller, not the engine).
  bool unloadModel(String modelId);

  /// Whether the pronunciation aligner is loaded.
  bool get hasPronAligner;

  /// Analyzes [text] with model [modelId].
  BackendAnalysis analyze(String modelId, String text);

  /// Analyzes and decodes [text] with model [modelId] without blocking the
  /// calling isolate on native platforms.
  Future<BackendDecodedAnalysis> analyzeAsync(String modelId, String text);

  /// Aligns the pronunciation of token [tokenIndex] of the analysis handle
  /// produced by [analyze]; [mode] and [flags] are the
  /// `MECARI_PRON_COMPARE_*` / `MECARI_ALIGN_*` values of the C ABI.
  /// Returns the AlignedSpan JSON array.
  String alignToken(
    Object analysisHandle,
    int tokenIndex,
    String pronunciation,
    int mode,
    int flags,
  );

  /// Aligns every token of the analysis handle with its own pronunciation.
  /// Returns a JSON array of nullable AlignedSpan arrays.
  String alignAll(Object analysisHandle, int mode, int flags);

  /// Aligns and decodes every token without blocking the calling isolate on
  /// native platforms.
  Future<List<List<AlignedSpan>?>> alignAllAsync(
    Object analysisHandle,
    int mode,
    int flags,
  );

  /// Aligns a bare [surface]/[pronunciation] pair; [mode] and [flags] are
  /// the `MECARI_PRON_COMPARE_*` / `MECARI_ALIGN_*` values of the C ABI.
  /// Returns the AlignedSpan JSON array.
  String align(String surface, String pronunciation, int mode, int flags);

  /// Frees an analysis handle returned by [analyze].
  void freeAnalysis(Object analysisHandle);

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
