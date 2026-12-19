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
      '68f997f6d8cff13d64a825565574960f82f85fdc0417e361e0357fa8a60ab75b',
  'android-x64':
      '984a9b201ce04487501e0c28c901d908867eda423010e93b9a4c01248eec1582',
  'ios-arm64':
      '8f4cc979c603ca93b45364dbef14fa5b70935df9e0638bdef5466f94759d0c32',
  'ios-sim-arm64':
      'c0b84a18b806e0c589fce4fd11df8bcb69085564ec21e9badba74b74b5d8f028',
  'ios-sim-x64':
      '1173a3d230951e3d99069b78c3953163637d10da29d992ebd6afb3f68ecf4921',
  'linux-arm64':
      '4f67635f422549f65e64ea419dfa631cb6eded8b390cf9956714da0022b5be7f',
  'linux-x64':
      '5c2ebdd2508a41fb03280a17a5b427a687092510548f08352ba72373e577f043',
  'macos-arm64':
      '6a8e41f2c81546e2132c94301cb1d75858379ebe8f2289e9cdc8d95f7926cec4',
  'macos-x64':
      'c5d311cd08768d2bfd62eb88844e7b16a50c8fba95c3dba16ca2f5305bf24fd2',
  'web-js': '1620dcffb9b7bf527ca6cecf7798747ea23c1dd4f8a3d59cd3d4519d15d19a29',
  'web-wasm':
      '85770a34b35eefde7fb894f70579d38e08206d7904b267b405ad73db1074800f',
  'windows-x64':
      '798f7d2cefa0b7ab8aa5db91a05581149586b36828b42276c393a59c5e0eafc1',
};
