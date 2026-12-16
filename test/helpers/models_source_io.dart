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

/// Decompresses [model]'s `.bin.xz` from [modelsLocation] once into
/// `build/test_models/<id>.bin` and returns its path. Returns `null` when
/// the source file is missing or neither `xz` nor python3 (stdlib `lzma`)
/// is available.
String? decompressedModelFile(MecariModel model) {
  final source = File('$modelsLocation/${model.fileName}');
  if (!source.existsSync()) return null;
  final dir = Directory('build/test_models');
  final target = File('${dir.path}/${model.id}.bin');
  if (!target.existsSync()) {
    dir.createSync(recursive: true);
    final tmp = File('${target.path}.tmp');
    if (!_decompress(source.path, tmp.path)) return null;
    tmp.renameSync(target.path);
  }
  return target.path;
}

/// Decompresses [source] (`.bin.xz`) to [dest]: `xz -dc`, falling back to
/// python3's stdlib `lzma` when the `xz` CLI is not installed.
bool _decompress(String source, String dest) {
  final xz = Process.runSync('xz', ['-dc', source], stdoutEncoding: null);
  if (xz.exitCode == 0) {
    File(dest).writeAsBytesSync(xz.stdout as List<int>);
    return true;
  }
  const script =
      'import lzma,sys; open(sys.argv[2],"wb").write('
      'lzma.decompress(open(sys.argv[1],"rb").read()))';
  return Process.runSync('python3', ['-c', script, source, dest]).exitCode == 0;
}

/// Loads [model] into [mecari] from [modelsLocation] via the file API.
Future<void> loadModelFromSource(Mecari mecari, MecariModel model) async =>
    mecari.loadModelFile(model, '$modelsLocation/${model.fileName}');

/// Loads the pron aligner into [mecari] from [modelsLocation] via the file
/// API.
Future<void> loadPronAlignerFromSource(Mecari mecari) async =>
    mecari.loadPronAlignerFile('$modelsLocation/$pronAlignerFileName');
