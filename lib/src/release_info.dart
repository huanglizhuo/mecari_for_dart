/// Shared metadata about the prebuilt release assets of this package.
///
/// Used by `hook/build.dart` (native libraries), `bin/setup_web.dart` (web
/// assets), and `tool/update_native_hashes.dart` (`gh release download`) so
/// the release repository and version are defined exactly once.
library;

/// GitHub repository that hosts the prebuilt release assets.
const String releaseRepo = 'huanglizhuo/mecari_for_dart';

/// Package version, kept in sync with `pubspec.yaml` by the release flow
/// (T14, see docs/tasks/T14.md).
const String packageVersion = '0.1.0-dev.6';

/// URL of the release asset [assetFileName] on the GitHub release for
/// [packageVersion].
Uri releaseAssetUrl(String assetFileName) => Uri.parse(
  'https://github.com/$releaseRepo/releases/download/'
  'v$packageVersion/$assetFileName',
);
