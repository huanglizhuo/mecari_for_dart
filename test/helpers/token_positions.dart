/// Shared position invariants of [MecariAnalysis] tokens.
///
/// Used by the position tests, the stability tests and the readings
/// golden test: every token must be the exact substring of the original
/// input that its UTF-16 offsets delimit, tokens must be ordered by
/// position without overlaps, and the text between tokens must be the
/// whitespace the analysis reports.
library;

import 'dart:convert';

import 'package:mecari_for_dart/mecari_for_dart.dart';
import 'package:test/test.dart';

/// Checks the position invariants of every token of [analysis]:
///
/// - tokens are in position order and do not overlap
///   (`token.start >= previous.end`, `token.end >= token.start`);
/// - `analysis.text.substring(token.start, token.end) == token.surface`;
/// - the gap before each token is its `leadingWhitespace`, and the text
///   after the last token is `analysis.trailingWhitespace`.
void expectTokenPositions(MecariAnalysis analysis) {
  final text = analysis.text;
  var cursor = 0;
  for (var i = 0; i < analysis.tokens.length; i++) {
    final token = analysis.tokens[i];
    final at =
        'token $i ${jsonEncode(token.surface)} at '
        '[${token.start}, ${token.end}) of ${jsonEncode(text)}';
    expect(
      token.start,
      greaterThanOrEqualTo(cursor),
      reason: '$at: starts before the previous token ends ($cursor)',
    );
    expect(
      token.end,
      greaterThanOrEqualTo(token.start),
      reason: '$at: ends before it starts',
    );
    expect(
      text.substring(token.start, token.end),
      token.surface,
      reason: '$at: text.substring(start, end) differs from the surface',
    );
    expect(
      text.substring(cursor, token.start),
      token.leadingWhitespace,
      reason:
          '$at: the text before the token differs from '
          'leadingWhitespace ${jsonEncode(token.leadingWhitespace)}',
    );
    cursor = token.end;
  }
  expect(
    text.substring(cursor),
    analysis.trailingWhitespace,
    reason:
        'the text after the last token differs from trailingWhitespace '
        '${jsonEncode(analysis.trailingWhitespace)}',
  );
}
