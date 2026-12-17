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
      '04160cf58c61e880c9daceee98021a0211d2959cd7dc1dc2d5493fafbaf96dad',
  'android-x64':
      'fabfbc6d04c764bebd4bc89fd7927ca412efb7cfa901646aa534290d0d3417b4',
  'ios-arm64':
      '943fef229cd867c5b2df5b7f5e7f76bfa40823a54f1c5b847fe12258daac7a90',
  'ios-sim-arm64':
      '7ba15e831e98f43d949a245991ac77409c054247eb0b3b939d58f8adb29757eb',
  'ios-sim-x64':
      '74f4ce47ff8f33013be6a049e289157c55aedf136514858ea20092933b555607',
  'linux-arm64':
      '8f5ddd610dadfff489c1ab84f6ba54af42058bd7a7a486e9b8a88df48cc3eda7',
  'linux-x64':
      'e64be4ff957bac494cc6b647d9e0d9a1a1c1550522768acd93e07d6f635b0d22',
  'macos-arm64':
      '149f5a2ba4f7c52cb4f5a4f9755b8269cf6c130470647eb8eff1324031567eb5',
  'macos-x64':
      '0d59fda469e7e4171d92164bac8bb8e5b413778df667d7a8e0534f1214be9b99',
  'web-js': '82cbf08e41a430a73793e847cc66e538ceaf0f50382c1866ed5f9191f6f5e1aa',
  'web-wasm':
      '096d05e6bde53b4710ef5ffd663c28c51c244179fa4bc34308a0e615fb72ff25',
  'windows-x64':
      '48caf62f31b6dc37dcfe15a8fc1b3f093a3f8114eeaa77648256fa111aef3b3e',
};
