import 'dart:typed_data';

import 'package:mecari_for_dart/mecari_for_dart.dart';
import 'package:test/test.dart';

import 'helpers/models_source.dart';

/// Shared engine with all models and the pron aligner loaded; created even
/// without models so that the model-independent tests can run.
late final Mecari mecari;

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
        expect(() => fresh.dispose(), throwsStateError);
        expect(
          () => fresh.loadModel(MecariModel.readings, Uint8List(0)),
          throwsStateError,
        );
        await expectLater(
          fresh.loadModelAsync(MecariModel.prons, Uint8List(0)),
          throwsStateError,
        );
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
