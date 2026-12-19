/// Internal backend seam of `package:mecari_for_dart`: the [MecariBackend]
/// interface plus `createMecariBackend`, conditionally exported from the
/// `dart:ffi` (native) or web implementation. Not part of the public API.
library;

export 'backend_stub.dart' show MecariBackend;
export 'backend_stub.dart'
    if (dart.library.ffi) 'ffi/backend_ffi.dart'
    if (dart.library.js_interop) 'web/backend_web.dart'
    show createMecariBackend;
