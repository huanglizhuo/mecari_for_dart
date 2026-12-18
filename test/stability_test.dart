@TestOn('vm')
library;

import 'dart:io';
import 'dart:isolate';

import 'package:mecari_for_dart/mecari_for_dart.dart';
import 'package:test/test.dart';

import 'helpers/models_source.dart';
import 'helpers/token_positions.dart';

typedef _TokenResult = ({
  String surface,
  String pronunciation,
  int start,
  int end,
});

List<_TokenResult> _results(Mecari mecari, List<String> sentences) {
  final results = <_TokenResult>[];
  for (final sentence in sentences) {
    final analysis = mecari.analyze(sentence, model: MecariModel.readings);
    try {
      results.addAll([
        for (final token in analysis.tokens)
          (
            surface: token.surface,
            pronunciation: token.pronunciation,
            start: token.start,
            end: token.end,
          ),
      ]);
    } finally {
      analysis.dispose();
    }
  }
  return results;
}

Future<List<_TokenResult>> _analyzeInIsolate((String, List<String>) input) =>
    Isolate.run(() async {
      final mecari = await Mecari.create();
      try {
        mecari.loadModelFile(MecariModel.readings, input.$1);
        return _results(mecari, input.$2);
      } finally {
        mecari.dispose();
      }
    });

void main() {
  late Mecari mecari;
  late String modelPath;
  late List<String> sentences;

  setUpAll(() async {
    if (modelsSkip != null) return;
    modelPath = decompressedModelFile(MecariModel.readings)!;
    sentences = File('test/fixtures/sentences.txt').readAsLinesSync();
    mecari = await Mecari.create();
    mecari.loadModelFile(MecariModel.readings, modelPath);
  });

  tearDownAll(() {
    if (modelsSkip != null) return;
    mecari.dispose();
  });

  for (final (label, text) in [
    ('empty string', ''),
    ('spaces', '   '),
    ('newlines and tabs', '\n\t \n'),
  ]) {
    test('$label is safe and preserves positions', () {
      final analysis = mecari.analyze(text, model: MecariModel.readings);
      try {
        expectTokenPositions(analysis);
      } finally {
        analysis.dispose();
      }
    }, skip: modelsSkip);
  }

  test('10,000-character fixture text is safe and preserves positions', () {
    final buffer = StringBuffer();
    while (buffer.length < 10000) {
      buffer.write(sentences[buffer.length % sentences.length]);
    }
    final text = buffer.toString().substring(0, 10000);
    expect(text.length, 10000);
    final analysis = mecari.analyze(text, model: MecariModel.readings);
    try {
      expectTokenPositions(analysis);
    } finally {
      analysis.dispose();
    }
  }, skip: modelsSkip);

  test(
    '1,000 sync/async analysis lifecycles grow RSS by at most 20 MiB',
    () async {
      var rss100 = 0;
      var rss1000 = 0;
      for (var i = 1; i <= 1000; i++) {
        final engine = await Mecari.create();
        engine.loadModelFile(MecariModel.readings, modelPath);
        final analysis = engine.analyze(
          sentences[(i - 1) % sentences.length],
          model: MecariModel.readings,
        );
        analysis.dispose();
        final asyncAnalysis = await engine.analyzeAsync(
          sentences[(i - 1) % sentences.length],
          model: MecariModel.readings,
        );
        asyncAnalysis.dispose();
        engine.dispose();
        if (i == 100) rss100 = ProcessInfo.currentRss;
        if (i == 1000) rss1000 = ProcessInfo.currentRss;
      }
      final growth = rss1000 - rss100;
      print(
        'STRESS rss_100_bytes=$rss100 rss_1000_bytes=$rss1000 '
        'growth_bytes=$growth',
      );
      expect(
        growth,
        lessThanOrEqualTo(20 * 1024 * 1024),
        reason: 'RSS grew from $rss100 to $rss1000 bytes',
      );
    },
    skip: modelsSkip,
    tags: ['stress'],
    timeout: const Timeout(Duration(minutes: 20)),
  );

  test('two isolates produce the same results as one isolate', () async {
    final expected = _results(mecari, sentences);
    final results = await Future.wait([
      _analyzeInIsolate((modelPath, sentences)),
      _analyzeInIsolate((modelPath, sentences)),
    ]);
    expect(results[0], expected);
    expect(results[1], expected);
  }, skip: modelsSkip);
}
