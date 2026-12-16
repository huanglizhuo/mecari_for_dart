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
      '097350b2bffca04f26f4c4609a1455cc3e42c319afab14123ec5c5c133ef1b4a',
  'android-x64':
      '8d39d9b092ffe466015fecd6172801af4ea3cda51163df90ca241c30f638d87d',
  'ios-arm64':
      '166c9d4c8f187d170ecdb4163ba6e5e5cdb50b9ae0e849d4f758402d9cddb9a8',
  'ios-sim-arm64':
      'aea419b86de775717c62287ec02de23d8420bf1d0f71afb5e515fd0b01f1ecfb',
  'ios-sim-x64':
      '8f80165d7260d12fe68eb04dbf12b46a55c6059903a59f97d3e6dff3741911fd',
  'linux-arm64':
      '4fa92365754d02b4cf43d3a44550df774d72f0b3d45b994b43597711bcfb8ff2',
  'linux-x64':
      '49b9cf231f1b87d6b0f8e7a557b1e990afa1aaa5eae213a85be43d361b20a181',
  'macos-arm64':
      '96b00097b7b2547492f7039a4eb9b244ae4b30413157756dfbf5dc1d82847a23',
  'macos-x64':
      '042e8d38190d7a9594f9ccc392a7abe099f1bff6a968cfd1bf477e125f386680',
  'web-js': '3600e7b93bb487e2b11d640ed3e3b4c237147fbec992471a73eb20fd7a1e6824',
  'web-wasm':
      'b9de2e5cc81aead88e9442e0caf03a904da77e205572c83dabd3fe1430b26819',
  'windows-x64':
      '28b4e3f3bc67744556fa72e7b5e32a0fa332e297da0508a949b0c7adc4a7d97f',
};
