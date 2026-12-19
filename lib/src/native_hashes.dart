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
      'ed05f2972ff271ab613963c0f88dce58cdc699744304ef237f8f018989c7468b',
  'android-x64':
      '7c866cb2b415b6e0806003efdedfeb065d52181fe96555b2e3a71b23570df6c3',
  'ios-arm64':
      '4d8b312ae662c1ade54625be49e70fddf7d5171004a099b7e6f55a52d1dd130e',
  'ios-sim-arm64':
      '3acaab31d93f9f78b791cf080763c0e4475c102b85d87e926da0e7d946e72b66',
  'ios-sim-x64':
      '9bb0fd977b7924b0665d1d6525e6d1e7c8efdadf9332d52f08eb698ba654c1ef',
  'linux-arm64':
      '18365cee0690f236372c7d7397e9c2612068d40ce52f437582c2248008fd838c',
  'linux-x64':
      'f894c4c624f67cb2b40fb55ec40d94c38aa7b6862cd782c74a2d6c372e6177f8',
  'macos-arm64':
      '4746ca6083122c113fa1314af6f8dcee32539bc961370c7aa804b55daadc010c',
  'macos-x64':
      '8a5d39588e951f43f6ee4507e8afcf83f610e323232802ab1c11c081d8595b01',
  'web-js': 'a8ed1da47e8f4cdefafebe039a07f1793a54e3c9c2bc8d824880ceb522c08402',
  'web-wasm':
      '0eea9a336131869b6861a4732ef2fb2fbd401ede89b711f7c2873838c617317e',
  'windows-x64':
      'b187dfe89c2ad014933e82f8d65aa30207508373f8fbd9e92867b6feb61cacd1',
};
