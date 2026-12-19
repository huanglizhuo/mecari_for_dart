/// Decoders of the native JSON schemas (`docs/tasks/T03.md`) into the plain
/// Dart values of `types.dart`. Internal only; shared by both backends.
library;

import 'dart:convert';

import 'types.dart';

List<AlignedSpan> decodeSpans(String json) => _spans(jsonDecode(json) as List);

List<AlignedSpan> _spans(List<Object?> spans) => [
  for (final span in spans.cast<Map<String, Object?>>())
    AlignedSpan(
      text: span['text'] as String,
      pronunciation: span['pronunciation'] as String,
      isTrivial: span['isTrivial'] as bool,
      isForeignScript: span['isForeignScript'] as bool,
    ),
];

/// Decodes the analysis JSON of [text]; [furiganaJson] is the matching
/// `mecari_analysis_align_all` result (one entry per token), if requested.
///
/// The engine reports token positions as UTF-8 byte offsets into [text];
/// they are converted to UTF-16 code unit offsets here.
MecariAnalysis decodeAnalysis(
  String text,
  String json, [
  String? furiganaJson,
]) {
  final decoded = jsonDecode(json) as Map<String, Object?>;
  final jsonTokens = (decoded['tokens'] as List).cast<Map<String, Object?>>();
  final furigana = furiganaJson == null
      ? null
      : (jsonDecode(furiganaJson) as List);
  final units = text.codeUnits;
  var unit = 0;
  var byte = 0;

  /// Advances to the UTF-8 byte offset [target]; returns the UTF-16 index.
  int advanceTo(int target) {
    while (byte < target && unit < units.length) {
      final u = units[unit];
      if (u < 0x80) {
        byte += 1;
      } else if (u < 0x800) {
        byte += 2;
      } else if (u >= 0xD800 &&
          u <= 0xDBFF &&
          unit + 1 < units.length &&
          units[unit + 1] >= 0xDC00 &&
          units[unit + 1] <= 0xDFFF) {
        byte += 4;
        unit += 1;
      } else {
        byte += 3;
      }
      unit += 1;
    }
    return unit;
  }

  final tokens = <MecariToken>[];
  for (var i = 0; i < jsonTokens.length; i++) {
    final token = jsonTokens[i];
    final spans = furigana?[i] as List<Object?>?;
    final start = advanceTo(token['origByteBegin'] as int);
    final end = advanceTo(token['origByteEnd'] as int);
    tokens.add(
      MecariToken(
        leadingWhitespace: token['leadingWhitespace'] as String,
        surface: token['surface'] as String,
        normalizedSurface: token['normalizedSurface'] as String,
        start: start,
        end: end,
        isSemiotic: token['isSemiotic'] as bool,
        pronParts: [
          for (final part
              in (token['pronParts'] as List).cast<Map<String, Object?>>())
            PronPart(
              pronunciation: part['pronunciation'] as String,
              hasAccent: part['hasAccent'] as bool,
              phraseStart: part['phraseStart'] as bool,
              accentType: part['accentType'] as int,
              isForeignScript: part['isForeignScript'] as bool,
            ),
        ],
        furigana: spans == null ? null : _spans(spans),
      ),
    );
  }
  return MecariAnalysis(
    text: text,
    normalizedText: decoded['normalizedText'] as String,
    hasNormalizationChanges: decoded['hasNormalizationChanges'] as bool,
    hasPitchAccent: decoded['hasPitchAccent'] as bool,
    tokens: tokens,
    trailingWhitespace: decoded['trailingWhitespace'] as String,
  );
}
