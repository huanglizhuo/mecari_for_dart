import 'dart:io';

import 'package:mecari_for_dart/mecari_for_dart.dart';
import 'package:test/test.dart';

/// Model directory: `MECARI_MODELS_DIR` env var, default `.cache/models`
/// (see AGENTS.md). Model-dependent tests are skipped when it is missing.
final String modelsDir =
    Platform.environment['MECARI_MODELS_DIR'] ?? '.cache/models';

final String? modelsSkip =
    Directory(modelsDir).existsSync() ? null : 'no models at $modelsDir';

/// Shared engine with all models and the pron aligner loaded; created even
/// without models so that the model-independent tests can run.
late final Mecari mecari;

void main() {
  setUpAll(() async {
    mecari = await Mecari.create();
    if (modelsSkip == null) {
      mecari.loadModelFile(
        MecariModel.readings,
        '$modelsDir/mecari_readings.bin.xz',
      );
      mecari.loadModelFile(
        MecariModel.prons,
        '$modelsDir/mecari_prons.bin.xz',
      );
      mecari.loadModelFile(
        MecariModel.readingsPitch,
        '$modelsDir/mecari_readings_pitch.bin.xz',
      );
      // Bytes API for the (uncompressed) aligner model.
      mecari.loadPronAligner(
        File('$modelsDir/$pronAlignerFileName').readAsBytesSync(),
      );
    }
  });

  group('model-independent', () {
    test('MecariModel ids, file names, and pitch-accent models', () {
      expect(MecariModel.readings.id, 'mecari_readings');
      expect(MecariModel.readings.fileName, 'mecari_readings.bin.xz');
      expect(MecariModel.readingsPitch.fileName, 'mecari_readings_pitch.bin.xz');
      expect(
        MecariModel.values.where((m) => m.hasPitchAccent),
        {MecariModel.readingsPitch, MecariModel.pronsPitch},
      );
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

    test('isSpecialPronunciation recognizes special pronunciations', () {
      expect(mecari.isSpecialPronunciation('sil-s'), isTrue);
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
      final fresh = await Mecari.create();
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
      final fresh = await Mecari.create();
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
      final changed =
          a.tokens.where((t) => t.surface != t.normalizedSurface).toList();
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
      final fresh = await Mecari.create();
      addTearDown(fresh.dispose);
      fresh.loadModel(
        MecariModel.readings,
        File('$modelsDir/mecari_readings.bin.xz').readAsBytesSync(),
      );
      fresh.loadModelById(
        'mecari_prons',
        File('$modelsDir/mecari_prons.bin.xz').readAsBytesSync(),
      );
      fresh.loadPronAlignerFile('$modelsDir/$pronAlignerFileName');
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
}
