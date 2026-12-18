/// Pure-Dart port of the ruby (furigana) rendering logic of the upstream
/// Mecari web demo, `third_party/mecari/mecari/web_demo/ruby_renderer.ts`.
///
/// [renderRubyTokens] turns analysis tokens into a [RubyFlow] — a flat
/// list of whitespace strings and [RubySegment]s (base text plus an
/// optional ruby annotation with pitch-accent markers and pause symbols).
/// The Flutter widgets that display the flow live in `ruby_view.dart`.
///
/// This file has no Flutter dependencies: alignment and mora utilities
/// come in through [RubyAlignmentProvider], so tests can supply a fake —
/// the same seam the upstream `ruby_renderer_test.ts` uses.
library;

import 'package:mecari_for_dart/mecari_for_dart.dart';

/// Pronunciation comparison mode for trivial-kana detection (upstream
/// `PronCompareMode`).
enum RubyPronCompareMode {
  /// Exact comparison; trivial kana spans get no ruby annotation.
  strict,

  /// Tolerant comparison of similar sounds; trivial spans get no ruby.
  fuzzy,

  /// Comparison driven by the individual equivalence flags of
  /// [RubyRenderConfig].
  custom,

  /// Never treat kana as trivial; also merges trivial spans.
  all,
}

/// Rendering mode for `sil-*` pause pronunciations (upstream
/// `PauseRenderMode`).
enum RubyPauseRenderMode {
  /// Pauses are not rendered.
  none,

  /// Pauses render as `⏸️`.
  symbol,

  /// Pauses render verbatim (e.g. `sil-p`).
  verbatim,
}

/// Options controlling ruby pronunciation and pitch-accent rendering
/// (upstream `RubyRenderConfig`).
class RubyRenderConfig {
  /// Creates a render configuration.
  const RubyRenderConfig({
    this.pronCompareMode = RubyPronCompareMode.strict,
    this.vowelEqChoonpu = false,
    this.haEqWa = false,
    this.heEqE = false,
    this.woEqO = false,
    this.pauseRenderMode = RubyPauseRenderMode.none,
    this.annotateSemiotics = true,
    this.displayPitchAccents = false,
    this.fineGrained,
  });

  /// The trivial-kana comparison mode.
  final RubyPronCompareMode pronCompareMode;

  /// Whether the choonpu `ー` equals the vowel it lengthens (custom mode).
  final bool vowelEqChoonpu;

  /// Whether `は` equals `わ` (custom mode).
  final bool haEqWa;

  /// Whether `へ` equals `え` (custom mode).
  final bool heEqE;

  /// Whether `を` equals `お` (custom mode).
  final bool woEqO;

  /// How `sil-*` pause pronunciations are rendered.
  final RubyPauseRenderMode pauseRenderMode;

  /// Whether semiotic tokens (numbers, dates, times, …) get ruby
  /// annotations.
  final bool annotateSemiotics;

  /// Whether pitch-accent markers (`^` phrase start, `!` down pitch) are
  /// rendered.
  final bool displayPitchAccents;

  /// Whether furigana align to individual kanji when possible; `null`
  /// means `true` (the upstream default).
  final bool? fineGrained;
}

/// One subnode pronunciation part with optional pitch-accent annotation
/// (upstream `RubyPronPart`). [isForeignScript] is nullable like upstream:
/// `null` means "unspecified" and lets the span-level flag apply.
class RubyPronPart {
  /// Creates a pronunciation part.
  const RubyPronPart({
    required this.pronunciation,
    required this.hasAccent,
    required this.phraseStart,
    required this.accentType,
    this.isForeignScript,
  });

  /// Converts a [PronPart] of a [MecariAnalysis].
  RubyPronPart.fromPronPart(PronPart part)
    : this(
        pronunciation: part.pronunciation,
        hasAccent: part.hasAccent,
        phraseStart: part.phraseStart,
        accentType: part.accentType,
        isForeignScript: part.isForeignScript,
      );

  /// The pronunciation of this part (kana).
  final String pronunciation;

  /// Whether this part carries a pitch-accent nucleus.
  final bool hasAccent;

  /// Whether this part starts a new accent phrase.
  final bool phraseStart;

  /// The accent type (downstep position); meaningful when [hasAccent].
  final int accentType;

  /// Whether this part is written in a foreign script, when known.
  final bool? isForeignScript;
}

/// A single Mecari token for ruby rendering (upstream `RubyToken`).
class RubyToken {
  /// Creates a ruby token.
  const RubyToken({
    required this.leadingWhitespace,
    required this.surface,
    this.normalizedSurface,
    required this.isSemiotic,
    required this.pronParts,
  });

  /// Converts a [MecariToken] of a [MecariAnalysis].
  RubyToken.fromMecari(MecariToken token)
    : this(
        leadingWhitespace: token.leadingWhitespace,
        surface: token.surface,
        normalizedSurface: token.normalizedSurface,
        isSemiotic: token.isSemiotic,
        pronParts: [
          for (final part in token.pronParts) RubyPronPart.fromPronPart(part),
        ],
      );

  /// Whitespace preceding this token in the original input.
  final String leadingWhitespace;

  /// The surface form as it appears in the original input.
  final String surface;

  /// The surface form after input normalization, when known.
  final String? normalizedSurface;

  /// Whether this token was produced by semiotic (non-dictionary)
  /// analysis.
  final bool isSemiotic;

  /// The pronunciation parts of this token.
  final List<RubyPronPart> pronParts;
}

/// An aligned `(text, pronunciation, isTrivial)` span (upstream
/// `AlignedPronSpan`; distinct from the engine's [AlignedSpan], which the
/// [MecariRubyAlignmentProvider] converts from).
class RubyAlignedSpan {
  /// Creates an aligned span.
  const RubyAlignedSpan({
    required this.text,
    required this.pronunciation,
    required this.isTrivial,
    this.isForeignScript,
  });

  /// The surface text of this span.
  final String text;

  /// The pronunciation aligned to [text].
  final String pronunciation;

  /// Whether [text] is kana that already reads as [pronunciation] and
  /// needs no furigana annotation.
  final bool isTrivial;

  /// Whether [text] is written in a foreign script, when known.
  final bool? isForeignScript;
}

/// Supplies C++ alignment and mora utilities to the ruby renderer
/// (upstream `RubyAlignmentProvider`).
///
/// [alignPronunciation] additionally receives the token's index within
/// the analyzed token list (the Dart engine's token alignment API is
/// index-based, unlike upstream's byte-offset API).
abstract interface class RubyAlignmentProvider {
  /// Whether the pronunciation aligner is loaded.
  bool get hasPronAligner;

  /// Aligns [surface] with [pronunciation] into spans; [token] and its
  /// [tokenIndex] are provided when the renderer walks an analysis token.
  List<RubyAlignedSpan> alignPronunciation(
    String surface,
    String pronunciation,
    RubyRenderConfig config, {
    RubyToken? token,
    int? tokenIndex,
  });

  /// Splits [pron] into moras for ruby rendering.
  List<String> splitIntoMorasForRuby(String pron);

  /// Returns the number of moras in [pron].
  int countMoras(String pron);

  /// Whether [pron] is a special pronunciation (`∅`, `*`, `sil*`).
  bool isSpecialPronunciation(String pron);

  /// Converts hiragana characters in [pron] to katakana.
  String toKatakana(String pron);
}

/// Converts ruby comparison settings to the engine's alignment options.
PronCompareOptions rubyPronCompareOptions(RubyRenderConfig config) {
  return PronCompareOptions(
    mode: switch (config.pronCompareMode) {
      RubyPronCompareMode.fuzzy => PronCompareMode.fuzzy,
      RubyPronCompareMode.custom => PronCompareMode.custom,
      _ => PronCompareMode.strict,
    },
    vowelEqChoonpu: config.vowelEqChoonpu,
    haEqWa: config.haEqWa,
    heEqE: config.heEqE,
    woEqO: config.woEqO,
    fineGrained: config.fineGrained ?? true,
    mergeTrivialSpans: config.pronCompareMode == RubyPronCompareMode.all,
  );
}

/// [RubyAlignmentProvider] backed by a [Mecari] engine and a live
/// [MecariAnalysis] — the port of upstream `createWasmRubyAlignmentProvider`
/// in `web_demo/index.ts`.
///
/// Token alignment first uses the batch-alignment cache when its token index
/// and joined pronunciation match, then falls back to [Mecari.alignToken].
/// [RubyPronCompareMode.all] maps to strict comparison plus
/// `mergeTrivialSpans`, exactly like upstream.
class MecariRubyAlignmentProvider implements RubyAlignmentProvider {
  /// Creates a provider over [mecari] and the open [analysis], optionally
  /// using the result of [Mecari.alignAllTokensAsync].
  MecariRubyAlignmentProvider(this._mecari, this._analysis, [this._alignments]);

  final Mecari _mecari;
  final MecariAnalysis _analysis;
  final List<List<AlignedSpan>?>? _alignments;

  @override
  bool get hasPronAligner => _mecari.hasPronAligner;

  @override
  List<RubyAlignedSpan> alignPronunciation(
    String surface,
    String pronunciation,
    RubyRenderConfig config, {
    RubyToken? token,
    int? tokenIndex,
  }) {
    final options = rubyPronCompareOptions(config);
    final alignments = _alignments;
    final useCache =
        alignments != null &&
        tokenIndex != null &&
        tokenIndex >= 0 &&
        tokenIndex < alignments.length &&
        pronunciation == _analysis.tokens[tokenIndex].pronunciation;
    final spans = useCache
        ? alignments[tokenIndex]
        : tokenIndex != null
        ? _mecari.alignToken(
            _analysis,
            tokenIndex,
            pronunciation: pronunciation,
            options: options,
          )
        : _mecari.align(surface, pronunciation, options: options);
    return [
      for (final span in spans ?? const <AlignedSpan>[])
        RubyAlignedSpan(
          text: span.text,
          pronunciation: span.pronunciation,
          isTrivial: span.isTrivial,
          isForeignScript: span.isForeignScript,
        ),
    ];
  }

  @override
  List<String> splitIntoMorasForRuby(String pron) => _mecari.splitMoras(pron);

  @override
  int countMoras(String pron) => _mecari.countMoras(pron);

  @override
  bool isSpecialPronunciation(String pron) =>
      _mecari.isSpecialPronunciation(pron);

  @override
  String toKatakana(String pron) => _mecari.toKatakana(pron);
}

/// A rendered ruby segment: [base] text with an optional [ruby]
/// annotation. A `null` [ruby] marks a trivial span (upstream: an empty
/// `<rt>` without `<rp>` parentheses).
class RubySegment {
  /// Creates a segment.
  const RubySegment(this.base, this.ruby);

  /// The base (surface) text.
  final String base;

  /// The ruby annotation runs, or `null` when there is nothing to show
  /// above the base.
  final List<RubyRun>? ruby;

  @override
  bool operator ==(Object other) {
    if (other is! RubySegment) return false;
    if (other.base != base) return false;
    final a = ruby;
    final b = other.ruby;
    if (a == null || b == null) return a == null && b == null;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode =>
      Object.hash(base, ruby == null ? 0 : Object.hashAll(ruby!));

  @override
  String toString() {
    final runs = ruby;
    return runs == null ? base : '$base(${runs.join()})';
  }
}

/// One run of a ruby annotation: [text] (a mora, plain text, pause symbol
/// or separator) with optional pitch-accent markers. [phraseStart] adds a
/// `^` phrase-start marker before the text and [downPitch] a `!`
/// down-pitch marker after it, like the upstream web demo.
class RubyRun {
  /// Creates a run.
  const RubyRun(this.text, {this.phraseStart = false, this.downPitch = false});

  /// The text of this run.
  final String text;

  /// Whether this run starts an accent phrase (`^` marker).
  final bool phraseStart;

  /// Whether the pitch drops after this run (`!` marker).
  final bool downPitch;

  @override
  bool operator ==(Object other) =>
      other is RubyRun &&
      other.text == text &&
      other.phraseStart == phraseStart &&
      other.downPitch == downPitch;

  @override
  int get hashCode => Object.hash(text, phraseStart, downPitch);

  @override
  String toString() => '${phraseStart ? '^' : ''}$text${downPitch ? '!' : ''}';
}

/// The rendered ruby output of a token list: whitespace `String`s and
/// [RubySegment]s in reading order (the port of the upstream
/// `<mecari-ruby>` DOM).
typedef RubyFlow = List<Object>;

const String _emptyPron = '∅';
const String _unknownPron = '*';

bool _isOmittedPronunciation(String pron) =>
    pron.isEmpty || pron == _emptyPron || pron == _unknownPron;

bool _pronPartHasPitchAccentAnnotation(RubyPronPart part) =>
    part.hasAccent && (part.accentType != 0 || part.phraseStart);

bool _tokenHasPitchAccentAnnotation(RubyToken token) =>
    token.pronParts.any(_pronPartHasPitchAccentAnnotation);

String _formatPauseText(String pron, RubyPauseRenderMode mode) =>
    switch (mode) {
      RubyPauseRenderMode.none => '',
      RubyPauseRenderMode.symbol => '⏸️',
      RubyPauseRenderMode.verbatim => pron,
    };

/// The accent annotation of a slice: [phraseStart] is the mora index
/// carrying the `^` marker (or null), [downPitch] the mora index after
/// which the pitch drops (upstream `AccentInfo`).
class _AccentInfo {
  const _AccentInfo(this.phraseStart, this.downPitch);

  final int? phraseStart;
  final int downPitch;
}

/// One accumulated subnode slice of the current aligned span.
class _Slice {
  const _Slice(this.pron, this.accent);

  final String pron;
  final _AccentInfo? accent;
}

/// Formats one pronunciation into annotation runs (upstream
/// `appendFormattedPronunciation`): pause pronunciations become pause
/// symbols, foreign-script pronunciations are katakanized, and annotated
/// pronunciations split into moras carrying `^`/`!` markers.
List<RubyRun> _formattedPronRuns(
  String pron,
  _AccentInfo? accent,
  RubyPauseRenderMode pauseRenderMode,
  bool useKatakana,
  RubyAlignmentProvider provider,
) {
  if (_isOmittedPronunciation(pron)) {
    return const [];
  }
  if (pron.startsWith('sil-')) {
    final pauseText = _formatPauseText(pron, pauseRenderMode);
    return pauseText.isEmpty ? const [] : [RubyRun(pauseText)];
  }
  final displayPron = useKatakana ? provider.toKatakana(pron) : pron;
  if (accent == null) {
    return [RubyRun(displayPron)];
  }
  final moras = provider.splitIntoMorasForRuby(displayPron);
  return [
    for (var i = 0; i < moras.length; i++)
      RubyRun(
        moras[i],
        phraseStart: accent.phraseStart != null && i == accent.phraseStart,
        downPitch: accent.downPitch > 0 && i + 1 == accent.downPitch,
      ),
  ];
}

/// Renders the whole token surface as one segment (upstream
/// `appendWholeTextToken`), used for unaligned tokens and single-span
/// tokens.
List<RubySegment> _wholeTextTokenSegments(
  RubyToken token,
  RubyRenderConfig config,
  RubyAlignmentProvider provider, {
  bool? wholeSpanIsForeign,
}) {
  final runs = <RubyRun>[];
  for (final part in token.pronParts) {
    if (_isOmittedPronunciation(part.pronunciation)) {
      continue;
    }
    final useKatakana =
        !token.isSemiotic &&
        (part.isForeignScript ?? wholeSpanIsForeign ?? false);
    _AccentInfo? accent;
    if (config.displayPitchAccents && part.hasAccent) {
      accent = _AccentInfo(part.phraseStart ? 0 : null, part.accentType);
    }
    final partRuns = _formattedPronRuns(
      part.pronunciation,
      accent,
      config.pauseRenderMode,
      useKatakana,
      provider,
    );
    if (partRuns.isNotEmpty) {
      if (runs.isNotEmpty) {
        runs.add(const RubyRun(' '));
      }
      runs.addAll(partRuns);
    }
  }
  return [RubySegment(token.surface, runs.isEmpty ? null : runs)];
}

/// Renders one token into segments (upstream `appendTextToken`): aligns
/// the pronunciation to the surface and decides per span whether to show
/// the ruby annotation.
List<RubySegment> _textTokenSegments(
  RubyToken token,
  RubyRenderConfig config,
  RubyAlignmentProvider provider,
  int tokenIndex,
) {
  final fineGrained = config.fineGrained ?? true;
  final showAll = config.pronCompareMode == RubyPronCompareMode.all;
  if ((showAll && !fineGrained) ||
      !provider.hasPronAligner ||
      token.pronParts.isEmpty ||
      token.pronParts.any(
        (part) => provider.isSpecialPronunciation(part.pronunciation),
      )) {
    return _wholeTextTokenSegments(token, config, provider);
  }

  final concatenatedPron = token.pronParts
      .map((part) => part.pronunciation)
      .join();
  final spans = provider.alignPronunciation(
    token.surface,
    concatenatedPron,
    config,
    token: token,
    tokenIndex: tokenIndex,
  );
  if (spans.isEmpty) {
    return _wholeTextTokenSegments(token, config, provider);
  }

  if (spans.length == 1) {
    if (!showAll &&
        spans[0].isTrivial &&
        (!config.displayPitchAccents ||
            !_tokenHasPitchAccentAnnotation(token))) {
      return [RubySegment(token.surface, null)];
    }
    return _wholeTextTokenSegments(
      token,
      config,
      provider,
      wholeSpanIsForeign: spans[0].isForeignScript,
    );
  }

  // Multiple spans: walk subnode pronunciations and spans in parallel,
  // slicing each subnode pronunciation across span boundaries and
  // flushing one segment per span (upstream `appendTextToken` loop).
  var subnodeI = 0;
  var subnodePronPos = 0;
  var spansI = 0;
  var remainingPron = spans[0].pronunciation;
  var isTrivial = spans[0].isTrivial;
  var spanSlices = <_Slice>[];
  final segments = <RubySegment>[];

  void flushCurrentSpan() {
    final span = spans[spansI];
    final hasSpanAccent = spanSlices.any((slice) => slice.accent != null);
    if (!showAll && isTrivial && !hasSpanAccent) {
      segments.add(RubySegment(span.text, null));
    } else {
      final useKatakana = !token.isSemiotic && (span.isForeignScript ?? false);
      final runs = <RubyRun>[];
      for (final slice in spanSlices) {
        if (_isOmittedPronunciation(slice.pron) && slice.accent == null) {
          continue;
        }
        final partRuns = _formattedPronRuns(
          slice.pron,
          slice.accent,
          config.pauseRenderMode,
          useKatakana,
          provider,
        );
        if (partRuns.isNotEmpty) {
          if (runs.isNotEmpty) {
            runs.add(const RubyRun(' '));
          }
          runs.addAll(partRuns);
        }
      }
      segments.add(RubySegment(span.text, runs.isEmpty ? null : runs));
    }
    spanSlices = <_Slice>[];
  }

  while (true) {
    final pronPart = token.pronParts[subnodeI];
    final availableSubnodePron = pronPart.pronunciation.length - subnodePronPos;
    final sliceLen = remainingPron.length < availableSubnodePron
        ? remainingPron.length
        : availableSubnodePron;
    final pron = remainingPron.substring(0, sliceLen);

    _AccentInfo? accent;
    if (config.displayPitchAccents && pronPart.hasAccent) {
      final renderedMoras = provider.countMoras(
        pronPart.pronunciation.substring(0, subnodePronPos),
      );
      final phraseStart = pronPart.phraseStart && renderedMoras == 0;
      final sliceMoras = provider.countMoras(pron);
      if (phraseStart ||
          (renderedMoras < pronPart.accentType &&
              renderedMoras + sliceMoras >= pronPart.accentType)) {
        accent = _AccentInfo(
          phraseStart ? 0 : null,
          pronPart.accentType > renderedMoras
              ? pronPart.accentType - renderedMoras
              : 0,
        );
      }
    }

    spanSlices.add(_Slice(pron, accent));

    subnodePronPos += pron.length;
    remainingPron = remainingPron.substring(pron.length);
    if (remainingPron.isEmpty) {
      flushCurrentSpan();
      spansI++;
      if (spansI == spans.length) {
        break;
      }
      remainingPron = spans[spansI].pronunciation;
      isTrivial = spans[spansI].isTrivial;
    }

    if (subnodePronPos == pronPart.pronunciation.length) {
      subnodeI++;
      subnodePronPos = 0;
      if (subnodeI == token.pronParts.length) {
        if (spanSlices.isNotEmpty) {
          flushCurrentSpan();
        }
        break;
      }
    }
  }
  return segments;
}

/// Renders [tokens] into a [RubyFlow] (upstream
/// `renderTokensToRubyDom`, minus the DOM). Whitespace between tokens is
/// preserved as raw strings; `\n` inside them marks a line break.
RubyFlow renderRubyTokens(
  List<RubyToken> tokens,
  RubyRenderConfig config,
  RubyAlignmentProvider provider, {
  String trailingWhitespace = '',
}) {
  final flow = <Object>[];
  for (var i = 0; i < tokens.length; i++) {
    final token = tokens[i];
    if (token.leadingWhitespace.isNotEmpty) {
      flow.add(token.leadingWhitespace);
    }
    if (token.isSemiotic && !config.annotateSemiotics) {
      flow.add(RubySegment(token.surface, null));
    } else {
      flow.addAll(_textTokenSegments(token, config, provider, i));
    }
  }
  if (trailingWhitespace.isNotEmpty) {
    flow.add(trailingWhitespace);
  }
  return flow;
}

/// Serializes [flow] to plain text (upstream `rubyDomToPlainText`):
/// annotated segments read as `base(ruby)` with `^`/`!` markers, trivial
/// segments as their base text, whitespace verbatim.
String rubyFlowToPlainText(RubyFlow flow) {
  final buffer = StringBuffer();
  for (final item in flow) {
    if (item is RubySegment) {
      buffer.write(item.base);
      final runs = item.ruby;
      if (runs != null) {
        buffer.write('(');
        for (final run in runs) {
          if (run.phraseStart) {
            buffer.write('^');
          }
          buffer.write(run.text);
          if (run.downPitch) {
            buffer.write('!');
          }
        }
        buffer.write(')');
      }
    } else {
      buffer.write(item as String);
    }
  }
  return buffer.toString();
}
