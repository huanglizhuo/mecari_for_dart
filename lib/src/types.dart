/// Public data types of `package:mecari_for_dart`.
///
/// The result types are plain Dart values (decoded from the native JSON in
/// `decode.dart`); they hold no native resources.
library;

/// Release tag of the google/mecari models this package is built for.
const String modelsReleaseTag = 'models-20261217';

const String _modelsReleaseUrl =
    'https://github.com/google/mecari/releases/download/$modelsReleaseTag/';

/// The Mecari models that a `Mecari` engine can load.
///
/// Model ids equal the file stem of the model files from the
/// [modelsReleaseTag] release of google/mecari.
enum MecariModel {
  /// Hiragana readings (`mecari_readings`).
  readings('mecari_readings'),

  /// Hiragana readings with pitch accent (`mecari_readings_pitch`).
  readingsPitch('mecari_readings_pitch'),

  /// Pronunciations in extended katakana with choonpu (`mecari_prons`).
  prons('mecari_prons'),

  /// Pronunciations with pitch accent (`mecari_prons_pitch`).
  pronsPitch('mecari_prons_pitch'),

  /// Braille (tenji) readings (`mecari_tenji`).
  tenji('mecari_tenji');

  const MecariModel(this.id);

  /// The model id used by the engine and the release file stem.
  final String id;

  /// The name of the (xz-compressed) model file for this model.
  String get fileName => '$id.bin.xz';

  /// Download URL of [fileName] in the [modelsReleaseTag] release.
  Uri get url => Uri.parse('$_modelsReleaseUrl$fileName');

  /// Whether analyses made with this model carry pitch-accent data.
  bool get hasPitchAccent => this == readingsPitch || this == pronsPitch;
}

/// File name of the pronunciation aligner model (uncompressed).
const String pronAlignerFileName = 'mecari_pron_aligner.bin';

/// Download URL of [pronAlignerFileName] in the [modelsReleaseTag] release.
Uri get pronAlignerUrl => Uri.parse('$_modelsReleaseUrl$pronAlignerFileName');

/// Error thrown when a native Mecari call fails.
///
/// [code] is the raw `absl::StatusCode` value (> 0) reported by the C ABI.
class MecariException implements Exception {
  MecariException(this.code, this.message);

  /// The `absl::StatusCode` value reported by the native engine.
  final int code;

  /// The error message from the native engine.
  final String message;

  @override
  String toString() => 'MecariException($code): $message';
}

/// Comparison mode used when aligning a surface form with a pronunciation.
enum PronCompareMode {
  /// Exact character comparison.
  strict,

  /// Tolerant comparison of similar sounds.
  fuzzy,

  /// Comparison driven by the individual flags of [PronCompareOptions].
  custom,
}

/// Options for pronunciation alignment (see `PronCompareMode.custom`).
class PronCompareOptions {
  const PronCompareOptions({
    this.mode = PronCompareMode.strict,
    this.vowelEqChoonpu = false,
    this.haEqWa = false,
    this.heEqE = false,
    this.woEqO = false,
    this.fineGrained = true,
    this.mergeTrivialSpans = false,
  });

  /// The comparison mode.
  final PronCompareMode mode;

  /// Whether the choonpu `ー` equals the vowel it lengthens.
  final bool vowelEqChoonpu;

  /// Whether `は` equals `わ`.
  final bool haEqWa;

  /// Whether `へ` equals `え`.
  final bool heEqE;

  /// Whether `を` equals `お`.
  final bool woEqO;

  /// Whether to split aligned text at fine-grained boundaries.
  final bool fineGrained;

  /// Whether to merge adjacent trivial spans into one.
  final bool mergeTrivialSpans;
}

/// One part of a token's pronunciation; a token can have several parts, for
/// example around punctuation or foreign-script spans.
class PronPart {
  const PronPart({
    required this.pronunciation,
    required this.hasAccent,
    required this.phraseStart,
    required this.accentType,
    required this.isForeignScript,
  });

  /// The pronunciation of this part (kana).
  final String pronunciation;

  /// Whether this part carries a pitch-accent nucleus.
  final bool hasAccent;

  /// Whether this part starts a new accent phrase.
  final bool phraseStart;

  /// The accent type (downstep position); meaningful when [hasAccent].
  final int accentType;

  /// Whether this part belongs to a token written in a foreign script.
  ///
  /// The engine sets this on every part of a non-semiotic token whose
  /// surface contains a letter from a non-Japanese script and no kana or
  /// kanji. For example, `iPhone` is marked foreign, so an app displaying
  /// readings in katakana can pass [pronunciation] to `Mecari.toKatakana`.
  final bool isForeignScript;
}

/// A token of an analysis: a surface form plus its pronunciation parts.
class MecariToken {
  const MecariToken({
    required this.leadingWhitespace,
    required this.surface,
    required this.normalizedSurface,
    required this.start,
    required this.end,
    required this.isSemiotic,
    required this.pronParts,
    this.furigana,
  });

  /// Whitespace preceding this token in the original input.
  final String leadingWhitespace;

  /// The surface form as it appears in the original input.
  final String surface;

  /// The surface form after normalization (for example full-width digits
  /// converted to ASCII).
  final String normalizedSurface;

  /// Start of [surface] in the original input, as a UTF-16 code unit
  /// offset: `analysis.text.substring(token.start, token.end)` is exactly
  /// [surface].
  ///
  /// This is the index unit of [String.substring], [String.indexOf] and
  /// [String.codeUnitAt] (a character outside the BMP counts as two).
  final int start;

  /// End (exclusive) of [surface] in the original input, as a UTF-16 code
  /// unit offset (see [start]).
  final int end;

  /// Whether this token was produced by semiotic (non-dictionary) analysis.
  final bool isSemiotic;

  /// The pronunciation parts of this token.
  final List<PronPart> pronParts;

  /// The [pronunciation] aligned with [surface] (for furigana rendering), or
  /// `null` when `furigana: true` was not passed to `Mecari.analyze`, or
  /// when this token cannot be aligned (no pronunciation parts, a special
  /// pronunciation such as `sil-m`, or an alignment failure).
  final List<AlignedSpan>? furigana;

  /// The token's pronunciation: all [pronParts] joined.
  String get pronunciation => pronParts.map((p) => p.pronunciation).join();
}

/// A span of surface text aligned with part of a pronunciation.
class AlignedSpan {
  const AlignedSpan({
    required this.text,
    required this.pronunciation,
    required this.isTrivial,
    required this.isForeignScript,
  });

  /// The surface text of this span (in the original input for token
  /// alignment).
  final String text;

  /// The pronunciation aligned to [text].
  final String pronunciation;

  /// Whether [text] is kana that already reads as [pronunciation] and needs
  /// no furigana annotation.
  final bool isTrivial;

  /// Whether [text] is written in a foreign script.
  final bool isForeignScript;
}

/// Result of `Mecari.analyze`: a plain Dart value that holds no native
/// resources (nothing to dispose).
class MecariAnalysis {
  const MecariAnalysis({
    required this.text,
    required this.normalizedText,
    required this.hasNormalizationChanges,
    required this.hasPitchAccent,
    required this.tokens,
    required this.trailingWhitespace,
  });

  /// The original input text passed to `Mecari.analyze`.
  final String text;

  /// The input after normalization (for example full-width digits converted
  /// to ASCII).
  final String normalizedText;

  /// Whether normalization changed the input at all.
  final bool hasNormalizationChanges;

  /// Whether the analysis carries pitch-accent data (model-dependent).
  final bool hasPitchAccent;

  /// The tokens of the analysis, in input order.
  final List<MecariToken> tokens;

  /// The whitespace at the end of the original input.
  final String trailingWhitespace;
}
