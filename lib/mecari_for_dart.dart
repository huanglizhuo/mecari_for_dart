/// Japanese reading and pronunciation (with pitch accent) for Dart and
/// Flutter, backed by native builds of google/mecari
/// (https://github.com/google/mecari).
///
/// ```dart
/// final mecari = await Mecari.create();
/// mecari.loadModelFile(MecariModel.readings, 'mecari_readings.bin.xz');
/// final analysis = mecari.analyze('東京へ行く', model: MecariModel.readings);
/// print(analysis.tokens.first.pronunciation); // とうきょう
/// ```
///
/// Calls are synchronous; see [Mecari] for threading guidance. Native
/// errors are thrown as [MecariException].
library;

export 'src/mecari_base.dart' show Mecari, MecariAnalysis;
export 'src/types.dart';
