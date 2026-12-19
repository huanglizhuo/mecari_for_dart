import 'package:mecari_for_dart/mecari_for_dart.dart';

const _releaseBase =
    'https://github.com/google/mecari/releases/download/models-20261217/';

/// Overrides the release URL with a local test server base URL.
///
/// Custom sources may serve uncompressed test bytes and are not checked
/// against the upstream release hashes. The default source always uses the
/// pinned hashes in [modelReleaseSha256].
Uri? modelBaseUriOverride;

const modelReleaseSha256 = <MecariModel, String>{
  MecariModel.readings:
      'dfcf53d2e345eb813029be6d40d7f3a33e601a9bd61bc8c1135af101dc566eec',
  MecariModel.readingsPitch:
      '6432854b18cd850b2f3108121c892c431891884235fb7aadbbc3155e015d7234',
  MecariModel.prons:
      '4e5ae5d24769d640bc2086c637b4eb0ccbf71c240a82fa94c18567a8a5f751a9',
  MecariModel.pronsPitch:
      '661a8400f6e15a846ba435a8cb00023c32d87fa724ef3b0850cb06c93bcef3d8',
  MecariModel.tenji:
      'a592d7afd1431ddfdcb57583411e7be2819b9b7dd8c9b285f820608d74cbb1f5',
};

Uri modelDownloadUri(MecariModel model) {
  final base = modelBaseUriOverride ?? Uri.parse(_releaseBase);
  return base.resolve('${model.id}.bin.xz');
}
