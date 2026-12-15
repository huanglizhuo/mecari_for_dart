/// Platform-conditional source of the test models (and, on the web, the
/// engine module URL) for `test/mecari_test.dart`.
///
/// - Native: model files under `MECARI_MODELS_DIR` (default `.cache/models`,
///   see `tool/download_models.sh`).
/// - Web: `dart test` serves the package root from the page at
///   `<server>/<secret>/test/<name>.html`, so the models
///   (`../.cache/models`) and the wasm engine (`../build/out/web`) are
///   fetched over HTTP.
library;

export 'models_source_io.dart'
    if (dart.library.js_interop) 'models_source_web.dart';
