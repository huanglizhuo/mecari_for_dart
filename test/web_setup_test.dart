@TestOn('vm')
library;

import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:mecari_for_dart/src/release_info.dart';
import 'package:mecari_for_dart/src/web_setup.dart';
import 'package:test/test.dart';

void main() {
  // --from mode: local copy with existence checks but no digest check.
  group('copyWebAssetsFromDirectory', () {
    test(
      'copies both assets into a directory that does not exist yet',
      () async {
        final root = await Directory.systemTemp.createTemp('web_setup_test');
        addTearDown(() => root.delete(recursive: true));
        final source = Directory('${root.path}/source');
        await source.create();
        await File(
          '${source.path}/mecari_for_dart.js',
        ).writeAsString('js-content');
        await File(
          '${source.path}/mecari_for_dart.wasm',
        ).writeAsString('wasm-content');
        final out = Directory('${root.path}/fresh/web');

        await copyWebAssetsFromDirectory(source, out);

        expect(
          await File('${out.path}/mecari_for_dart.js').readAsString(),
          'js-content',
        );
        expect(
          await File('${out.path}/mecari_for_dart.wasm').readAsString(),
          'wasm-content',
        );
      },
    );

    test('fails with the missing file name when an asset is absent', () async {
      final root = await Directory.systemTemp.createTemp('web_setup_test');
      addTearDown(() => root.delete(recursive: true));
      final source = Directory('${root.path}/source');
      await source.create();
      await File(
        '${source.path}/mecari_for_dart.js',
      ).writeAsString('js-content');
      final out = Directory('${root.path}/web');

      await expectLater(
        copyWebAssetsFromDirectory(source, out),
        throwsA(
          isA<WebSetupException>().having(
            (e) => e.message,
            'message',
            contains('${source.path}/mecari_for_dart.wasm not found'),
          ),
        ),
      );
      // Nothing was created before the error.
      expect(await out.exists(), isFalse);
    });
  });

  group('downloadWebAssets', () {
    test('fails clearly when the published hashes are empty', () async {
      final root = await Directory.systemTemp.createTemp('web_setup_test');
      addTearDown(() => root.delete(recursive: true));
      final out = Directory('${root.path}/web');

      await expectLater(
        downloadWebAssets(out, hashes: const <String, String>{}),
        throwsA(
          isA<WebSetupException>().having(
            (e) => e.message,
            'message',
            allOf([
              contains('no prebuilt web assets for version $packageVersion'),
              contains('--from'),
            ]),
          ),
        ),
      );
      // The error is raised before anything is written.
      expect(await out.exists(), isFalse);
    });
  });

  group('sha256 verification', () {
    test('sha256Hex computes the digest of the file bytes', () async {
      final root = await Directory.systemTemp.createTemp('web_setup_test');
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/asset');
      await file.writeAsString('content');

      expect(
        await sha256Hex(file),
        sha256.convert('content'.codeUnits).toString(),
      );
    });

    test('verifySha256 accepts a matching digest', () async {
      final root = await Directory.systemTemp.createTemp('web_setup_test');
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/asset');
      await file.writeAsString('content');

      await verifySha256(file, sha256.convert('content'.codeUnits).toString());
    });

    test('verifySha256 rejects a wrong digest naming the file', () async {
      final root = await Directory.systemTemp.createTemp('web_setup_test');
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/asset');
      await file.writeAsString('content');

      await expectLater(
        verifySha256(file, '0' * 64),
        throwsA(
          isA<WebSetupException>().having(
            (e) => e.message,
            'message',
            allOf([contains('sha256 mismatch'), contains(file.path)]),
          ),
        ),
      );
    });
  });
}
