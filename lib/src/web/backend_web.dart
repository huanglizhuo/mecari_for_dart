/// Placeholder for the web (`dart:js_interop`) backend; the real
/// implementation lands in T11.
///
/// Not part of the public API.
library;

import '../backend_stub.dart';

export '../backend_stub.dart' show MecariBackend;

/// Creates the web backend. Not implemented yet.
Future<MecariBackend> createMecariBackend({String? moduleUrl}) =>
    throw UnsupportedError('mecari_for_dart web support is not implemented');
