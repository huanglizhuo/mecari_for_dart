/// Japanese reading and pronunciation (with pitch accent) for Dart and
/// Flutter, backed by native builds of google/mecari
/// (https://github.com/google/mecari).
///
/// ```dart
/// final mecari = await Mecari.create();
/// await mecari.loadModelFile(MecariModel.readings, 'mecari_readings.bin.xz');
/// final analysis = await mecari.analyze(
///   '東京へ行く',
///   model: MecariModel.readings,
/// );
/// print(analysis.tokens.first.pronunciation); // とうきょう
/// ```
///
/// Loading, unloading, and analysis return futures and run through one
/// serial queue (in the background on native platforms); see [Mecari].
/// Results are plain Dart values. Native errors are thrown as
/// [MecariException].
library;

export 'src/mecari_base.dart' show Mecari;
export 'src/types.dart';
