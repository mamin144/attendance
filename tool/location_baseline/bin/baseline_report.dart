// Phase B measurement CLI — non-production.
//
// Reads a capture CSV, prints aggregate statistics. It never touches the
// network, Firebase, or the app, and the capture format contains no
// coordinates by design.
//
//   dart run tool/location_baseline/bin/baseline_report.dart <capture.csv>
//   dart run tool/location_baseline/bin/baseline_report.dart <capture.csv> --out report.md
//
// Exit codes: 0 success, 1 bad usage or unparsable capture, 2 empty capture.

import 'dart:io';

import '../stats.dart';

Future<void> main(List<String> args) async {
  if (args.isEmpty || args.contains('-h') || args.contains('--help')) {
    stderr.writeln(
      'usage: baseline_report.dart <capture.csv> [--out <report.md>]\n'
      '\n'
      'The capture CSV schema is documented in '
      'tool/location_baseline/README.md.\n'
      'No coordinates are accepted or printed; samples carry a signed '
      'distance to the zone boundary.',
    );
    exitCode = args.isEmpty ? 1 : 0;
    return;
  }

  final outIndex = args.indexOf('--out');
  String? outPath;
  if (outIndex != -1) {
    if (outIndex + 1 >= args.length) {
      stderr.writeln('--out requires a path');
      exitCode = 1;
      return;
    }
    outPath = args[outIndex + 1];
  }

  final inputPath = args.firstWhere(
    (a) => a != '--out' && a != outPath,
    orElse: () => '',
  );
  if (inputPath.isEmpty) {
    stderr.writeln('no capture file given');
    exitCode = 1;
    return;
  }

  final file = File(inputPath);
  if (!file.existsSync()) {
    stderr.writeln('capture file not found: $inputPath');
    exitCode = 1;
    return;
  }

  final List<Sample> samples;
  try {
    samples = parseSamples(file.readAsStringSync());
  } on FormatException catch (e) {
    stderr.writeln('cannot parse capture: ${e.message}');
    exitCode = 1;
    return;
  }

  if (samples.isEmpty) {
    stderr.writeln('capture contains no samples');
    exitCode = 2;
    return;
  }

  final report = renderMarkdown(samples);

  if (outPath != null) {
    final outFile = File(outPath);
    outFile.parent.createSync(recursive: true);
    outFile.writeAsStringSync(report);
    stdout.writeln('wrote $outPath (${samples.length} samples)');
  } else {
    stdout.write(report);
  }
}
