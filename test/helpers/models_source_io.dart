/// Native test helper: models are files under `MECARI_MODELS_DIR`
/// (default `.cache/models`); the engine loads the dynamic library bundled
/// by the build hook.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:mecari_for_dart/mecari_for_dart.dart';

/// Directory holding the model files (see `tool/download_models.sh`).
final String modelsLocation =
    Platform.environment['MECARI_MODELS_DIR'] ?? '.cache/models';

/// `null` when [modelsLocation] exists; otherwise the model-dependent
/// tests are skipped with this reason.
final String? modelsSkip = Directory(modelsLocation).existsSync()
    ? null
    : 'no models at $modelsLocation';

/// The web-only `Mecari.create` parameter; unused on native platforms.
const String? moduleUrl = null;

/// Whether `loadModelFile`/`loadPronAlignerFile` work on this platform.
const bool canLoadFromFile = true;

/// Reads [fileName] from [modelsLocation].
Future<Uint8List> modelBytes(String fileName) =>
    File('$modelsLocation/$fileName').readAsBytes();

/// Loads [model] into [mecari] from [modelsLocation] via the file API.
Future<void> loadModelFromSource(Mecari mecari, MecariModel model) async =>
    mecari.loadModelFile(model, '$modelsLocation/${model.fileName}');

/// Loads the pron aligner into [mecari] from [modelsLocation] via the file
/// API.
Future<void> loadPronAlignerFromSource(Mecari mecari) async =>
    mecari.loadPronAlignerFile('$modelsLocation/$pronAlignerFileName');
