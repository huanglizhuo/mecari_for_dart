/// Internal backend seam of `package:mecari_for_dart`: conditionally exports
/// the `dart:ffi` (native) or web implementation of the backend interface.
///
/// Not part of the public API.
library;

export 'backend_stub.dart'
    show BackendAnalysisData, decodeBackendAlignAll, decodeBackendAnalysis;
export 'backend_stub.dart'
    if (dart.library.ffi) 'ffi/backend_ffi.dart'
    if (dart.library.js_interop) 'web/backend_web.dart';
