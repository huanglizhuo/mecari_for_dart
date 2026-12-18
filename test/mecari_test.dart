import 'dart:typed_data';

import 'package:mecari_for_dart/mecari_for_dart.dart';
import 'package:test/test.dart';

import 'helpers/models_source.dart';
import 'helpers/token_positions.dart';

/// Shared engine with all models and the pron aligner loaded; created even
/// without models so that the model-independent tests can run.
late final Mecari mecari;

void _expectSpansEqual(List<AlignedSpan> actual, List<AlignedSpan> expected) {
  expect(actual.length, expected.length);
  for (var i = 0; i < actual.length; i++) {
    final a = actual[i];
    final e = expected[i];
    expect(a.text, e.text, reason: 'span $i text');
    expect(a.pronunciation, e.pronunciation, reason: 'span $i pronunciation');
    expect(a.isTrivial, e.isTrivial, reason: 'span $i isTrivial');
    expect(
      a.isForeignScript,
      e.isForeignScript,
      reason: 'span $i isForeignScript',
    );
  }
}

void _expectAlignAllEqual(
  List<List<AlignedSpan>?> actual,
  List<List<AlignedSpan>?> expected,
) {
  expect(actual.length, expected.length);
  for (var i = 0; i < actual.length; i++) {
    expect(actual[i] == null, expected[i] == null, reason: 'token $i null');
    if (actual[i] != null && expected[i] != null) {
      _expectSpansEqual(actual[i]!, expected[i]!);
    }
  }
}

void _expectAnalysisEqual(MecariAnalysis actual, MecariAnalysis expected) {
  expect(actual.text, expected.text);
  expect(actual.normalizedText, expected.normalizedText);
  expect(actual.hasNormalizationChanges, expected.hasNormalizationChanges);
  expect(actual.hasPitchAccent, expected.hasPitchAccent);
  expect(actual.trailingWhitespace, expected.trailingWhitespace);
  expect(actual.tokens.length, expected.tokens.length);
  for (var i = 0; i < actual.tokens.length; i++) {
    final a = actual.tokens[i];
    final e = expected.tokens[i];
    expect(a.leadingWhitespace, e.leadingWhitespace, reason: 'token $i');
    expect(a.surface, e.surface, reason: 'token $i');
    expect(a.normalizedSurface, e.normalizedSurface, reason: 'token $i');
    expect(a.origByteBegin, e.origByteBegin, reason: 'token $i');
    expect(a.origByteEnd, e.origByteEnd, reason: 'token $i');
    expect(a.normByteBegin, e.normByteBegin, reason: 'token $i');
    expect(a.normByteEnd, e.normByteEnd, reason: 'token $i');
    expect(a.isSemiotic, e.isSemiotic, reason: 'token $i');
    expect(a.start, e.start, reason: 'token $i start');
    expect(a.end, e.end, reason: 'token $i end');
    expect(a.pronParts.length, e.pronParts.length, reason: 'token $i');
    for (var j = 0; j < a.pronParts.length; j++) {
      final ap = a.pronParts[j];
      final ep = e.pronParts[j];
      expect(ap.pronunciation, ep.pronunciation, reason: 'token $i part $j');
      expect(ap.hasAccent, ep.hasAccent, reason: 'token $i part $j');
      expect(ap.phraseStart, ep.phraseStart, reason: 'token $i part $j');
      expect(ap.accentType, ep.accentType, reason: 'token $i part $j');
      expect(
        ap.isForeignScript,
        ep.isForeignScript,
        reason: 'token $i part $j',
      );
    }
  }
}

void main() {
  setUpAll(() async {
    mecari = await Mecari.create(moduleUrl: moduleUrl);
    if (modelsSkip == null) {
      await loadModelFromSource(mecari, MecariModel.readings);
      await loadModelFromSource(mecari, MecariModel.prons);
      await loadModelFromSource(mecari, MecariModel.readingsPitch);
      await loadPronAlignerFromSource(mecari);
    }
  });

  group('model-independent', () {
    test('MecariModel ids, file names, and pitch-accent models', () {
      expect(MecariModel.readings.id, 'mecari_readings');
      expect(MecariModel.readings.fileName, 'mecari_readings.bin.xz');
      expect(
        MecariModel.readingsPitch.fileName,
        'mecari_readings_pitch.bin.xz',
      );
      expect(MecariModel.values.where((m) => m.hasPitchAccent), {
        MecariModel.readingsPitch,
        MecariModel.pronsPitch,
      });
      expect(pronAlignerFileName, 'mecari_pron_aligner.bin');
    });

    test('toKatakana converts hiragana to katakana', () {
      expect(mecari.toKatakana('しぇいく'), 'シェイク');
    });

    test('splitMoras splits small kana units', () {
      expect(mecari.splitMoras('きょうと'), ['きょ', 'う', 'と']);
    });

    test('countMoras counts moras', () {
      expect(mecari.countMoras('きょうと'), 3);
    });

    test('isSpecialPronunciation recognizes every special marker form', () {
      for (final pron in ['∅', '*', 'sil', 'sil-s', 'sil-m', 'sil-l']) {
        expect(mecari.isSpecialPronunciation(pron), isTrue, reason: pron);
      }
      // The native predicate accepts the whole `sil` prefix, not only the
      // four canonical silence markers above.
      expect(mecari.isSpecialPronunciation('silence'), isTrue);
      expect(mecari.isSpecialPronunciation('とうきょう'), isFalse);
    });

    test('isForeignScript detects foreign script', () {
      expect(mecari.isForeignScript('hello'), isTrue);
      expect(mecari.isForeignScript('東京'), isFalse);
    });

    test('upstreamRevision is the pinned google/mecari sha', () {
      expect(mecari.upstreamRevision, startsWith('994d38ee'));
    });

    test('analyze without a loaded model throws MecariException', () async {
      final fresh = await Mecari.create(moduleUrl: moduleUrl);
      addTearDown(fresh.dispose);
      expect(
        () => fresh.analyze('東京', model: MecariModel.readings),
        throwsA(
          isA<MecariException>()
              .having((e) => e.code, 'code', greaterThan(0))
              .having(
                (e) => e.message,
                'message',
                contains('Model is not loaded'),
              ),
        ),
      );
    });

    test(
      'analyzeAsync without a loaded model throws MecariException',
      () async {
        final fresh = await Mecari.create(moduleUrl: moduleUrl);
        addTearDown(fresh.dispose);
        await expectLater(
          fresh.analyzeAsync('東京', model: MecariModel.readings),
          throwsA(
            isA<MecariException>()
                .having((e) => e.code, 'code', greaterThan(0))
                .having(
                  (e) => e.message,
                  'message',
                  contains('Model is not loaded'),
                ),
          ),
        );
      },
    );

    test('calls on a disposed Mecari throw StateError', () async {
      final fresh = await Mecari.create(moduleUrl: moduleUrl);
      fresh.dispose();
      expect(
        () => fresh.analyze('東京', model: MecariModel.readings),
        throwsStateError,
      );
      expect(() => fresh.toKatakana('しぇいく'), throwsStateError);
      fresh.dispose(); // Idempotent.
    });
  });

  group('with models', () {
    test('readings: token surfaces reconstruct the input', () {
      final a = mecari.analyze('東京へ行く', model: MecariModel.readings);
      expect(a.text, '東京へ行く');
      expect(a.tokens.map((t) => t.surface).join(), '東京へ行く');
      expect(a.normalizedText, '東京へ行く');
      expect(a.hasNormalizationChanges, isFalse);
      expect(a.trailingWhitespace, '');
    }, skip: modelsSkip);

    test(
      'foreign-script readings are marked per part and convert to katakana',
      () {
        final a = mecari.analyze('新しいiPhoneを使う', model: MecariModel.readings);
        addTearDown(a.dispose);
        final foreign = a.tokens.singleWhere((t) => t.surface == 'iPhone');
        expect(foreign.pronParts, isNotEmpty);
        expect(foreign.pronParts.every((part) => part.isForeignScript), isTrue);
        expect(foreign.pronunciation, 'あいふぉん');
        expect(
          foreign.pronParts
              .map((part) => mecari.toKatakana(part.pronunciation))
              .join(),
          'アイフォン',
        );
        final japanese = a.tokens.singleWhere((t) => t.surface == '新しい');
        expect(
          japanese.pronParts.every((part) => part.isForeignScript),
          isFalse,
        );
      },
      skip: modelsSkip,
    );

    test('readings: 東京 reads とうきょう and particle へ stays へ', () {
      final a = mecari.analyze('東京へ行く', model: MecariModel.readings);
      expect(a.tokens.first.surface, '東京');
      expect(a.tokens.first.pronunciation, 'とうきょう');
      final particle = a.tokens.firstWhere((t) => t.surface == 'へ');
      expect(particle.pronunciation, 'へ');
    }, skip: modelsSkip);

    test('prons: 東京 reads とーきょー and particle へ reads え', () {
      final a = mecari.analyze('東京へ行く', model: MecariModel.prons);
      expect(a.tokens.first.pronunciation, 'とーきょー');
      final particle = a.tokens.firstWhere((t) => t.surface == 'へ');
      expect(particle.pronunciation, 'え');
    }, skip: modelsSkip);

    test('readingsPitch: pitch accent and phrase starts', () {
      final a = mecari.analyze(
        '３月１日は日曜日で祝日晴れの日でした',
        model: MecariModel.readingsPitch,
      );
      expect(a.hasPitchAccent, isTrue);
      expect(
        a.tokens.expand((t) => t.pronParts).any((p) => p.phraseStart),
        isTrue,
      );
    }, skip: modelsSkip);

    test('normalization keeps original and normalized surfaces', () {
      final a = mecari.analyze(
        '３月１日は日曜日で祝日晴れの日でした',
        model: MecariModel.readingsPitch,
      );
      expect(a.hasNormalizationChanges, isTrue);
      final changed = a.tokens
          .where((t) => t.surface != t.normalizedSurface)
          .toList();
      expect(changed, isNotEmpty);
      expect(changed.first.surface, contains('３'));
      expect(changed.first.normalizedSurface, contains('3'));
    }, skip: modelsSkip);

    test('alignToken maps spans back to the original text', () {
      final a = mecari.analyze('東京へ行く', model: MecariModel.readings);
      final spans = mecari.alignToken(a, 0);
      expect(spans.map((s) => s.text).join(), '東京');
    }, skip: modelsSkip);

    test('align aligns a bare surface/pronunciation pair', () {
      final spans = mecari.align('東京', 'とうきょう');
      expect(spans, isNotEmpty);
      expect(spans.map((s) => s.text).join(), '東京');
    }, skip: modelsSkip);

    test('hasModel and hasPronAligner report loaded models', () {
      expect(mecari.hasModel(MecariModel.readings), isTrue);
      expect(mecari.hasModel(MecariModel.tenji), isFalse);
      expect(mecari.hasPronAligner, isTrue);
    }, skip: modelsSkip);

    test('loadModel, loadModelById, and loadPronAlignerFile', () async {
      final fresh = await Mecari.create(moduleUrl: moduleUrl);
      addTearDown(fresh.dispose);
      fresh.loadModel(
        MecariModel.readings,
        await modelBytes('mecari_readings.bin.xz'),
      );
      fresh.loadModelById(
        'mecari_prons',
        await modelBytes('mecari_prons.bin.xz'),
      );
      if (canLoadFromFile) {
        fresh.loadPronAlignerFile('$modelsLocation/$pronAlignerFileName');
      } else {
        // No file system in the browser: the *File variants throw.
        expect(
          () => fresh.loadModelFile(
            MecariModel.readings,
            'mecari_readings.bin.xz',
          ),
          throwsUnsupportedError,
        );
        expect(
          () => fresh.loadPronAlignerFile(pronAlignerFileName),
          throwsUnsupportedError,
        );
        fresh.loadPronAligner(await modelBytes(pronAlignerFileName));
      }
      expect(fresh.hasModel(MecariModel.readings), isTrue);
      expect(fresh.hasModel(MecariModel.prons), isTrue);
      expect(fresh.hasPronAligner, isTrue);
      final a = fresh.analyze('東京へ行く', model: MecariModel.prons);
      expect(a.tokens.first.pronunciation, 'とーきょー');
    }, skip: modelsSkip);

    test('accessors on a disposed MecariAnalysis throw StateError', () {
      final a = mecari.analyze('東京', model: MecariModel.readings);
      a.dispose();
      expect(() => a.text, throwsStateError);
      expect(() => a.tokens, throwsStateError);
      a.dispose(); // Idempotent.
    }, skip: modelsSkip);
  });

  group('async analysis and batch alignment', () {
    test('analyzeAsync matches analyze field by field', () async {
      for (final text in ['東京へ行く', '２０人😀\nﾊﾝｶｸ 東京\r\n']) {
        final synchronous = mecari.analyze(text, model: MecariModel.readings);
        final asynchronous = await mecari.analyzeAsync(
          text,
          model: MecariModel.readings,
        );
        try {
          _expectAnalysisEqual(asynchronous, synchronous);
          expectTokenPositions(asynchronous);
        } finally {
          asynchronous.dispose();
          synchronous.dispose();
        }
      }
      final golden = await mecari.analyzeAsync(
        '東京へ行く',
        model: MecariModel.readings,
      );
      try {
        expect(golden.tokens.first.pronunciation, 'とうきょう');
        expect(
          golden.tokens.firstWhere((t) => t.surface == 'へ').pronunciation,
          'へ',
        );
      } finally {
        golden.dispose();
      }
    }, skip: modelsSkip);

    test('three concurrent analyzeAsync calls all match analyze', () async {
      const texts = ['東京へ行く', '新しいiPhoneを使う', '３月１日😀\n祝日'];
      final analyses = await Future.wait([
        for (final text in texts)
          mecari.analyzeAsync(text, model: MecariModel.readings),
      ]);
      try {
        for (var i = 0; i < analyses.length; i++) {
          final synchronous = mecari.analyze(
            texts[i],
            model: MecariModel.readings,
          );
          try {
            _expectAnalysisEqual(analyses[i], synchronous);
          } finally {
            synchronous.dispose();
          }
        }
      } finally {
        for (final analysis in analyses) {
          analysis.dispose();
        }
      }
    }, skip: modelsSkip);

    test(
      'mutations during analyzeAsync throw; dispose works afterwards',
      () async {
        final fresh = await Mecari.create(moduleUrl: moduleUrl);
        addTearDown(fresh.dispose);
        fresh.loadModel(
          MecariModel.readings,
          await modelBytes(MecariModel.readings.fileName),
        );
        final pending = fresh.analyzeAsync(
          List.filled(100, '東京へ行く').join(),
          model: MecariModel.readings,
        );
        final inProgress = throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'An async analysis is in progress',
          ),
        );
        expect(() => fresh.dispose(), inProgress);
        expect(() => fresh.unloadModel(MecariModel.readings), inProgress);
        expect(
          () => fresh.loadModel(MecariModel.readings, Uint8List(0)),
          inProgress,
        );
        expect(() => fresh.loadPronAligner(Uint8List(0)), inProgress);
        expect(fresh.hasModel(MecariModel.readings), isTrue);
        expect(fresh.toKatakana('しぇいく'), 'シェイク');
        final analysis = await pending;
        analysis.dispose();
        fresh.dispose();
      },
      skip: modelsSkip,
    );

    test('alignAllTokens matches alignToken and its async version', () async {
      final analysis = mecari.analyze(
        '東京へ行く。\n２０人😀',
        model: MecariModel.readings,
      );
      try {
        final synchronous = mecari.alignAllTokens(analysis);
        final asynchronous = await mecari.alignAllTokensAsync(analysis);
        _expectAlignAllEqual(asynchronous, synchronous);
        expect(synchronous.length, analysis.tokens.length);
        expect(synchronous.whereType<List<AlignedSpan>>(), isNotEmpty);
        for (var i = 0; i < synchronous.length; i++) {
          final spans = synchronous[i];
          if (spans != null) {
            _expectSpansEqual(spans, mecari.alignToken(analysis, i));
          }
        }
      } finally {
        analysis.dispose();
      }
    }, skip: modelsSkip);

    test('batch alignment rejects a disposed analysis', () async {
      final analysis = mecari.analyze('東京', model: MecariModel.readings);
      analysis.dispose();
      expect(() => mecari.alignAllTokens(analysis), throwsStateError);
      await expectLater(mecari.alignAllTokensAsync(analysis), throwsStateError);
    }, skip: modelsSkip);

    test('analysis cannot be disposed during async batch alignment', () async {
      final analysis = mecari.analyze(
        List.filled(20, '東京へ行く。').join(),
        model: MecariModel.readings,
      );
      final pending = mecari.alignAllTokensAsync(analysis);
      expect(
        () => analysis.dispose(),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'An async alignment is in progress',
          ),
        ),
      );
      final spans = await pending;
      expect(spans.length, analysis.tokens.length);
      analysis.dispose();
    }, skip: modelsSkip);
  });

  group('async loading', () {
    test('loadModelAsync matches the synchronous loadModel', () async {
      final fresh = await Mecari.create(moduleUrl: moduleUrl);
      addTearDown(fresh.dispose);
      await fresh.loadModelAsync(
        MecariModel.readings,
        await modelBytes(MecariModel.readings.fileName),
      );
      final a = fresh.analyze('東京へ', model: MecariModel.readings);
      expect(a.tokens.first.surface, '東京');
      expect(a.tokens.first.pronunciation, 'とうきょう');
      expect(a.tokens.firstWhere((t) => t.surface == 'へ').pronunciation, 'へ');
    }, skip: modelsSkip);

    test('loadModelFileAsync matches loadModelFile; failures alike', () async {
      final fresh = await Mecari.create(moduleUrl: moduleUrl);
      addTearDown(fresh.dispose);
      if (canLoadFromFile) {
        await fresh.loadModelFileAsync(
          MecariModel.readings,
          '$modelsLocation/${MecariModel.readings.fileName}',
        );
        final a = fresh.analyze('東京へ', model: MecariModel.readings);
        expect(a.tokens.first.pronunciation, 'とうきょう');
        final missing = '/nonexistent/${MecariModel.readings.fileName}';
        // The same exception type as the synchronous version.
        await expectLater(
          fresh.loadModelFileAsync(MecariModel.readings, missing),
          throwsA(
            isA<MecariException>().having(
              (e) => e.code,
              'code',
              greaterThan(0),
            ),
          ),
        );
        expect(
          () => fresh.loadModelFile(MecariModel.readings, missing),
          throwsA(isA<MecariException>()),
        );
      } else {
        await expectLater(
          fresh.loadModelFileAsync(MecariModel.readings, 'mecari_readings'),
          throwsUnsupportedError,
        );
      }
    }, skip: modelsSkip);

    test(
      'calls during an async load throw StateError; normal afterwards',
      () async {
        final fresh = await Mecari.create(moduleUrl: moduleUrl);
        addTearDown(fresh.dispose);
        final loading = fresh.loadModelAsync(
          MecariModel.readings,
          await modelBytes(MecariModel.readings.fileName),
        );
        // While the load is in flight, every other call throws StateError.
        expect(
          () => fresh.analyze('東京', model: MecariModel.readings),
          throwsStateError,
        );
        expect(() => fresh.toKatakana('しぇいく'), throwsStateError);
        final asyncAnalysisExpectation = expectLater(
          fresh.analyzeAsync('東京', model: MecariModel.readings),
          throwsStateError,
        );
        expect(() => fresh.dispose(), throwsStateError);
        expect(
          () => fresh.loadModel(MecariModel.readings, Uint8List(0)),
          throwsStateError,
        );
        await expectLater(
          fresh.loadModelAsync(MecariModel.prons, Uint8List(0)),
          throwsStateError,
        );
        await asyncAnalysisExpectation;
        await loading;
        // After the load completes the engine works normally again.
        final a = fresh.analyze('東京へ', model: MecariModel.readings);
        expect(a.tokens.first.pronunciation, 'とうきょう');
      },
      skip: modelsSkip,
    );

    test('.bin and .bin.xz loads produce the same analysis', () async {
      final binPath = decompressedModelFile(MecariModel.readings);
      // The web cannot decompress the .bin.xz (no xz/lzma, no file system).
      if (binPath == null) return;
      final fromBin = await Mecari.create(moduleUrl: moduleUrl);
      final fromXz = await Mecari.create(moduleUrl: moduleUrl);
      addTearDown(fromBin.dispose);
      addTearDown(fromXz.dispose);
      await fromBin.loadModelFileAsync(MecariModel.readings, binPath);
      fromXz.loadModelFile(
        MecariModel.readings,
        '$modelsLocation/${MecariModel.readings.fileName}',
      );
      final a = fromBin.analyze('東京へ行く', model: MecariModel.readings);
      final b = fromXz.analyze('東京へ行く', model: MecariModel.readings);
      expect(
        [for (final t in a.tokens) t.pronunciation],
        [for (final t in b.tokens) t.pronunciation],
      );
      expect(a.normalizedText, b.normalizedText);
      expect(a.tokens.first.pronunciation, 'とうきょう');
    }, skip: modelsSkip);
  });

  group('model unloading', () {
    test(
      'unload unloads once, analyze fails without the model, reload restores',
      () async {
        final fresh = await Mecari.create(moduleUrl: moduleUrl);
        addTearDown(fresh.dispose);
        fresh.loadModel(
          MecariModel.readings,
          await modelBytes(MecariModel.readings.fileName),
        );
        expect(fresh.hasModel(MecariModel.readings), isTrue);
        expect(fresh.unloadModel(MecariModel.readings), isTrue);
        expect(fresh.hasModel(MecariModel.readings), isFalse);
        // A repeat unload reports that nothing was unloaded.
        expect(fresh.unloadModel(MecariModel.readings), isFalse);

        // Analyzing without the model fails like before the first load.
        expect(
          () => fresh.analyze('東京へ行く', model: MecariModel.readings),
          throwsA(
            isA<MecariException>()
                .having((e) => e.code, 'code', greaterThan(0))
                .having(
                  (e) => e.message,
                  'message',
                  contains('Model is not loaded'),
                ),
          ),
        );

        // Reloading the model restores the golden readings.
        fresh.loadModel(
          MecariModel.readings,
          await modelBytes(MecariModel.readings.fileName),
        );
        expect(fresh.hasModel(MecariModel.readings), isTrue);
        final a = fresh.analyze('東京へ行く', model: MecariModel.readings);
        // The analysis is disposed before the engine (addTearDown above).
        addTearDown(a.dispose);
        expect(a.tokens.first.pronunciation, 'とうきょう');
        expect(a.tokens.firstWhere((t) => t.surface == 'へ').pronunciation, 'へ');
      },
      skip: modelsSkip,
    );

    test('unloadModelById returns false for an unknown id', () async {
      final fresh = await Mecari.create(moduleUrl: moduleUrl);
      addTearDown(fresh.dispose);
      expect(fresh.unloadModelById('mecari_no_such_model'), isFalse);
    });

    test('unload throws StateError after dispose and during a load', () async {
      final disposed = await Mecari.create(moduleUrl: moduleUrl);
      disposed.dispose();
      expect(
        () => disposed.unloadModel(MecariModel.readings),
        throwsStateError,
      );
      expect(
        () => disposed.unloadModelById('mecari_readings'),
        throwsStateError,
      );

      final loading = await Mecari.create(moduleUrl: moduleUrl);
      addTearDown(loading.dispose);
      final load = loading.loadModelAsync(
        MecariModel.readings,
        await modelBytes(MecariModel.readings.fileName),
      );
      // While the load is in flight, unload throws StateError.
      expect(() => loading.unloadModel(MecariModel.readings), throwsStateError);
      await load;
      // After the load completed, unload works again.
      expect(loading.unloadModel(MecariModel.readings), isTrue);
    }, skip: modelsSkip);
  });
}
