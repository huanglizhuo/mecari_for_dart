import 'package:mecari_for_dart/mecari_for_dart.dart';

const _releaseBase =
    'https://github.com/google/mecari/releases/download/models-20261212/';

/// Overrides the release URL with a local test server base URL.
///
/// Custom sources may serve uncompressed test bytes and are not checked
/// against the upstream release hashes. The default source always uses the
/// pinned hashes in [modelReleaseSha256].
Uri? modelBaseUriOverride;

const modelReleaseSha256 = <MecariModel, String>{
  MecariModel.readings:
      '2f7ab8d895cc6bf65ac4885303ee4cee5c815306b47f6cbbb361aee460cbe6ca',
  MecariModel.readingsPitch:
      'dfc832f0590f326f6d24915411004bd76af33cee17eac738635e97c1dd1bbfb8',
  MecariModel.prons:
      'c013b553e07ad08162434b6b8ae463d26247989891f819c89e9ad13f37e5bad5',
  MecariModel.pronsPitch:
      '43c1a804539430e2551fcabe7b6f5ee8f5de0052d3d44602797afbee0a3f27f3',
  MecariModel.tenji:
      'f1babe0c5485d2df452e35390e4ceded6cd8b7457612b8beac3858b14745cb2e',
};

Uri modelDownloadUri(MecariModel model) {
  final base = modelBaseUriOverride ?? Uri.parse(_releaseBase);
  return base.resolve('${model.id}.bin.xz');
}
