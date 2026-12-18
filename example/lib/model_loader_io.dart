import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:mecari_for_dart/mecari_for_dart.dart';

import 'model_source.dart';

const _defaultModelSize = 29469600;

Future<void> loadMecariModel(Mecari mecari, MecariModel model) async {
  final directory = Directory('${Directory.systemTemp.path}/mecari_models');
  await directory.create(recursive: true);
  final isDefault = model == MecariModel.readingsPitch;
  final file = File(
    '${directory.path}/${model.id}.${isDefault ? 'bin' : 'bin.xz'}',
  );
  if (isDefault) {
    if (!await file.exists() || await file.length() != _defaultModelSize) {
      final data = await rootBundle.load('assets/models/${model.id}.bin');
      await _replaceFile(file, (temporary) async {
        final sink = temporary.openWrite();
        await sink.addStream(
          Stream.value(
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          ),
        );
        await sink.close();
      });
    }
  } else if (modelBaseUriOverride != null ||
      !await _hasReleaseHash(file, model)) {
    await _downloadModel(file, model);
  }
  await mecari.loadModelFileAsync(model, file.path);
}

Future<bool> _hasReleaseHash(File file, MecariModel model) async {
  if (!await file.exists()) return false;
  final digest = await sha256.bind(file.openRead()).first;
  return digest.toString() == modelReleaseSha256[model];
}

Future<void> _downloadModel(File file, MecariModel model) async {
  final client = HttpClient();
  try {
    final uri = modelDownloadUri(model);
    final request = await client.getUrl(uri);
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>();
      throw HttpException(
        'Model download failed with HTTP ${response.statusCode}',
        uri: uri,
      );
    }
    await _replaceFile(
      file,
      (temporary) => response.pipe(temporary.openWrite()),
      validate: (temporary) async {
        if (modelBaseUriOverride == null &&
            !await _hasReleaseHash(temporary, model)) {
          throw const FormatException(
            'Model SHA-256 does not match the release',
          );
        }
      },
    );
  } finally {
    client.close();
  }
}

Future<void> _replaceFile(
  File file,
  Future<void> Function(File temporary) write, {
  Future<void> Function(File temporary)? validate,
}) async {
  final temporary = File('${file.path}.tmp');
  if (await temporary.exists()) await temporary.delete();
  try {
    await write(temporary);
    await validate?.call(temporary);
    if (await file.exists()) await file.delete();
    await temporary.rename(file.path);
  } catch (_) {
    if (await temporary.exists()) await temporary.delete();
    rethrow;
  }
}
