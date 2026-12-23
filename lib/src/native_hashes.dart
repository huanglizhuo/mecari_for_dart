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
  'android-arm64':
      '66f7d8004f7f316087b435ce6e32efce00fd4b7d0771762426ee53e1ebfe32df',
  'android-x64':
      '075b3b36c7470adc7f5788f234f242e0aac902e399905982b821882ebc184bc2',
  'ios-arm64':
      'ce3529371220973d1a50337068d7eed19d754418d98f7f3df8d2effaa1a78858',
  'ios-sim-arm64':
      '5663da46d89aabc81831b4d2852dd8f028c35f8d350565c980ae2d15ea973362',
  'ios-sim-x64':
      'ca7156e24c88063d3d1b35439a7d388cd09423cac34a94445c87e281d948fe66',
  'linux-arm64':
      '57787993ec639922858ddc1b810fb93d465eeca43641564f99a975de8327d5c4',
  'linux-x64':
      '56e8b1238fb5615e5228f338a6966a7ba0048f34c148ca2610ec9bb4a2a0af0b',
  'macos-arm64':
      '941695328ab32528444e00a5ccd02f5b33c086be85c41d6324f247ee3bf58c84',
  'macos-x64':
      '4cbe588bee2fd13f3073ed0b6271810ad4fa5b848e10535ee07d4e6a24d0f9a2',
  'web-js': 'a8ed1da47e8f4cdefafebe039a07f1793a54e3c9c2bc8d824880ceb522c08402',
  'web-wasm':
      '91fc09d875c5e23041df1462681e0513c5553b42b0aa8e016b3396f7ed3c564a',
  'windows-x64':
      '8f9d9856e31206d1eb153777a7dfe21762766b3859982c005fa0219e3c1f05ee',
};
