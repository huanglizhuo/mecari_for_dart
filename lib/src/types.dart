/// Public data types of `package:mecari_for_dart`.
///
/// The result types mirror the analysis JSON schema produced by the native
/// library (see `docs/tasks/T03.md`); the `fromJson` constructors decode
/// that schema.
library;

/// The Mecari models that a `Mecari` engine can load.
///
/// Model ids equal the file stem of the model files from the
/// `models-20261212` release of google/mecari.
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

  /// Whether analyses made with this model carry pitch-accent data.
  bool get hasPitchAccent => this == readingsPitch || this == pronsPitch;
}

/// File name of the pronunciation aligner model (uncompressed).
const String pronAlignerFileName = 'mecari_pron_aligner.bin';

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
  /// Decodes a part from the analysis JSON schema (`docs/tasks/T03.md`).
  PronPart.fromJson(Map<String, Object?> json)
    : pronunciation = json['pronunciation'] as String,
      hasAccent = json['hasAccent'] as bool,
      phraseStart = json['phraseStart'] as bool,
      accentType = json['accentType'] as int,
      isForeignScript = json['isForeignScript'] as bool;

  /// The pronunciation of this part (kana).
  String pronunciation;

  /// Whether this part carries a pitch-accent nucleus.
  bool hasAccent;

  /// Whether this part starts a new accent phrase.
  bool phraseStart;

  /// The accent type (downstep position); meaningful when [hasAccent].
  int accentType;

  /// Whether this part belongs to a token written in a foreign script.
  ///
  /// The engine sets this on every part of a non-semiotic token whose
  /// surface contains a letter from a non-Japanese script and no kana or
  /// kanji. For example, `iPhone` is marked foreign, so an app displaying
  /// readings in katakana can pass [pronunciation] to `Mecari.toKatakana`.
  bool isForeignScript;
}

/// A token of an analysis: a surface form plus its pronunciation parts.
class MecariToken {
  /// Decodes a token from the analysis JSON schema (`docs/tasks/T03.md`).
  MecariToken.fromJson(Map<String, Object?> json)
    : leadingWhitespace = json['leadingWhitespace'] as String,
      surface = json['surface'] as String,
      normalizedSurface = json['normalizedSurface'] as String,
      origByteBegin = json['origByteBegin'] as int,
      origByteEnd = json['origByteEnd'] as int,
      normByteBegin = json['normByteBegin'] as int,
      normByteEnd = json['normByteEnd'] as int,
      isSemiotic = json['isSemiotic'] as bool,
      start = 0,
      end = 0,
      pronParts = [
        for (final part in json['pronParts'] as List)
          PronPart.fromJson(part as Map<String, Object?>),
      ];

  /// Whitespace preceding this token in the original input.
  String leadingWhitespace;

  /// The surface form as it appears in the original input.
  String surface;

  /// The surface form after normalization (for example full-width digits
  /// converted to ASCII).
  String normalizedSurface;

  /// Start of [surface] as a UTF-8 byte offset into the original input.
  int origByteBegin;

  /// End (exclusive) of [surface] as a UTF-8 byte offset into the original
  /// input.
  int origByteEnd;

  /// Start of [surface] in the original input, as a UTF-16 code unit
  /// offset: `analysis.text.substring(token.start, token.end)` is
  /// exactly [surface].
  ///
  /// This is the index unit of [String.substring], [String.indexOf] and
  /// [String.codeUnitAt] (a character outside the BMP counts as two). The
  /// engine reports positions in the original text as UTF-8 byte offsets
  /// ([origByteBegin]); the analysis converts them to this index unit
  /// once, when it is decoded. Stays 0 on a token decoded with
  /// [MecariToken.fromJson] directly; use [MecariAnalysis.tokens].
  int start;

  /// End (exclusive) of [surface] in the original input, as a UTF-16 code
  /// unit offset (see [start]).
  int end;

  /// Start of [normalizedSurface] as a UTF-8 byte offset into the normalized
  /// text.
  int normByteBegin;

  /// End (exclusive) of [normalizedSurface] as a UTF-8 byte offset into the
  /// normalized text.
  int normByteEnd;

  /// Whether this token was produced by semiotic (non-dictionary) analysis.
  bool isSemiotic;

  /// The pronunciation parts of this token.
  List<PronPart> pronParts;

  /// The token's pronunciation: all [pronParts] joined.
  String get pronunciation => pronParts.map((p) => p.pronunciation).join();
}

/// A span of surface text aligned with part of a pronunciation.
class AlignedSpan {
  /// Decodes a span from the alignment JSON schema (`docs/tasks/T03.md`).
  AlignedSpan.fromJson(Map<String, Object?> json)
    : text = json['text'] as String,
      pronunciation = json['pronunciation'] as String,
      isTrivial = json['isTrivial'] as bool,
      isForeignScript = json['isForeignScript'] as bool;

  /// The surface text of this span (in the original input for token
  /// alignment).
  String text;

  /// The pronunciation aligned to [text].
  String pronunciation;

  /// Whether [text] is kana that already reads as [pronunciation] and needs
  /// no furigana annotation.
  bool isTrivial;

  /// Whether [text] is written in a foreign script.
  bool isForeignScript;
}
