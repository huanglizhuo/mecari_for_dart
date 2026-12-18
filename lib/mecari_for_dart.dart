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
/// Async variants move analysis and loading to background isolates on native
/// platforms; see [Mecari] for threading guidance. Native errors are thrown
/// as [MecariException].
library;

export 'src/mecari_base.dart' show Mecari, MecariAnalysis;
export 'src/types.dart';
