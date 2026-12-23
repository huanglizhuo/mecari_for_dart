@TestOn('vm')
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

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

Future<List<_TokenResult>> _results(
  Mecari mecari,
  List<String> sentences,
) async {
  final results = <_TokenResult>[];
  for (final sentence in sentences) {
    final analysis = await mecari.analyze(
      sentence,
      model: MecariModel.readings,
    );
    results.addAll([
      for (final token in analysis.tokens)
        (
          surface: token.surface,
          pronunciation: token.pronunciation,
          start: token.start,
          end: token.end,
        ),
    ]);
  }
  return results;
}

Future<List<_TokenResult>> _analyzeInIsolate((String, List<String>) input) =>
    Isolate.run(() async {
      final mecari = await Mecari.create();
      try {
        await mecari.loadModelFile(MecariModel.readings, input.$1);
        return await _results(mecari, input.$2);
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
    await mecari.loadModelFile(MecariModel.readings, modelPath);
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
    test('$label is safe and preserves positions', () async {
      final analysis = await mecari.analyze(text, model: MecariModel.readings);
      expectTokenPositions(analysis);
    }, skip: modelsSkip);
  }

  test(
    '10,000-character fixture text is safe and preserves positions',
    () async {
      final buffer = StringBuffer();
      while (buffer.length < 10000) {
        buffer.write(sentences[buffer.length % sentences.length]);
      }
      final text = buffer.toString().substring(0, 10000);
      expect(text.length, 10000);
      final analysis = await mecari.analyze(text, model: MecariModel.readings);
      expectTokenPositions(analysis);
    },
    skip: modelsSkip,
  );

  test('a loaded .bin survives reloads and losing its file', () async {
    final dir = Directory.systemTemp.createTempSync('mecari_model_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File(modelPath).copySync('${dir.path}/model.bin');
    final bytes = file.readAsBytesSync();
    final fresh = await Mecari.create();
    addTearDown(fresh.dispose);
    final expected = await _results(mecari, sentences);

    await fresh.loadModelFile(MecariModel.readings, file.path);
    await fresh.loadModelFile(MecariModel.readings, file.path);
    file.deleteSync();
    expect(await _results(fresh, sentences), expected);

    // A failed load must not disturb the model that is already loaded.
    final bad = File('${dir.path}/bad.bin');
    for (final content in [
      Uint8List(0),
      Uint8List.fromList([1, 2, 3]),
      Uint8List.sublistView(bytes, 0, bytes.length ~/ 2),
    ]) {
      bad.writeAsBytesSync(content);
      await expectLater(
        fresh.loadModelFile(MecariModel.readings, bad.path),
        throwsA(isA<MecariException>()),
      );
    }
    expect(await _results(fresh, sentences), expected);

    // Heap-backed bytes give the same results as the mapped file.
    expect(await fresh.unloadModel(MecariModel.readings), isTrue);
    await fresh.loadModel(MecariModel.readings, bytes);
    expect(await _results(fresh, sentences), expected);
  }, skip: modelsSkip);

  test(
    '1,000 analysis lifecycles grow RSS by at most 20 MiB',
    () async {
      var rss100 = 0;
      var rss1000 = 0;
      for (var i = 1; i <= 1000; i++) {
        final engine = await Mecari.create();
        await engine.loadModelFile(MecariModel.readings, modelPath);
        await engine.analyze(
          sentences[(i - 1) % sentences.length],
          model: MecariModel.readings,
        );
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
    final expected = await _results(mecari, sentences);
    final results = await Future.wait([
      _analyzeInIsolate((modelPath, sentences)),
      _analyzeInIsolate((modelPath, sentences)),
    ]);
    expect(results[0], expected);
    expect(results[1], expected);
  }, skip: modelsSkip);
}
