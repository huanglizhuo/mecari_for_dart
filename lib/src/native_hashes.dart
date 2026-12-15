/// sha256 of prebuilt `libmecari_for_dart-<target>.<ext>` release assets.
///
/// Keys are target names as used by `build/out/<target>/` (for example
/// `macos-arm64`). Values are hex sha256 digests. Kept in sync with the
/// GitHub release `v<version>` by the release script (T14).
///
/// The build hook downloads from
/// `https://github.com/huanglizhuo/mecari_for_dart/releases/download/v<version>/libmecari_for_dart-<target>.<ext>`
/// and verifies the digest against this map. An empty map means no prebuilt
/// binaries are published for this version yet; set the `local_build_dir`
/// user-define in pubspec.yaml to use locally built libraries instead.
const Map<String, String> nativeHashes = <String, String>{
  // Filled in by the release script once prebuilt assets exist, e.g.:
  // 'macos-arm64': '<hex sha256 of libmecari_for_dart-macos-arm64.dylib>',
};
