// Developer-only batch adapter for the existing WAV analyzer. No microphone/UI.
import 'dart:convert';
import 'dart:io';
import 'package:voice_dsp/offline_analysis.dart';

Future<void> main(List<String> args) async {
  if (args.length != 2) {
    stderr.writeln(
      'Usage: analyze_synthetic_suite.dart manifest.json NEW-output',
    );
    exitCode = 1;
    return;
  }
  try {
    final file = File(args[0]);
    final root = file.parent.resolveSymbolicLinksSync();
    final manifest =
        jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    if (manifest['synthetic_only'] != true) {
      throw const FormatException(
        'Only explicitly synthetic fixtures accepted',
      );
    }
    final output = Directory(args[1]);
    if (FileSystemEntity.typeSync(output.path) !=
        FileSystemEntityType.notFound) {
      throw FileSystemException('Output must be new', output.path);
    }
    final seen = <String>{};
    final fixtures = manifest['fixtures'] as List;
    // Validate the entire manifest before analyzing any input.
    for (final item in fixtures) {
      final entry = item as Map<String, dynamic>;
      final name = entry['name'] as String;
      if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(name) || !seen.add(name)) {
        throw const FormatException('Invalid or duplicate fixture name');
      }
      final input = File('$root/${entry['file']}').resolveSymbolicLinksSync();
      if (!input.startsWith('$root${Platform.pathSeparator}')) {
        throw const FormatException('Fixture escapes explicit input directory');
      }
    }
    output.createSync(recursive: true);
    for (final item in fixtures) {
      final entry = item as Map<String, dynamic>;
      await analyzeWave(
        inputPath: '$root/${entry['file']}',
        outputDirectory: '${output.path}/${entry['name']}',
        exportSpectrum: entry['spectrum'] == true,
      );
    }
    stdout.writeln(
      'Analyzed ${fixtures.length} synthetic files; no human data.',
    );
  } catch (error) {
    stderr.writeln('Synthetic batch failed: $error');
    exitCode = 1;
  }
}
