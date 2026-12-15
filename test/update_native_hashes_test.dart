@TestOn('vm')
library;

import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:mecari_for_dart/src/native_hashes.dart';
import 'package:test/test.dart';

import '../tool/update_native_hashes.dart';

void main() {
  test('computeHashesFromAssets maps release asset names to hash keys', () {
    final dir = assetsDir({
      'libmecari_for_dart-macos-arm64.dylib': 'dylib-content',
      'libmecari_for_dart-android-arm64.so': 'so-content',
      'mecari_for_dart.js': 'js-content',
      'mecari_for_dart.wasm': 'wasm-content',
      'SHA256SUMS': 'digests of the files above',
    });

    final hashes = computeHashesFromAssets(dir);

    expect(
      hashes.keys,
      unorderedEquals(['macos-arm64', 'android-arm64', 'web-js', 'web-wasm']),
    );
    expect(
      hashes['macos-arm64'],
      sha256.convert('dylib-content'.codeUnits).toString(),
    );
    expect(hashes['web-js'], sha256.convert('js-content'.codeUnits).toString());
    expect(
      hashes['web-wasm'],
      sha256.convert('wasm-content'.codeUnits).toString(),
    );
  });

  test('computeHashesFromAssets rejects files that are not release assets', () {
    expect(
      () => computeHashesFromAssets(
        assetsDir({'extra-asset.zip': 'not a release asset'}),
      ),
      throwsA(
        isA<UpdateHashesException>().having(
          (e) => e.message,
          'message',
          contains('unexpected release asset: extra-asset.zip'),
        ),
      ),
    );
  });

  test('computeHashesFromAssets rejects a wrong extension for a target', () {
    expect(
      () => computeHashesFromAssets(
        assetsDir({'libmecari_for_dart-linux-x64.dylib': 'wrong ext'}),
      ),
      throwsA(isA<UpdateHashesException>()),
    );
  });

  test('generateNativeHashesSource is deterministic and sorts keys', () {
    final a = generateNativeHashesSource(const <String, String>{
      'web-js': 'js-digest',
      'macos-arm64': 'dylib-digest',
      'web-wasm': 'wasm-digest',
    });
    final b = generateNativeHashesSource(const <String, String>{
      'macos-arm64': 'dylib-digest',
      'web-wasm': 'wasm-digest',
      'web-js': 'js-digest',
    });

    expect(a, b);
    final lines = a.split('\n');
    void expectEntry(String line) => expect(lines, contains(line));
    expectEntry("  'macos-arm64': 'dylib-digest',");
    expectEntry("  'web-js': 'js-digest',");
    expectEntry("  'web-wasm': 'wasm-digest',");
    expect(
      lines.indexOf("  'macos-arm64': 'dylib-digest',") <
          lines.indexOf("  'web-js': 'js-digest',"),
      isTrue,
    );
  });

  test(
    'lib/src/native_hashes.dart is the generator output for its own map',
    () {
      expect(
        File('lib/src/native_hashes.dart').readAsStringSync(),
        generateNativeHashesSource(nativeHashes),
      );
    },
  );
}

/// Creates a temporary directory holding [files] (name → content).
Directory assetsDir(Map<String, String> files) {
  final dir = Directory.systemTemp.createTempSync('update_hashes_test');
  addTearDown(() => dir.deleteSync(recursive: true));
  for (final entry in files.entries) {
    File('${dir.path}/${entry.key}').writeAsStringSync(entry.value);
  }
  return dir;
}
