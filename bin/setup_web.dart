import 'dart:io';

import 'package:mecari_for_dart/src/web_setup.dart';

const String _usage = '''
Usage: dart run mecari_for_dart:setup_web [--out <dir>] [--from <dir>]

Installs the prebuilt web assets of mecari_for_dart (mecari_for_dart.js and
mecari_for_dart.wasm) into the output directory, where Mecari.create() loads
them from the page root on the web.

By default the assets of the GitHub release matching the package version are
downloaded and verified against the published sha256 digests. With --from
they are copied from a local directory (for example the build/out/web of a
mecari_for_dart checkout) with no digest check.

Options:
  --out <dir>   Output directory (default: web).
  --from <dir>  Copy the assets from this local directory instead of
                downloading them.
  -h, --help    Print this usage.''';

/// Command-line entry point; all logic lives in
/// `package:mecari_for_dart/src/web_setup.dart`.
Future<void> main(List<String> args) async {
  String? outDir;
  String? fromDir;
  var index = 0;
  while (index < args.length) {
    final arg = args[index];
    if (arg == '--out' || arg == '--from') {
      if (index + 1 >= args.length) {
        _usageError('$arg requires a value');
      }
      final value = args[index + 1];
      if (arg == '--out') {
        outDir = value;
      } else {
        fromDir = value;
      }
      index += 2;
    } else if (arg == '-h' || arg == '--help') {
      stdout.writeln(_usage);
      return;
    } else {
      _usageError('unknown option: $arg');
    }
  }

  final out = Directory(outDir ?? 'web');
  try {
    if (fromDir != null) {
      await copyWebAssetsFromDirectory(Directory(fromDir), out);
    } else {
      await downloadWebAssets(out);
    }
  } on WebSetupException catch (e) {
    stderr.writeln('error: $e');
    exit(1);
  } on FileSystemException catch (e) {
    stderr.writeln('error: $e');
    exit(1);
  }
  stdout.writeln(
    'installed mecari_for_dart.js and mecari_for_dart.wasm into ${out.path}',
  );
}

Never _usageError(String message) {
  stderr.writeln('error: $message\n');
  stderr.writeln(_usage);
  exit(1);
}
