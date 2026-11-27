import 'dart:convert';
import 'dart:io';
import 'package:args/args.dart';
import 'package:voice_dsp/offline_analysis.dart';

Future<void> main(List<String> arguments) async {
  final parser = ArgParser()
    ..addOption('input', help: 'Explicit PCM16 RIFF/WAVE file, 1..8 channels.')
    ..addOption(
      'output',
      help: 'NEW directory for CSV and manifest; never overwritten.',
    )
    ..addOption(
      'ceiling',
      defaultsTo: '5000',
      help: 'Formant ceiling Hz (4000..8000 and <= input Nyquist).',
    )
    ..addFlag(
      'spectrum',
      negatable: false,
      help: 'Also export every STFT magnitude bin.',
    )
    ..addOption(
      'lpc-order',
      defaultsTo: '0',
      help: '0=automatic; otherwise even 6..18 coefficients.',
    )
    ..addOption(
      'lpc-window-ms',
      defaultsTo: '50',
      help: 'Centred LPC Hamming window, 20..50 ms; pitch/STFT unchanged.',
    )
    ..addFlag(
      'diagnostics',
      negatable: false,
      help: 'Export copied LPC coefficients, envelope and candidate peaks.',
    )
    ..addFlag('help', abbr: 'h', negatable: false);
  try {
    final options = parser.parse(arguments);
    if (options['help'] as bool) {
      stdout.writeln(
        'Offline Voice Lab analysis — experimental formants\n${parser.usage}',
      );
      return;
    }
    if (options.rest.isNotEmpty ||
        options['input'] == null ||
        options['output'] == null) {
      throw const FormatException(
        '--input and --output are required; no positional arguments',
      );
    }
    final ceiling = double.tryParse(options['ceiling'] as String);
    if (ceiling == null ||
        !ceiling.isFinite ||
        ceiling < 4000 ||
        ceiling > 8000) {
      throw const FormatException('Ceiling must be finite, 4000..8000 Hz');
    }
    final order = int.tryParse(options['lpc-order'] as String);
    final window = double.tryParse(options['lpc-window-ms'] as String);
    if (order == null ||
        (order != 0 && (order < 6 || order > 18 || order.isOdd)) ||
        window == null ||
        !window.isFinite ||
        window < 20 ||
        window > 50) {
      throw const FormatException(
        'LPC order: 0 or even 6..18; window: 20..50 ms',
      );
    }
    final manifest = await analyzeWave(
      inputPath: options['input'] as String,
      outputDirectory: options['output'] as String,
      formantCeiling: ceiling,
      exportSpectrum: options['spectrum'] as bool,
      exportDiagnostics: options['diagnostics'] as bool,
      lpcOrder: order,
      lpcWindowMs: window,
    );
    stdout.writeln(jsonEncode(manifest));
  } catch (error) {
    stderr.writeln('Offline analysis failed: $error');
    exitCode = 1;
  }
}
