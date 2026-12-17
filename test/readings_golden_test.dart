@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:mecari_for_dart/mecari_for_dart.dart';
import 'package:test/test.dart';

import 'helpers/models_source.dart';
import 'helpers/token_positions.dart';

/// Reads benchmark: the `readings` model must segment and read the 20
/// fixture sentences (`test/fixtures/sentences.txt`) exactly as recorded
/// in `test/fixtures/mecari_readings.txt` (the output of the official
/// Mecari web demo for the same model, `surface(reading)` joined by `|`).
///
/// Comparison rules, and no others:
///
/// - the token surfaces must be identical, in order;
/// - the readings must be identical once the fixture's readings lose
///   their spaces (`に じゅう` → `にじゅう`);
/// - a punctuation token whose fixture reading is empty may read as its
///   surface form, or as the equivalent empty pronunciation marker `sil-m`.
///
/// Every other difference fails the test. The fixture holds the engine's raw
/// readings: for sentence 14 that is `iPhone(あいふぉん)`, where the web demo
/// displays foreign-script readings in katakana (`アイフォン`).
void main() {
  final sentences = _readLines('test/fixtures/sentences.txt');
  final golden = [
    for (final line in _readLines('test/fixtures/mecari_readings.txt'))
      _parseGolden(line),
  ];

  /// Engine with the readings model; null without models.
  late Mecari mecari;
  late List<_SentenceDiff> diffs;

  setUpAll(() async {
    if (modelsSkip != null) return;
    mecari = await Mecari.create(moduleUrl: moduleUrl);
    await loadModelFromSource(mecari, MecariModel.readings);
    diffs = [
      for (var i = 0; i < sentences.length; i++)
        _compare(mecari, sentences[i], golden[i]),
    ];
  });

  tearDownAll(() {
    if (modelsSkip != null) return;
    mecari.dispose();
    _printSummary(sentences, golden, diffs);
  });

  test('the fixture is consistent: one golden line per sentence', () {
    expect(golden.length, sentences.length);
    for (var i = 0; i < sentences.length; i++) {
      expect(
        golden[i].map((token) => token.surface).join(),
        sentences[i],
        reason: 'golden line ${i + 1} does not cover its sentence',
      );
      expect(golden[i], isNotEmpty, reason: 'golden line ${i + 1}');
    }
  });

  for (var i = 0; i < sentences.length; i++) {
    final number = i + 1;
    test('sentence $number: segmentation matches the fixture', () {
      expect(
        diffs[i].segmentation,
        isNull,
        reason:
            'sentence $number 「${sentences[i]}」:\n'
            '${diffs[i].segmentation}',
      );
    }, skip: modelsSkip);

    test('sentence $number: readings match the fixture', () {
      expect(
        diffs[i].readings,
        isEmpty,
        reason:
            'sentence $number 「${sentences[i]}」:\n'
            '${diffs[i].readings.map((d) => d.describe()).join('\n')}',
      );
    }, skip: modelsSkip);
  }
}

/// A fixture token.
typedef _GoldenToken = ({String surface, String reading});

/// A token whose reading differs from the fixture.
class _TokenDiff {
  _TokenDiff({
    required this.index,
    required this.surface,
    required this.fixture,
    required this.actual,
    required this.isMarker,
  });

  /// The token's position in the sentence.
  final int index;

  /// The (identical) surface form.
  final String surface;

  /// The fixture reading, spaces removed.
  final String fixture;

  /// The engine's reading.
  final String actual;

  /// Whether the fixture reading is empty and the engine's reading is a
  /// special pronunciation (`sil-*`, `*`, `∅` marker).
  final bool isMarker;

  String describe() =>
      'token ${index + 1} $surface: fixture ${jsonEncode(fixture)}, '
      'actual ${jsonEncode(actual)}'
      '${isMarker ? ' (special pronunciation where the fixture is empty)' : ''}';
}

/// How one sentence differs from the fixture.
class _SentenceDiff {
  _SentenceDiff({this.segmentation, List<_TokenDiff>? readings})
    : readings = readings ?? const [];

  /// The fixture and the actual token sequences, when the surfaces differ;
  /// null when the segmentation matches.
  final String? segmentation;

  /// The tokens whose readings differ (empty when the segmentation
  /// differs: tokens cannot be paired).
  final List<_TokenDiff> readings;
}

/// Every code point is in a Unicode punctuation category (`P*`).
final _punctuation = RegExp(r'^\p{P}+$', unicode: true);

List<String> _readLines(String path) =>
    File(path).readAsLinesSync(encoding: utf8);

/// Parses a golden line `surface(reading)|surface(reading)|…`; spaces in
/// the reading are removed (`に じゅう` → `にじゅう`).
List<_GoldenToken> _parseGolden(String line) => [
  for (final item in line.split('|'))
    if (item.isNotEmpty) _parseGoldenToken(item),
];

_GoldenToken _parseGoldenToken(String item) {
  final open = item.lastIndexOf('(');
  if (open < 0 || !item.endsWith(')')) {
    throw FormatException('not a `surface(reading)` token', item);
  }
  return (
    surface: item.substring(0, open),
    reading: item.substring(open + 1, item.length - 1).replaceAll(' ', ''),
  );
}

/// Analyzes [sentence] with [mecari] (readings model) and compares it
/// with [golden] under the rules of this test.
_SentenceDiff _compare(
  Mecari mecari,
  String sentence,
  List<_GoldenToken> golden,
) {
  final analysis = mecari.analyze(sentence, model: MecariModel.readings);
  try {
    expectTokenPositions(analysis);
    final tokens = analysis.tokens;
    final surfaces = [for (final token in tokens) token.surface];
    final goldenSurfaces = [for (final token in golden) token.surface];
    if (surfaces.length != goldenSurfaces.length ||
        surfaces.join('|') != goldenSurfaces.join('|')) {
      return _SentenceDiff(
        segmentation:
            'token counts: fixture ${golden.length}, '
            'actual ${tokens.length}\n'
            'fixture: ${goldenSurfaces.join('|')}\n'
            'actual:  ${surfaces.join('|')}',
      );
    }
    final readings = <_TokenDiff>[];
    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      final expected = golden[i].reading;
      final actual = token.pronunciation;
      // Empty punctuation: either the surface itself or the sil-m marker.
      if (expected.isEmpty &&
          (actual == token.surface || actual == 'sil-m') &&
          _punctuation.hasMatch(token.surface)) {
        continue;
      }
      if (actual == expected) continue;
      readings.add(
        _TokenDiff(
          index: i,
          surface: token.surface,
          fixture: expected,
          actual: actual,
          isMarker: expected.isEmpty && mecari.isSpecialPronunciation(actual),
        ),
      );
    }
    return _SentenceDiff(readings: readings);
  } finally {
    analysis.dispose();
  }
}

/// Prints how the engine differs from the fixture in total, classifying
/// the reading differences (informational; every difference is a
/// failure of its per-sentence test).
void _printSummary(
  List<String> sentences,
  List<List<_GoldenToken>> golden,
  List<_SentenceDiff> diffs,
) {
  final segmentationDiffs = diffs.where((d) => d.segmentation != null);
  final readingDiffs = [for (final d in diffs) ...d.readings];
  final markerDiffs = readingDiffs.where((d) => d.isMarker);
  final otherDiffs = readingDiffs.where((d) => !d.isMarker);
  print(
    'readings golden: ${sentences.length} sentences, '
    '${golden.fold(0, (n, line) => n + line.length)} fixture tokens; '
    'segmentation differs in ${segmentationDiffs.length} sentence(s); '
    'readings differ in ${diffs.where((d) => d.readings.isNotEmpty).length} '
    'sentence(s), ${readingDiffs.length} token(s): '
    '${markerDiffs.length} special-pronunciation marker(s) where the '
    'fixture is empty, ${otherDiffs.length} other',
  );
  for (final diff in otherDiffs) {
    print('  other reading difference: ${diff.describe()}');
  }
}
