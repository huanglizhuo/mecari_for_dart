import 'package:ffi/ffi.dart';
import 'package:mecari_for_dart/mecari_for_dart.dart';
import 'package:mecari_for_dart/src/ffi/bindings.g.dart' as bindings;
import 'package:test/test.dart';

void main() {
  test('mecariApiVersion matches MECARI_C_API_VERSION', () {
    expect(mecariApiVersion(), 1);
  });

  test('upstream revision is the pinned google/mecari sha', () {
    final revision = bindings
        .mecari_upstream_revision()
        .cast<Utf8>()
        .toDartString();
    expect(revision, startsWith('994d38ee'));
  });
}
