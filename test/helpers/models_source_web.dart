/// Web test helper: models and the engine module are fetched over HTTP
/// from the `dart test` static server, which serves the package root, so
/// the page at `<server>/<secret>/test/<name>.html` reaches them via
/// `../` (see `tool/test_web.sh`).
library;

import 'dart:js_interop';
import 'dart:typed_data';

import 'package:mecari_for_dart/mecari_for_dart.dart';

/// The global `fetch` function.
@JS('fetch')
external JSPromise<_Response> _fetch(JSAny resource);

@JS()
extension type _Response._(JSObject _) implements JSObject {
  external bool get ok;
  external int get status;
  external JSPromise<JSArrayBuffer> arrayBuffer();
}

/// URL of the models directory (`.cache/models` in the package root);
/// ends with `/` so [resolve] appends file names.
final Uri modelsLocation = Uri.base.resolve('../.cache/models/');

/// The wasm engine module (`build/out/web/mecari_for_dart.js` in the
/// package root), passed to `Mecari.create`.
final String moduleUrl = Uri.base
    .resolve('../build/out/web/mecari_for_dart.js')
    .toString();

/// Models are a hard prerequisite of the browser tests (checked by
/// `tool/test_web.sh`); there is no skip reason on the web.
const String? modelsSkip = null;

/// The web backend has no file system access.
const bool canLoadFromFile = false;

/// The web has no file system and no `xz`/`lzma` in the browser, so a
/// decompressed `.bin` cannot be produced; the `.bin`-based tests skip
/// themselves when this returns `null`.
String? decompressedModelFile(MecariModel model) => null;

/// Fetches [fileName] from [modelsLocation].
Future<Uint8List> modelBytes(String fileName) async {
  final url = modelsLocation.resolve(fileName);
  final response = await _fetch(url.toString().toJS).toDart;
  if (!response.ok) {
    throw Exception('HTTP ${response.status} fetching $url');
  }
  final buffer = await response.arrayBuffer().toDart;
  return buffer.toDart.asUint8List();
}

/// Loads [model] into [mecari] (fetch + `loadModel`; the web has no file
/// API).
Future<void> loadModelFromSource(Mecari mecari, MecariModel model) async =>
    mecari.loadModel(model, await modelBytes(model.fileName));

/// Loads the pron aligner into [mecari] (fetch + `loadPronAligner`).
Future<void> loadPronAlignerFromSource(Mecari mecari) async =>
    mecari.loadPronAligner(await modelBytes(pronAlignerFileName));
