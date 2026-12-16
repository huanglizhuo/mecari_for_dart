import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:mecari_for_dart/src/release_info.dart';

/// Failure of a hash update step with a user-actionable message; [main]
/// prints it and exits non-zero.
class UpdateHashesException implements Exception {
  UpdateHashesException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Native targets and the library extension of each release asset. Keep in
/// sync with tool/package_release.sh and the artifact layout in AGENTS.md.
const Map<String, String> _targetExtensions = <String, String>{
  'macos-arm64': 'dylib',
  'macos-x64': 'dylib',
  'ios-arm64': 'dylib',
  'ios-sim-arm64': 'dylib',
  'ios-sim-x64': 'dylib',
  'android-arm64': 'so',
  'android-x64': 'so',
  'linux-x64': 'so',
  'linux-arm64': 'so',
  'windows-x64': 'dll',
};

/// Rewrites `lib/src/native_hashes.dart` with the sha256 digests of the
/// prebuilt release assets. Run from the repository root.
///
/// ```sh
/// dart run tool/update_native_hashes.dart --dir <assets_dir>
/// dart run tool/update_native_hashes.dart --release v<version>
/// ```
///
/// `--dir` computes the digests from a local directory — the output of
/// `tool/package_release.sh`. `--release` downloads the assets of the given
/// GitHub release tag with `gh release download` into a temporary directory
/// first, because the release is the authoritative source, and verifies
/// that the tag matches the package version in `pubspec.yaml`.
Future<void> main(List<String> args) async {
  String? dir;
  String? releaseTag;
  var index = 0;
  while (index < args.length) {
    final arg = args[index];
    if (arg == '--dir' || arg == '--release') {
      if (index + 1 >= args.length) {
        _usageError('$arg requires a value');
      }
      final value = args[index + 1];
      if (arg == '--dir') {
        dir = value;
      } else {
        releaseTag = value;
      }
      index += 2;
    } else {
      _usageError('unknown option: $arg');
    }
  }
  if ((dir == null) == (releaseTag == null)) {
    _usageError('exactly one of --dir or --release is required');
  }

  final hashesFile = File('lib/src/native_hashes.dart');
  if (!hashesFile.existsSync()) {
    _usageError(
      'lib/src/native_hashes.dart not found; run this from the '
      'repository root of mecari_for_dart',
    );
  }

  Map<String, String> hashes;
  try {
    if (releaseTag != null) {
      final packageVersion = _versionFromPubspec();
      if (packageVersion == null) {
        _usageError('no version: line found in pubspec.yaml');
      }
      if (!releaseTag.startsWith('v') ||
          releaseTag.substring(1) != packageVersion) {
        _usageError(
          'release tag $releaseTag does not match the package '
          'version $packageVersion',
        );
      }
      final temp = await Directory.systemTemp.createTemp('mecari_hashes_');
      try {
        hashes = await _downloadReleaseAssets(releaseTag, temp);
      } finally {
        await temp.delete(recursive: true);
      }
    } else {
      hashes = computeHashesFromAssets(Directory(dir!));
    }
    if (hashes.isEmpty) {
      _usageError('no recognized release assets in ${releaseTag ?? dir}');
    }
    await hashesFile.writeAsString(generateNativeHashesSource(hashes));
  } on UpdateHashesException catch (e) {
    stderr.writeln('error: $e');
    exit(1);
  } on IOException catch (e) {
    stderr.writeln('error: $e');
    exit(1);
  }
  final keys = hashes.keys.toList()..sort();
  stdout.writeln(
    'wrote ${hashes.length} sha256 entries to lib/src/native_hashes.dart:',
  );
  for (final key in keys) {
    stdout.writeln('  $key');
  }
}

/// Computes the `nativeHashes` entries for the release assets in
/// [assetsDir]: file names map to keys (native target names, `web-js`,
/// `web-wasm`), values are hex sha256 digests.
///
/// Recognized files: `libmecari_for_dart-<target>.<ext>` for the known
/// target/extension pairs, `mecari_for_dart.js`, and `mecari_for_dart.wasm`.
/// `SHA256SUMS` is skipped (it lists the other assets). Anything else throws
/// an [UpdateHashesException] — the directory must hold exactly the release
/// assets.
Map<String, String> computeHashesFromAssets(Directory assetsDir) {
  final hashes = <String, String>{};
  for (final entity in assetsDir.listSync()) {
    if (entity is! File) {
      throw UpdateHashesException(
        'unexpected directory in ${assetsDir.path}: ${entity.path}',
      );
    }
    final name = _baseName(entity);
    if (name == 'SHA256SUMS') {
      continue;
    }
    final key = _hashKeyForAsset(name);
    hashes[key] = sha256.convert(entity.readAsBytesSync()).toString();
  }
  return hashes;
}

/// The canonical source of `lib/src/native_hashes.dart` for [hashes]: the
/// current documentation plus the entries sorted by key. `dart format` does
/// not change the result, and the empty map reproduces the checked-in file.
String generateNativeHashesSource(Map<String, String> hashes) {
  final buffer = StringBuffer()
    ..writeln(
      '/// sha256 of prebuilt `libmecari_for_dart-<target>.<ext>` release '
      'assets.',
    )
    ..writeln('///')
    ..writeln(
      '/// Keys are target names as used by `build/out/<target>/` (for '
      'example',
    )
    ..writeln(
      "/// `macos-arm64`). Values are hex sha256 digests. Kept in sync with "
      'the',
    )
    ..writeln('/// GitHub release `v<version>` by the release script (T14).')
    ..writeln('///')
    ..writeln('/// The build hook downloads from')
    ..writeln(
      '/// `https://github.com/huanglizhuo/mecari_for_dart/releases/'
      'download/v<version>/libmecari_for_dart-<target>.<ext>`',
    )
    ..writeln(
      '/// and verifies the digest against this map. An empty map '
      'means no prebuilt',
    )
    ..writeln(
      "/// binaries are published for this version yet; set the "
      "`local_build_dir`",
    )
    ..writeln(
      '/// user-define in pubspec.yaml to use locally built libraries '
      'instead.',
    )
    ..writeln('const Map<String, String> nativeHashes = <String, String>{');
  final keys = hashes.keys.toList()..sort();
  if (keys.isEmpty) {
    buffer
      ..writeln(
        '  // Filled in by the release script once prebuilt assets '
        'exist, e.g.:',
      )
      ..writeln(
        "  // 'macos-arm64': '<hex sha256 of "
        "libmecari_for_dart-macos-arm64.dylib>',",
      );
  } else {
    for (final key in keys) {
      // Wrap exactly as `dart format` does past 80 columns.
      final line = "  '$key': '${hashes[key]}',";
      buffer.writeln(
        line.length <= 80 ? line : "  '$key':\n      '${hashes[key]}',",
      );
    }
  }
  buffer.writeln('};');
  return buffer.toString();
}

/// Downloads the assets of [tag] into [destination] with `gh release
/// download` and computes their hashes.
Future<Map<String, String>> _downloadReleaseAssets(
  String tag,
  Directory destination,
) async {
  final result = await Process.run('gh', [
    'release',
    'download',
    tag,
    '--repo',
    releaseRepo,
    '--dir',
    destination.path,
  ]);
  if (result.exitCode != 0) {
    throw UpdateHashesException(
      'gh release download $tag failed (exit ${result.exitCode}): '
      '${result.stderr}',
    );
  }
  return computeHashesFromAssets(destination);
}

/// The `version:` value of pubspec.yaml, or null when absent.
String? _versionFromPubspec() {
  for (final line in File('pubspec.yaml').readAsLinesSync()) {
    final match = RegExp(r'^version:\s*(\S+)\s*$').firstMatch(line);
    if (match != null) {
      return match[1];
    }
  }
  return null;
}

/// The `nativeHashes` key for the release asset [name], or an
/// [UpdateHashesException] for a name that is not a release asset.
String _hashKeyForAsset(String name) {
  switch (name) {
    case 'mecari_for_dart.js':
      return 'web-js';
    case 'mecari_for_dart.wasm':
      return 'web-wasm';
  }
  const prefix = 'libmecari_for_dart-';
  if (name.startsWith(prefix)) {
    final rest = name.substring(prefix.length);
    final dot = rest.lastIndexOf('.');
    if (dot > 0) {
      final target = rest.substring(0, dot);
      if (_targetExtensions[target] == rest.substring(dot + 1)) {
        return target;
      }
    }
  }
  throw UpdateHashesException('unexpected release asset: $name');
}

String _baseName(File file) {
  final segments = file.uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  return segments.isEmpty ? file.path : segments.last;
}

void _usageError(String message) {
  stderr.writeln('error: $message\n');
  stderr.writeln(
    'usage: dart run tool/update_native_hashes.dart '
    '(--dir <assets_dir> | --release v<version>)',
  );
  exit(1);
}
