import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:mecari_for_dart/mecari_for_dart.dart';

@JS('fetch')
external JSPromise<_Response> _fetch(JSString url);

extension type _Response._(JSObject _) implements JSObject {
  external bool get ok;
  external int get status;
  external JSPromise<JSArrayBuffer> arrayBuffer();
}

Future<void> loadMecariModel(Mecari mecari, MecariModel model) async {
  final Uint8List bytes;
  if (model == MecariModel.readingsPitch) {
    final data = await rootBundle.load('assets/models/${model.id}.bin');
    bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  } else {
    final response = await _fetch('models/${model.id}.bin'.toJS).toDart;
    if (!response.ok) {
      throw StateError(
        'Model download failed with HTTP ${response.status} for ${model.id}',
      );
    }
    bytes = (await response.arrayBuffer().toDart).toDart.asUint8List();
  }
  await mecari.loadModelAsync(model, bytes);
}
