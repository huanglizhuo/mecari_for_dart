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
      'a234e9715eecb5ef8674d085582f1ca04eee9d537213a10611715e61e1eb34e8',
  'android-x64':
      '2f3e1a43f365dd124e86223ccd15734d210061bc0c25f5a51f74f02b94699d0c',
  'ios-arm64':
      'dedd60651b95490e65018c17f9244d769c8a9654aa2ea79985432fe79294237d',
  'ios-sim-arm64':
      '2552f55201742894031f7d05c8b8ddca99f4430cc7455ca2ca6f31488ee23f78',
  'ios-sim-x64':
      '0e56bfecedc0c2060edcee3db89b51991624b749cbe172faee97304026f8d2d1',
  'linux-arm64':
      '19a992c5b438fd1b8b598d9eb18cccfb00eddd9d9c6d91fd7a1b9e72198caf49',
  'linux-x64':
      '3f578a584d27063c53f0091eee252497034022ad920070cad00a2a5d9d8604e7',
  'macos-arm64':
      '73bf431156e6c43093f9a9c105fc69872f5c71d597e371c7bb508423a2db043d',
  'macos-x64':
      'a733681c5568b9fb358e8dfc736342f9ba83efe05c607b076dbce3edfb809732',
  'web-js': '3600e7b93bb487e2b11d640ed3e3b4c237147fbec992471a73eb20fd7a1e6824',
  'web-wasm':
      'b9de2e5cc81aead88e9442e0caf03a904da77e205572c83dabd3fe1430b26819',
  'windows-x64':
      'c2fcf49d5c518113e3737d98968c8ffee75c552a3e455484f5136bcacf0e457d',
};
