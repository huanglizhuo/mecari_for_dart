import 'dart:typed_data';

import 'package:mecari_for_dart/mecari_for_dart.dart';
import 'package:test/test.dart';

import 'helpers/models_source.dart';
import 'helpers/token_positions.dart';

/// Shared engine with all models and the pron aligner loaded; created even
/// without models so that the model-independent tests can run.
late final Mecari mecari;

/// `surface|text=pron/isTrivial/isForeign,...` (or `null`) per token: the
/// furigana of every token in a comparable form.
List<String> _furiganaSummary(MecariAnalysis analysis) => [
  for (final token in analysis.tokens)
    '${token.surface}|${token.furigana?.map((s) => '${s.text}=${s.pronunciation}/${s.isTrivial}/${s.isForeignScript}').join(',')}',
];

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

  final modelNotLoaded = isA<MecariException>()
      .having((e) => e.code, 'code', greaterThan(0))
      .having((e) => e.message, 'message', contains('Model is not loaded'));

  group('model-independent', () {
    test('MecariModel ids, file names, urls, and pitch-accent models', () {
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
      expect(modelsReleaseTag, 'models-20261217');
      expect(
        MecariModel.readings.url,
        Uri.parse(
          'https://github.com/google/mecari/releases/download/'
          'models-20261217/mecari_readings.bin.xz',
        ),
      );
      expect(
        pronAlignerUrl,
        Uri.parse(
          'https://github.com/google/mecari/releases/download/'
          'models-20261217/mecari_pron_aligner.bin',
        ),
      );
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
      expect(mecari.upstreamRevision, startsWith('00416d6d'));
    });

    test('analyze without a loaded model throws MecariException', () async {
      final fresh = await Mecari.create(moduleUrl: moduleUrl);
      addTearDown(fresh.dispose);
      await expectLater(
        fresh.analyze('東京', model: MecariModel.readings),
        throwsA(modelNotLoaded),
      );
    });

    test('calls on a disposed Mecari throw StateError', () async {
      final fresh = await Mecari.create(moduleUrl: moduleUrl);
      fresh.dispose();
      const disposed = 'Mecari has been disposed';
      final isDisposed = isA<StateError>().having(
        (e) => e.message,
        'message',
        disposed,
      );
      await expectLater(
        fresh.analyze('東京', model: MecariModel.readings),
        throwsA(isDisposed),
      );
      await expectLater(
        fresh.loadModel(MecariModel.readings, Uint8List(0)),
        throwsA(isDisposed),
      );
      await expectLater(
        fresh.unloadModel(MecariModel.readings),
        throwsA(isDisposed),
      );
      expect(() => fresh.toKatakana('しぇいく'), throwsA(isDisposed));
      expect(() => fresh.hasModel(MecariModel.readings), throwsA(isDisposed));
      fresh.dispose(); // Idempotent.
    });
  });

  group('with models', () {
    test('readings: token surfaces reconstruct the input', () async {
      final a = await mecari.analyze('東京へ行く', model: MecariModel.readings);
      expect(a.text, '東京へ行く');
      expect(a.tokens.map((t) => t.surface).join(), '東京へ行く');
      expect(a.normalizedText, '東京へ行く');
      expect(a.hasNormalizationChanges, isFalse);
      expect(a.trailingWhitespace, '');
      expectTokenPositions(a);
      // Without furigana: true no token carries furigana.
      expect(a.tokens.every((t) => t.furigana == null), isTrue);
    }, skip: modelsSkip);

    test(
      'foreign-script readings are marked per part and convert to katakana',
      () async {
        final a = await mecari.analyze(
          '新しいiPhoneを使う',
          model: MecariModel.readings,
        );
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

    test('readings: 東京 reads とうきょう and particle へ stays へ', () async {
      final a = await mecari.analyze('東京へ行く', model: MecariModel.readings);
      expect(a.tokens.first.surface, '東京');
      expect(a.tokens.first.pronunciation, 'とうきょう');
      final particle = a.tokens.firstWhere((t) => t.surface == 'へ');
      expect(particle.pronunciation, 'へ');
    }, skip: modelsSkip);

    test('prons: 東京 reads とーきょー and particle へ reads え', () async {
      final a = await mecari.analyze('東京へ行く', model: MecariModel.prons);
      expect(a.tokens.first.pronunciation, 'とーきょー');
      final particle = a.tokens.firstWhere((t) => t.surface == 'へ');
      expect(particle.pronunciation, 'え');
    }, skip: modelsSkip);

    test('readingsPitch: pitch accent and phrase starts', () async {
      final a = await mecari.analyze(
        '３月１日は日曜日で祝日晴れの日でした',
        model: MecariModel.readingsPitch,
      );
      expect(a.hasPitchAccent, isTrue);
      expect(
        a.tokens.expand((t) => t.pronParts).any((p) => p.phraseStart),
        isTrue,
      );
    }, skip: modelsSkip);

    test('normalization keeps original and normalized surfaces', () async {
      final a = await mecari.analyze(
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

    test('loadModel, loadPronAligner(File), and analyze', () async {
      final fresh = await Mecari.create(moduleUrl: moduleUrl);
      addTearDown(fresh.dispose);
      await fresh.loadModel(
        MecariModel.readings,
        await modelBytes('mecari_readings.bin.xz'),
      );
      await fresh.loadModel(
        MecariModel.prons,
        await modelBytes('mecari_prons.bin.xz'),
      );
      if (canLoadFromFile) {
        await fresh.loadPronAlignerFile('$modelsLocation/$pronAlignerFileName');
      } else {
        // No file system in the browser: the *File variants throw.
        await expectLater(
          fresh.loadModelFile(MecariModel.readings, 'mecari_readings.bin.xz'),
          throwsUnsupportedError,
        );
        await expectLater(
          fresh.loadPronAlignerFile(pronAlignerFileName),
          throwsUnsupportedError,
        );
        await fresh.loadPronAligner(await modelBytes(pronAlignerFileName));
      }
      expect(fresh.hasModel(MecariModel.readings), isTrue);
      expect(fresh.hasModel(MecariModel.prons), isTrue);
      expect(fresh.hasPronAligner, isTrue);
      final a = await fresh.analyze('東京へ行く', model: MecariModel.prons);
      expect(a.tokens.first.pronunciation, 'とーきょー');
    }, skip: modelsSkip);

    test(
      'loadModelFile loads a file; failures throw MecariException',
      () async {
        final fresh = await Mecari.create(moduleUrl: moduleUrl);
        addTearDown(fresh.dispose);
        if (canLoadFromFile) {
          await fresh.loadModelFile(
            MecariModel.readings,
            '$modelsLocation/${MecariModel.readings.fileName}',
          );
          final a = await fresh.analyze('東京へ', model: MecariModel.readings);
          expect(a.tokens.first.pronunciation, 'とうきょう');
          expect(
            a.tokens.firstWhere((t) => t.surface == 'へ').pronunciation,
            'へ',
          );
          await expectLater(
            fresh.loadModelFile(
              MecariModel.readings,
              '/nonexistent/${MecariModel.readings.fileName}',
            ),
            throwsA(
              isA<MecariException>().having(
                (e) => e.code,
                'code',
                greaterThan(0),
              ),
            ),
          );
        } else {
          await expectLater(
            fresh.loadModelFile(MecariModel.readings, 'mecari_readings'),
            throwsUnsupportedError,
          );
        }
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
      await fromBin.loadModelFile(MecariModel.readings, binPath);
      await fromXz.loadModelFile(
        MecariModel.readings,
        '$modelsLocation/${MecariModel.readings.fileName}',
      );
      final a = await fromBin.analyze('東京へ行く', model: MecariModel.readings);
      final b = await fromXz.analyze('東京へ行く', model: MecariModel.readings);
      expect(
        [for (final t in a.tokens) t.pronunciation],
        [for (final t in b.tokens) t.pronunciation],
      );
      expect(a.normalizedText, b.normalizedText);
      expect(a.tokens.first.pronunciation, 'とうきょう');
    }, skip: modelsSkip);
  });

  group('furigana', () {
    test('furigana: true aligns every token (golden)', () async {
      final a = await mecari.analyze(
        '東京へ行く。\n２０人😀',
        model: MecariModel.readings,
        furigana: true,
      );
      expectTokenPositions(a);
      // Same output the removed alignAllTokens produced for this input.
      expect(_furiganaSummary(a), [
        '東京|東=とう/false/false,京=きょう/false/false',
        'へ|へ=へ/true/false',
        '行く|行=い/false/false,く=く/true/false',
        '。|null',
        '２０|２０=にじゅう/false/false',
        '人|人=にん/false/false',
        '😀|😀=にっこりわらう/false/false',
      ]);
      final b = await mecari.analyze(
        '新しいiPhoneを使う',
        model: MecariModel.readings,
        furigana: true,
      );
      expect(_furiganaSummary(b), [
        '新しい|新=あたら/false/false,し=し/true/false,い=い/true/false',
        'iPhone|iPhone=あいふぉん/false/true',
        'を|を=を/true/false',
        '使う|使=つか/false/false,う=う/true/false',
      ]);
    }, skip: modelsSkip);

    test('furigana: true without the pron aligner throws StateError', () async {
      final fresh = await Mecari.create(moduleUrl: moduleUrl);
      addTearDown(fresh.dispose);
      await loadModelFromSource(fresh, MecariModel.readings);
      await expectLater(
        fresh.analyze('東京', model: MecariModel.readings, furigana: true),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'Pron aligner is not loaded',
          ),
        ),
      );
      // The failure does not break later calls.
      final a = await fresh.analyze('東京', model: MecariModel.readings);
      expect(a.tokens.first.pronunciation, 'とうきょう');
    }, skip: modelsSkip);
  });

  group('serial queue', () {
    test('load, analyze, unload, and reload run in call order', () async {
      final fresh = await Mecari.create(moduleUrl: moduleUrl);
      addTearDown(fresh.dispose);
      final bytes = await modelBytes(MecariModel.readings.fileName);
      // Nothing is awaited between the calls: each must see the effects of
      // the previous ones.
      final List<Future<Object?>> results = [
        fresh.analyze('東京', model: MecariModel.readings), // not loaded yet
        fresh.loadModel(MecariModel.readings, bytes),
        fresh.analyze('東京へ', model: MecariModel.readings),
        fresh.analyze('東京へ行く', model: MecariModel.readings),
        fresh.unloadModel(MecariModel.readings),
        fresh.analyze('東京', model: MecariModel.readings), // unloaded again
        fresh.loadModel(MecariModel.readings, bytes),
        fresh.analyze('東京へ行く', model: MecariModel.readings),
      ];
      await expectLater(results[0], throwsA(modelNotLoaded));
      await results[1];
      expect((await results[2] as MecariAnalysis).tokens.length, 2);
      expect((await results[3] as MecariAnalysis).tokens.length, 3);
      expect(await results[4], isTrue);
      await expectLater(results[5], throwsA(modelNotLoaded));
      await results[6];
      final last = await results[7] as MecariAnalysis;
      expect(last.tokens.first.pronunciation, 'とうきょう');
      expect(fresh.hasModel(MecariModel.readings), isTrue);
    }, skip: modelsSkip);

    test(
      'dispose finishes queued work first, then rejects new calls',
      () async {
        final fresh = await Mecari.create(moduleUrl: moduleUrl);
        await fresh.loadModel(
          MecariModel.readings,
          await modelBytes(MecariModel.readings.fileName),
        );
        final pending = fresh.analyze(
          List.filled(100, '東京へ行く').join(),
          model: MecariModel.readings,
        );
        fresh.dispose();
        fresh.dispose(); // Harmless.
        expect(() => fresh.hasModel(MecariModel.readings), throwsStateError);
        await expectLater(
          fresh.analyze('東京', model: MecariModel.readings),
          throwsStateError,
        );
        final a = await pending;
        expect(a.tokens.length, 300);
      },
      skip: modelsSkip,
    );
  });

  group('model unloading', () {
    test(
      'unload unloads once, analyze fails without the model, reload restores',
      () async {
        final fresh = await Mecari.create(moduleUrl: moduleUrl);
        addTearDown(fresh.dispose);
        final bytes = await modelBytes(MecariModel.readings.fileName);
        await fresh.loadModel(MecariModel.readings, bytes);
        expect(fresh.hasModel(MecariModel.readings), isTrue);
        expect(await fresh.unloadModel(MecariModel.readings), isTrue);
        expect(fresh.hasModel(MecariModel.readings), isFalse);
        // A repeat unload reports that nothing was unloaded.
        expect(await fresh.unloadModel(MecariModel.readings), isFalse);

        // Analyzing without the model fails like before the first load.
        await expectLater(
          fresh.analyze('東京へ行く', model: MecariModel.readings),
          throwsA(modelNotLoaded),
        );

        // Reloading the model restores the golden readings.
        await fresh.loadModel(MecariModel.readings, bytes);
        expect(fresh.hasModel(MecariModel.readings), isTrue);
        final a = await fresh.analyze('東京へ行く', model: MecariModel.readings);
        expect(a.tokens.first.pronunciation, 'とうきょう');
        expect(a.tokens.firstWhere((t) => t.surface == 'へ').pronunciation, 'へ');
      },
      skip: modelsSkip,
    );

    test(
      'unloadModel returns false for a model that was never loaded',
      () async {
        final fresh = await Mecari.create(moduleUrl: moduleUrl);
        addTearDown(fresh.dispose);
        expect(await fresh.unloadModel(MecariModel.tenji), isFalse);
      },
    );
  });
}
