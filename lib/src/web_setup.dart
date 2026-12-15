/// Core logic of `bin/setup_web.dart`, kept out of `bin/` so it can be
/// tested: installing the prebuilt web assets (`mecari_for_dart.js` +
/// `mecari_for_dart.wasm`) into a Flutter/Dart web project.
///
/// Two modes: copy from a local build directory (development, no digest
/// check) or download from the GitHub release for [packageVersion] and
/// verify the digests against [nativeHashes] (keys `web-js`/`web-wasm`).
library;

import 'dart:io';

import 'package:crypto/crypto.dart';

import 'native_hashes.dart';
import 'release_info.dart';

/// Failure of a web asset setup step with a user-actionable message;
/// `bin/setup_web.dart` prints it and exits non-zero.
class WebSetupException implements Exception {
  WebSetupException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The web release assets: (file name, key in [nativeHashes]).
const List<(String, String)> webAssets = <(String, String)>[
  ('mecari_for_dart.js', 'web-js'),
  ('mecari_for_dart.wasm', 'web-wasm'),
];

/// Copies the web assets from [source] into [out], creating [out] if needed.
///
/// The `--from` mode of `bin/setup_web.dart` for local development builds
/// (for example `build/out/web` of a mecari_for_dart checkout): existence is
/// verified, digests are not.
Future<void> copyWebAssetsFromDirectory(Directory source, Directory out) async {
  for (final (name, _) in webAssets) {
    final file = _fileIn(source, name);
    if (!await file.exists()) {
      throw WebSetupException(
        '${file.path} not found; build the web assets first with '
        'native/scripts/build_web.sh at the repository root of '
        'mecari_for_dart',
      );
    }
  }
  await out.create(recursive: true);
  for (final (name, _) in webAssets) {
    await _fileIn(source, name).copy(_fileIn(out, name).path);
  }
}

/// Downloads the web assets of the release for [packageVersion] into [out]
/// and verifies their sha256 digests against [hashes].
///
/// Throws a [WebSetupException] before any download when [hashes] has no
/// `web-js`/`web-wasm` entries (no prebuilt assets published for this
/// version). A downloaded file with a wrong digest is deleted and reported.
Future<void> downloadWebAssets(
  Directory out, {
  Map<String, String> hashes = nativeHashes,
}) async {
  final missingHashKeys = [
    for (final (_, key) in webAssets)
      if (hashes[key] == null) key,
  ];
  if (missingHashKeys.isNotEmpty) {
    throw WebSetupException(
      'no prebuilt web assets for version $packageVersion '
      '(no ${missingHashKeys.join(' / ')} digest); '
      'use --from <dir> to copy them from a local build',
    );
  }
  await out.create(recursive: true);
  final client = HttpClient()
    // Respect the http(s)_proxy environment variables.
    ..findProxy = HttpClient.findProxyFromEnvironment;
  try {
    for (final (name, key) in webAssets) {
      await _downloadAsset(
        client,
        _fileIn(out, name),
        releaseAssetUrl(name),
        hashes[key]!,
      );
    }
  } finally {
    client.close();
  }
}

/// sha256 hex digest of [file].
Future<String> sha256Hex(File file) async =>
    sha256.convert(await file.readAsBytes()).toString();

/// Verifies that the sha256 hex digest of [file] is [expected]; throws a
/// [WebSetupException] naming [file] and both digests otherwise.
Future<void> verifySha256(File file, String expected) async {
  final actual = await sha256Hex(file);
  if (actual != expected) {
    throw WebSetupException(
      'sha256 mismatch for ${file.path}: expected $expected, got $actual',
    );
  }
}

Future<void> _downloadAsset(
  HttpClient client,
  File destination,
  Uri url,
  String expectedSha256,
) async {
  final request = await client.getUrl(url);
  final response = await request.close();
  if (response.statusCode != 200) {
    throw WebSetupException(
      'downloading $url failed with HTTP ${response.statusCode}',
    );
  }
  await destination.create(recursive: true);
  try {
    await response.pipe(destination.openWrite());
    await verifySha256(destination, expectedSha256);
  } catch (_) {
    // Do not leave a partial or corrupt download behind.
    if (await destination.exists()) {
      await destination.delete();
    }
    rethrow;
  }
}

/// [File] for [name] inside [dir]; `/` separators work on every platform
/// `dart:io` supports.
File _fileIn(Directory dir, String name) {
  var path = dir.path;
  if (!path.endsWith('/')) {
    path = '$path/';
  }
  return File('$path$name');
}
