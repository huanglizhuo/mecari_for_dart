/// Platform-independent implementation of `Mecari` and `MecariAnalysis`
/// on top of the internal backend seam (`backend.dart`).
library;

import 'dart:convert';
import 'dart:typed_data';

import 'backend.dart';
import 'types.dart';

/// MECARI_PRON_COMPARE_* values of the C ABI (`mecari_c_api.h`).
const int _compareStrict = 0;
const int _compareFuzzy = 1;
const int _compareCustom = 2;

/// MECARI_ALIGN_* flag bits of the C ABI (`mecari_c_api.h`). The
/// IS_SEMIOTIC bit is taken from the token by the engine and is never set
/// here.
const int _alignVowelEqChoonpu = 1;
const int _alignHaEqWa = 2;
const int _alignHeEqE = 4;
const int _alignWoEqO = 8;
const int _alignFineGrained = 16;
const int _alignMergeTrivialSpans = 32;

int _modeOf(PronCompareMode mode) => switch (mode) {
  PronCompareMode.strict => _compareStrict,
  PronCompareMode.fuzzy => _compareFuzzy,
  PronCompareMode.custom => _compareCustom,
};

int _flagsOf(PronCompareOptions options) {
  var flags = 0;
  if (options.vowelEqChoonpu) flags |= _alignVowelEqChoonpu;
  if (options.haEqWa) flags |= _alignHaEqWa;
  if (options.heEqE) flags |= _alignHeEqE;
  if (options.woEqO) flags |= _alignWoEqO;
  if (options.fineGrained) flags |= _alignFineGrained;
  if (options.mergeTrivialSpans) flags |= _alignMergeTrivialSpans;
  return flags;
}

List<AlignedSpan> _spansFromJson(String json) => [
  for (final span in jsonDecode(json) as List)
    AlignedSpan.fromJson(span as Map<String, Object?>),
];

/// Japanese reading and pronunciation (with pitch accent) analysis backed
/// by google/mecari.
///
/// Typical use: `create`, [loadModel] or [loadModelFile] for one of the
/// [MecariModel]s, then [analyze]:
///
/// ```dart
/// final mecari = await Mecari.create();
/// mecari.loadModelFile(MecariModel.readings, 'mecari_readings.bin.xz');
/// final analysis = mecari.analyze('東京へ行く', model: MecariModel.readings);
/// ```
///
/// ## Threading
///
/// Synchronous calls into the native library run on the calling isolate. In
/// Flutter, prefer [analyzeAsync] and [alignAllTokensAsync] for analysis and
/// batch alignment, and [loadModelAsync] or [loadModelFileAsync] for loading;
/// these run native work in a background isolate. On the single-threaded web
/// they run synchronously and return already-complete futures.
///
/// While an async model load is in progress, every other call throws
/// [StateError]. During [analyzeAsync] or [alignAllTokensAsync], read-only
/// calls and more async analyses are allowed, but model/aligner loading,
/// model unloading, and [dispose] throw
/// `StateError('An async analysis is in progress')`. Calls are not queued.
///
/// Instances (and [MecariAnalysis] handles) hold native pointers and cannot
/// be passed across isolates by application code. Errors from the native
/// engine are thrown as [MecariException]; using this instance after
/// [dispose] throws [StateError].
class Mecari {
  Mecari._(this._backend);

  final MecariBackend _backend;
  bool _disposed = false;
  bool _loading = false;
  int _pendingAnalyses = 0;

  /// Creates a Mecari engine.
  ///
  /// On native platforms the dynamic library bundled by the package build
  /// hook is loaded. On the web, [moduleUrl] is the URL of
  /// `mecari_for_dart.js` (default `mecari_for_dart.js`, relative to the
  /// page).
  static Future<Mecari> create({String? moduleUrl}) async =>
      Mecari._(await createMecariBackend(moduleUrl: moduleUrl));

  void _ensureUsable() {
    if (_disposed) throw StateError('Mecari has been disposed');
    if (_loading) throw StateError('A model load is in progress');
  }

  void _ensureCanMutate() {
    _ensureUsable();
    if (_pendingAnalyses > 0) {
      throw StateError('An async analysis is in progress');
    }
  }

  /// Loads [model] from `.bin` or `.bin.xz` [bytes] (auto-detected).
  ///
  /// The bytes are copied; loading must not run concurrently with other
  /// calls on this engine. For large models on a UI isolate (Flutter),
  /// prefer [loadModelAsync], which keeps the load off the current
  /// isolate.
  void loadModel(MecariModel model, Uint8List bytes) {
    _ensureCanMutate();
    _backend.loadModel(model.id, bytes);
  }

  /// Loads a model by id from `.bin` or `.bin.xz` [bytes] (auto-detected).
  ///
  /// Equivalent to [loadModel] when [MecariModel.id] equals [modelId]; also
  /// accepts ids beyond the known [MecariModel]s.
  void loadModelById(String modelId, Uint8List bytes) {
    _ensureCanMutate();
    _backend.loadModel(modelId, bytes);
  }

  /// Loads [model] from the file at [path] (`.bin` or `.bin.xz`).
  ///
  /// Native platforms only; the web implementation throws
  /// [UnsupportedError]. For large models on a UI isolate (Flutter),
  /// prefer [loadModelFileAsync], which keeps the load off the current
  /// isolate.
  void loadModelFile(MecariModel model, String path) {
    _ensureCanMutate();
    _backend.loadModelFile(model.id, path);
  }

  /// Loads [model] from `.bin` or `.bin.xz` [bytes] (auto-detected)
  /// without blocking the calling isolate.
  ///
  /// On native platforms the bytes are copied once and the load runs in a
  /// background isolate (`Isolate.run`); on the single-threaded web the
  /// load still runs on the calling isolate and the returned future is
  /// already complete. Prefer this over [loadModel] for large models when
  /// calling from a UI isolate (Flutter).
  ///
  /// While the load is in progress, any other call on this engine —
  /// including [analyze] and [dispose] — throws [StateError].
  Future<void> loadModelAsync(MecariModel model, Uint8List bytes) async {
    _ensureCanMutate();
    _loading = true;
    try {
      await _backend.loadModelAsync(model.id, bytes);
    } finally {
      _loading = false;
    }
  }

  /// Loads [model] from the file at [path] (`.bin` or `.bin.xz`) without
  /// blocking the calling isolate.
  ///
  /// Same as [loadModelFile] with the loading moved off the calling
  /// isolate (see [loadModelAsync]); like [loadModelFile], native
  /// platforms only — the web implementation throws [UnsupportedError].
  ///
  /// While the load is in progress, any other call on this engine —
  /// including [analyze] and [dispose] — throws [StateError].
  Future<void> loadModelFileAsync(MecariModel model, String path) async {
    _ensureCanMutate();
    _loading = true;
    try {
      await _backend.loadModelFileAsync(model.id, path);
    } finally {
      _loading = false;
    }
  }

  /// Loads the pronunciation aligner from `mecari_pron_aligner.bin`
  /// [bytes]; required for [alignToken], [alignAllTokens], and [align].
  void loadPronAligner(Uint8List bytes) {
    _ensureCanMutate();
    _backend.loadPronAligner(bytes);
  }

  /// Loads the pronunciation aligner from the file at [path]; required for
  /// [alignToken], [alignAllTokens], and [align].
  ///
  /// Native platforms only; the web implementation throws
  /// [UnsupportedError].
  void loadPronAlignerFile(String path) {
    _ensureCanMutate();
    _backend.loadPronAlignerFile(path);
  }

  /// Whether [model] is loaded in this engine.
  bool hasModel(MecariModel model) {
    _ensureUsable();
    return _backend.hasModel(model.id);
  }

  /// Unloads [model]; returns whether it was loaded.
  ///
  /// Unloading frees the model's memory (tens of MiB per model) while the
  /// engine stays usable for the remaining models, so an app switching
  /// between models can keep only the current one loaded. Unloading a
  /// model that is not loaded returns `false` (a repeat unload is a no-op).
  ///
  /// Like loading, unloading must not run concurrently with other calls on
  /// this engine; it throws [StateError] while an async model load is in
  /// progress, while an async analysis or batch alignment is in progress,
  /// and after [dispose]. Analyses already produced by the model
  /// are **not** freed by the unload (nor by [dispose] — the engine never
  /// cascades to analyses): keep disposing each [MecariAnalysis] yourself,
  /// always before disposing the engine.
  bool unloadModel(MecariModel model) {
    _ensureCanMutate();
    return _backend.unloadModel(model.id);
  }

  /// Unloads a model by id; returns whether it was loaded.
  ///
  /// Equivalent to [unloadModel] when [MecariModel.id] equals [modelId];
  /// also accepts ids beyond the known [MecariModel]s (the counterpart of
  /// [loadModelById]). The same concurrency and ownership rules as
  /// [unloadModel] apply.
  bool unloadModelById(String modelId) {
    _ensureCanMutate();
    return _backend.unloadModel(modelId);
  }

  /// Whether the pronunciation aligner is loaded in this engine.
  bool get hasPronAligner {
    _ensureUsable();
    return _backend.hasPronAligner;
  }

  /// Normalizes [text] and analyzes it with [model].
  ///
  /// The returned [MecariAnalysis] holds a native handle used by
  /// [alignToken]; dispose it when done (a finalizer is the fallback).
  MecariAnalysis analyze(String text, {required MecariModel model}) {
    _ensureUsable();
    final result = _backend.analyze(model.id, text);
    return MecariAnalysis._(
      backend: _backend,
      text: text,
      handle: result.handle,
      data: decodeBackendAnalysis(text, result.json),
    );
  }

  /// Like [analyze], but the native analysis and result decoding run in a
  /// background isolate (native); on the web it runs synchronously and the
  /// future is already complete.
  ///
  /// Multiple asynchronous analyses may run concurrently with each other and
  /// with read-only calls. Model loading, model unloading, aligner loading,
  /// and [dispose] throw `StateError('An async analysis is in progress')`
  /// until every asynchronous analysis and batch alignment has completed.
  /// This method throws `StateError` while an async model load is in progress.
  Future<MecariAnalysis> analyzeAsync(
    String text, {
    required MecariModel model,
  }) async {
    _ensureUsable();
    _pendingAnalyses++;
    try {
      final result = await _backend.analyzeAsync(model.id, text);
      return MecariAnalysis._(
        backend: _backend,
        text: text,
        handle: result.handle,
        data: result.data,
      );
    } finally {
      _pendingAnalyses--;
    }
  }

  /// Aligns the pronunciation of token [tokenIndex] of [analysis] with its
  /// surface form, mapping the aligned spans back to the original input.
  ///
  /// [pronunciation] defaults to the token's pronunciation. Requires the
  /// pronunciation aligner to be loaded.
  List<AlignedSpan> alignToken(
    MecariAnalysis analysis,
    int tokenIndex, {
    String? pronunciation,
    PronCompareOptions options = const PronCompareOptions(),
  }) {
    _ensureUsable();
    analysis._ensureNotDisposed();
    final pron = pronunciation ?? analysis._tokens[tokenIndex].pronunciation;
    final json = _backend.alignToken(
      analysis._handle,
      tokenIndex,
      pron,
      _modeOf(options.mode),
      _flagsOf(options),
    );
    return _spansFromJson(json);
  }

  /// Aligns every token of [analysis] with its own pronunciation; entry i is
  /// null when token i has no pron parts, contains a special pronunciation,
  /// or cannot be aligned. Requires the pronunciation aligner.
  List<List<AlignedSpan>?> alignAllTokens(
    MecariAnalysis analysis, {
    PronCompareOptions options = const PronCompareOptions(),
  }) {
    _ensureUsable();
    analysis._ensureNotDisposed();
    return decodeBackendAlignAll(
      _backend.alignAll(
        analysis._handle,
        _modeOf(options.mode),
        _flagsOf(options),
      ),
    );
  }

  /// Like [alignAllTokens], but native alignment and result decoding run in
  /// a background isolate; on the web it runs synchronously and the future is
  /// already complete.
  ///
  /// This counts as an asynchronous analysis for the concurrency rules of
  /// [analyzeAsync]. Throws [StateError] if [analysis] is disposed.
  Future<List<List<AlignedSpan>?>> alignAllTokensAsync(
    MecariAnalysis analysis, {
    PronCompareOptions options = const PronCompareOptions(),
  }) async {
    _ensureUsable();
    analysis._ensureNotDisposed();
    _pendingAnalyses++;
    analysis._pendingAligns++;
    try {
      return await _backend.alignAllAsync(
        analysis._handle,
        _modeOf(options.mode),
        _flagsOf(options),
      );
    } finally {
      analysis._pendingAligns--;
      _pendingAnalyses--;
    }
  }

  /// Aligns a bare [surface]/[pronunciation] pair. Requires the
  /// pronunciation aligner to be loaded.
  List<AlignedSpan> align(
    String surface,
    String pronunciation, {
    PronCompareOptions options = const PronCompareOptions(),
  }) {
    _ensureUsable();
    final json = _backend.align(
      surface,
      pronunciation,
      _modeOf(options.mode),
      _flagsOf(options),
    );
    return _spansFromJson(json);
  }

  /// Converts hiragana characters in [pron] to katakana.
  String toKatakana(String pron) {
    _ensureUsable();
    return _backend.toKatakana(pron);
  }

  /// Splits [pron] into moras (for ruby rendering).
  List<String> splitMoras(String pron) {
    _ensureUsable();
    return [
      for (final mora in jsonDecode(_backend.splitMorasJson(pron)) as List)
        mora as String,
    ];
  }

  /// Returns the number of moras in [pron].
  int countMoras(String pron) {
    _ensureUsable();
    return _backend.countMoras(pron);
  }

  /// Whether [pron] is a special Mecari pronunciation marker.
  ///
  /// Returns true for `∅` (empty), `*` (unknown), and every string beginning
  /// with `sil` (silence). The canonical silence markers are `sil`, `sil-s`,
  /// `sil-m`, and `sil-l`.
  bool isSpecialPronunciation(String pron) {
    _ensureUsable();
    return _backend.isSpecialPronunciation(pron);
  }

  /// Whether [text] is a foreign-script word or span (contains letters of
  /// a non-Japanese script and no kana/kanji).
  bool isForeignScript(String text) {
    _ensureUsable();
    return _backend.isForeignScript(text);
  }

  /// The upstream google/mecari commit sha this library was built from.
  String get upstreamRevision {
    _ensureUsable();
    return _backend.upstreamRevision;
  }

  /// Releases the native engine. All methods of this instance throw
  /// [StateError] afterwards; [dispose] itself is idempotent, but throws
  /// [StateError] while an async model load, analysis, or batch alignment is
  /// still in progress.
  ///
  /// This does **not** free [MecariAnalysis] handles (unload and dispose
  /// never cascade to analyses). Dispose every analysis first, then the
  /// engine; a finalizer only backstops the engine itself.
  void dispose() {
    if (_disposed) return;
    if (_loading) throw StateError('A model load is in progress');
    if (_pendingAnalyses > 0) {
      throw StateError('An async analysis is in progress');
    }
    _disposed = true;
    _backend.dispose();
  }
}

/// Result of [Mecari.analyze] or [Mecari.analyzeAsync].
///
/// Holds a native handle used by [Mecari.alignToken]; call [dispose] when
/// done (a finalizer releases the handle as a fallback). Accessors throw
/// [StateError] after [dispose]. Disposal also throws [StateError] while an
/// asynchronous batch alignment is using this analysis.
class MecariAnalysis {
  MecariAnalysis._({
    required MecariBackend backend,
    required String text,
    required Object handle,
    required BackendAnalysisData data,
  }) : _backend = backend,
       _text = text,
       _handle = handle,
       _normalizedText = data.normalizedText,
       _hasNormalizationChanges = data.hasNormalizationChanges,
       _hasPitchAccent = data.hasPitchAccent,
       _trailingWhitespace = data.trailingWhitespace,
       _tokens = data.tokens;

  /// Keeps the engine alive for as long as this analysis is reachable.
  final MecariBackend _backend;
  final Object _handle;
  final String _text;
  final String _normalizedText;
  final bool _hasNormalizationChanges;
  final bool _hasPitchAccent;
  final String _trailingWhitespace;
  final List<MecariToken> _tokens;
  int _pendingAligns = 0;
  bool _disposed = false;

  void _ensureNotDisposed() {
    if (_disposed) throw StateError('MecariAnalysis has been disposed');
  }

  /// The original input text passed to [Mecari.analyze].
  String get text {
    _ensureNotDisposed();
    return _text;
  }

  /// The input after normalization (for example full-width digits converted
  /// to ASCII).
  String get normalizedText {
    _ensureNotDisposed();
    return _normalizedText;
  }

  /// Whether normalization changed the input at all.
  bool get hasNormalizationChanges {
    _ensureNotDisposed();
    return _hasNormalizationChanges;
  }

  /// Whether the analysis carries pitch-accent data (model-dependent).
  bool get hasPitchAccent {
    _ensureNotDisposed();
    return _hasPitchAccent;
  }

  /// The tokens of the analysis, in input order.
  List<MecariToken> get tokens {
    _ensureNotDisposed();
    return _tokens;
  }

  /// The whitespace at the end of the original input.
  String get trailingWhitespace {
    _ensureNotDisposed();
    return _trailingWhitespace;
  }

  /// Releases the native handle. This analysis cannot be used with
  /// [Mecari.alignToken] afterwards; [dispose] itself is idempotent, but
  /// throws `StateError('An async alignment is in progress')` while
  /// [Mecari.alignAllTokensAsync] is pending. Disposal is not queued or
  /// delayed.
  void dispose() {
    if (_disposed) return;
    if (_pendingAligns > 0) {
      throw StateError('An async alignment is in progress');
    }
    _disposed = true;
    _backend.freeAnalysis(_handle);
  }
}
