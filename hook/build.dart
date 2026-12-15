import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:crypto/crypto.dart';
import 'package:hooks/hooks.dart';
import 'package:mecari_for_dart/src/native_hashes.dart';

/// Package version, kept in sync with pubspec.yaml by the release script (T14).
const String packageVersion = '0.1.0-dev.1';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;

    final code = input.config.code;
    final targetOS = code.targetOS;
    final target = _targetName(
      targetOS,
      code.targetArchitecture,
      targetOS == OS.iOS ? code.iOS.targetSdk : null,
    );
    final libraryFileName = 'libmecari_for_dart.${_libraryExtension(targetOS)}';

    final localBuildDir = input.userDefines.path('local_build_dir');
    final Uri libraryUri;
    if (localBuildDir != null) {
      libraryUri = _resolveInDirectory(
        localBuildDir,
        '$target/$libraryFileName',
      );
      if (!await File.fromUri(libraryUri).exists()) {
        throw BuildError(
          message:
              'mecari_for_dart: local library for target "$target" not found '
              'at ${libraryUri.toFilePath()}. Build it first with '
              '${_buildScriptHint(targetOS)}, or remove the '
              'hooks.user_defines.mecari_for_dart.local_build_dir user-define '
              'in pubspec.yaml to use a prebuilt release asset.',
        );
      }
      // Invalidate the hook cache when the local library changes.
      output.dependencies.add(libraryUri);
    } else {
      libraryUri = await _downloadLibrary(
        outputDirectoryShared: input.outputDirectoryShared,
        target: target,
        targetOS: targetOS,
      );
    }

    output.assets.code.add(
      CodeAsset(
        package: input.packageName,
        name: 'src/ffi/bindings.g.dart',
        linkMode: DynamicLoadingBundled(),
        file: libraryUri,
      ),
    );
  });
}

/// Target name matching the native artifact layout in AGENTS.md:
/// `build/out/<target>/libmecari_for_dart.<ext>`.
String _targetName(OS os, Architecture architecture, IOSSdk? iOSsdk) {
  if (os == OS.iOS) {
    return switch ((architecture, iOSsdk)) {
      (Architecture.arm64, IOSSdk.iPhoneOS) => 'ios-arm64',
      (Architecture.arm64, IOSSdk.iPhoneSimulator) => 'ios-sim-arm64',
      (Architecture.x64, IOSSdk.iPhoneSimulator) => 'ios-sim-x64',
      _ => throw BuildError(
        message:
            'mecari_for_dart does not support iOS ${architecture.name} with '
            'the ${iOSsdk?.type} SDK.',
      ),
    };
  }
  return switch ((os, architecture)) {
    (OS.macOS, Architecture.arm64) => 'macos-arm64',
    (OS.macOS, Architecture.x64) => 'macos-x64',
    (OS.android, Architecture.arm64) => 'android-arm64',
    (OS.android, Architecture.x64) => 'android-x64',
    (OS.linux, Architecture.arm64) => 'linux-arm64',
    (OS.linux, Architecture.x64) => 'linux-x64',
    (OS.windows, Architecture.x64) => 'windows-x64',
    _ => throw BuildError(
      message:
          'mecari_for_dart does not support ${os.name} ${architecture.name}.',
    ),
  };
}

/// Script that builds local libraries for [os] into `build/out/<target>/`.
String _buildScriptHint(OS os) => switch (os) {
  OS.macOS || OS.iOS => 'native/scripts/build_apple.sh <target>',
  OS.android => 'native/scripts/build_android.sh <target>',
  OS.linux => 'native/scripts/build_linux.sh',
  _ => 'the native build scripts in native/scripts/',
};

String _libraryExtension(OS os) => switch (os) {
  OS.macOS || OS.iOS => 'dylib',
  OS.windows => 'dll',
  _ => 'so',
};

/// Resolves [relativePath] against [directory], keeping the directory itself
/// as a path prefix (unlike [Uri.resolve], which drops the last segment of
/// [directory] when it does not end in a slash).
Uri _resolveInDirectory(Uri directory, String relativePath) {
  final path = directory.path.endsWith('/')
      ? directory.path
      : '${directory.path}/';
  return directory.replace(path: '$path$relativePath');
}

/// Downloads the prebuilt release asset for [target] into the shared hook
/// output directory (cached across builds) and verifies its sha256 against
/// [nativeHashes].
Future<Uri> _downloadLibrary({
  required Uri outputDirectoryShared,
  required String target,
  required OS targetOS,
}) async {
  final expectedHash = nativeHashes[target];
  if (expectedHash == null) {
    throw BuildError(
      message:
          'mecari_for_dart: no prebuilt library for $target at version '
          '$packageVersion; build it locally and set local_build_dir. '
          'Hint: run ${_buildScriptHint(targetOS)} and set '
          'hooks.user_defines.mecari_for_dart.local_build_dir: build/out in '
          'pubspec.yaml.',
    );
  }

  // Named after the release asset, so the cache holds one file per target.
  final assetFileName =
      'libmecari_for_dart-$target.${_libraryExtension(targetOS)}';
  final cachedUri = outputDirectoryShared.resolve(assetFileName);
  final cached = File.fromUri(cachedUri);
  if (await cached.exists() &&
      sha256.convert(await cached.readAsBytes()).toString() == expectedHash) {
    return cachedUri;
  }

  final releaseUri = Uri.parse(
    'https://github.com/huanglizhuo/mecari_for_dart/releases/download/'
    'v$packageVersion/$assetFileName',
  );
  final client = HttpClient()
    // Respect the http(s)_proxy environment variables.
    ..findProxy = HttpClient.findProxyFromEnvironment;
  try {
    final request = await client.getUrl(releaseUri);
    final response = await request.close();
    if (response.statusCode != 200) {
      throw BuildError(
        message:
            'mecari_for_dart: downloading $releaseUri failed with HTTP '
            '${response.statusCode}.',
      );
    }
    await cached.create(recursive: true);
    await response.pipe(cached.openWrite());
  } finally {
    client.close();
  }

  final downloadHash = sha256.convert(await cached.readAsBytes()).toString();
  if (downloadHash != expectedHash) {
    await cached.delete();
    throw BuildError(
      message:
          'mecari_for_dart: downloaded $cachedUri has sha256 $downloadHash, '
          'expected $expectedHash.',
    );
  }
  return cachedUri;
}
