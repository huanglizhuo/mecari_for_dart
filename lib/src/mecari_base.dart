/// Platform-independent implementation of `Mecari` on top of the internal
/// backend seam (`backend.dart`).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'backend.dart';
import 'decode.dart';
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

/// Japanese reading and pronunciation (with pitch accent) analysis backed
/// by google/mecari.
///
/// Typical use: [create], [loadModel] or [loadModelFile] for one of the
/// [MecariModel]s, then [analyze]:
///
/// ```dart
/// final mecari = await Mecari.create();
/// await mecari.loadModelFile(MecariModel.readings, 'mecari_readings.bin.xz');
/// final analysis = await mecari.analyze(
///   '東京へ行く',
///   model: MecariModel.readings,
/// );
/// ```
///
/// ## Threading
///
/// Everything that loads, unloads, or analyzes returns a [Future] and runs
/// through one internal serial queue, in call order: a later call starts when
/// the earlier ones have finished (a failed call does not affect later
/// ones). On native platforms loading and analysis run in a background
/// isolate; on the single-threaded web they run on the calling isolate. The
/// synchronous members ([align], [toKatakana], [hasModel], …) are not queued.
///
/// Errors from the native engine are thrown as [MecariException]; using this
/// instance after [dispose] throws [StateError]. Instances hold native
/// pointers and cannot be passed across isolates.
class Mecari {
  Mecari._(this._backend);

  final MecariBackend _backend;
  bool _disposed = false;

  /// Tail of the serial queue; never completes with an error.
  Future<void> _tail = Future<void>.value();

  /// Ids of the loaded models, tracked here so [hasModel] never reads the
  /// native engine while a background load or unload mutates it.
  final Set<String> _loaded = {};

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
  }

  /// Runs [task] after every previously queued task has finished.
  Future<T> _enqueue<T>(FutureOr<T> Function() task) {
    final result = _tail.then((_) => task());
    _tail = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  /// Loads [model] from `.bin` or `.bin.xz` [bytes] (auto-detected).
  Future<void> loadModel(MecariModel model, Uint8List bytes) async {
    _ensureUsable();
    await _enqueue(() async {
      await _backend.loadModel(model.id, bytes);
      _loaded.add(model.id);
    });
  }

  /// Loads [model] from the file at [path] (`.bin` or `.bin.xz`).
  ///
  /// Except on Windows, a `.bin` file is memory-mapped rather than copied.
  /// Until the model is unloaded, do not modify or truncate the file in
  /// place, which can crash the process; to update it, write a new file and
  /// rename it over the old one.
  ///
  /// Native platforms only; the web implementation throws
  /// [UnsupportedError].
  Future<void> loadModelFile(MecariModel model, String path) async {
    _ensureUsable();
    await _enqueue(() async {
      await _backend.loadModelFile(model.id, path);
      _loaded.add(model.id);
    });
  }

  /// Loads the pronunciation aligner from `mecari_pron_aligner.bin`
  /// [bytes]; required for `analyze(furigana: true)` and [align].
  Future<void> loadPronAligner(Uint8List bytes) async {
    _ensureUsable();
    await _enqueue(() => _backend.loadPronAligner(bytes));
  }

  /// Loads the pronunciation aligner from the file at [path].
  ///
  /// Native platforms only; the web implementation throws
  /// [UnsupportedError].
  Future<void> loadPronAlignerFile(String path) async {
    _ensureUsable();
    await _enqueue(() => _backend.loadPronAlignerFile(path));
  }

  /// Unloads [model]; returns whether it was loaded.
  ///
  /// Unloading frees the model's memory (tens of MiB per model) while the
  /// engine stays usable for the remaining models. Unloading a model that is
  /// not loaded returns `false`.
  Future<bool> unloadModel(MecariModel model) async {
    _ensureUsable();
    return _enqueue(() {
      _loaded.remove(model.id);
      return _backend.unloadModel(model.id);
    });
  }

  /// Whether [model] is loaded: its [loadModel] or [loadModelFile] future has
  /// completed and it has not been unloaded since.
  bool hasModel(MecariModel model) {
    _ensureUsable();
    return _loaded.contains(model.id);
  }

  /// Whether the pronunciation aligner is loaded in this engine.
  bool get hasPronAligner {
    _ensureUsable();
    return _backend.hasPronAligner;
  }

  /// Normalizes [text] and analyzes it with [model].
  ///
  /// With [furigana] set, every token also carries its pronunciation aligned
  /// to its surface in [MecariToken.furigana] (using [furiganaOptions]); this
  /// needs the pronunciation aligner and throws
  /// `StateError('Pron aligner is not loaded')` without it. Analysis,
  /// alignment, and decoding happen in one background call.
  Future<MecariAnalysis> analyze(
    String text, {
    required MecariModel model,
    bool furigana = false,
    PronCompareOptions furiganaOptions = const PronCompareOptions(),
  }) async {
    _ensureUsable();
    return _enqueue(() {
      if (furigana && !_backend.hasPronAligner) {
        throw StateError('Pron aligner is not loaded');
      }
      return _backend.analyze(
        model.id,
        text,
        furigana: furigana
            ? (
                mode: _modeOf(furiganaOptions.mode),
                flags: _flagsOf(furiganaOptions),
              )
            : null,
      );
    });
  }

  /// Aligns a bare [surface]/[pronunciation] pair. Requires the
  /// pronunciation aligner to be loaded.
  List<AlignedSpan> align(
    String surface,
    String pronunciation, {
    PronCompareOptions options = const PronCompareOptions(),
  }) {
    _ensureUsable();
    return decodeSpans(
      _backend.align(
        surface,
        pronunciation,
        _modeOf(options.mode),
        _flagsOf(options),
      ),
    );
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

  /// Marks this engine disposed: every later call throws [StateError]. Work
  /// already queued still completes; the native engine is released after it.
  /// Calling [dispose] again does nothing.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _tail = _tail.then((_) => _backend.dispose());
  }
}
