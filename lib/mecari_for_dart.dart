/// Japanese reading and pronunciation (with pitch accent) for Dart and
/// Flutter, backed by native builds of [google/mecari].
///
/// This is a development preview of the package skeleton; the full public
/// API lands in T10.
library;

import 'src/ffi/bindings.g.dart' as bindings;

/// Version of the C ABI implemented by the bundled native library.
///
/// See `MECARI_C_API_VERSION` in `native/include/mecari_c_api.h`.
int mecariApiVersion() => bindings.mecari_api_version();
