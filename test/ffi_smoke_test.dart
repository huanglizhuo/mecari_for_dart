@TestOn('vm')
library;

import 'package:ffi/ffi.dart';
import 'package:mecari_for_dart/src/ffi/bindings.g.dart' as bindings;
import 'package:test/test.dart';

void main() {
  test('mecari_api_version matches MECARI_C_API_VERSION', () {
    expect(bindings.mecari_api_version(), 2);
  });

  test('upstream revision is the pinned google/mecari sha', () {
    final revision = bindings
        .mecari_upstream_revision()
        .cast<Utf8>()
        .toDartString();
    expect(revision, startsWith('00416d6d'));
  });
}
