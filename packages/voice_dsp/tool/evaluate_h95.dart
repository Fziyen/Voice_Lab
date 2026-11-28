// Compares the native formant estimates with the hand-checked measurements
// of the Hillenbrand et al. (1995) vowel corpus.
//
// The corpus is NOT part of this repository. Download it yourself (see
// docs/FORMANT_VALIDATION.md), extract men/women/kids WAVs plus vowdata.dat
// and timedata.dat into one folder, then run from packages/voice_dsp:
//
//   dart run tool/evaluate_h95.dart --data <folder> --output <report.json>
//
// For each recording the estimate is the median of every available native
// F1/F2/F3 whose LPC window centre lies within ±[window] ms of the judges'
// mean steady-state time. Missing estimates count against coverage and are
// never filled in. Reference zeros ("not measurable") are skipped.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:args/args.dart';
import 'package:voice_dsp/offline_analysis.dart';
import 'package:voice_dsp/voice_dsp.dart';

class _Reference {
  _Reference(this.f0, this.formants);
  final double f0;
  final List<double> formants; // F1..F3, 0 = not measurable
}

Map<String, _Reference> _readVowData(File file) {
  final out = <String, _Reference>{};
  for (final line in file.readAsLinesSync()) {
    final cells = line.trim().split(RegExp(r'\s+'));
    if (cells.length < 7 ||
        !RegExp(r'^[mwbg]\d\d[a-z]{2}$').hasMatch(cells[0])) {
      continue;
    }
    final v = cells.skip(1).map(double.parse).toList();
    out[cells[0]] = _Reference(v[1], [v[2], v[3], v[4]]);
  }
  return out;
}

Map<String, double> _readSteadyTimesMs(File file) {
  final out = <String, double>{};
  for (final line in file.readAsLinesSync()) {
    final cells = line.trim().split(RegExp(r'\s+'));
    if (cells.length < 5 ||
        !RegExp(r'^[mwbg]\d\d[a-z]{2}$').hasMatch(cells[0])) {
      continue;
    }
    final c1 = double.tryParse(cells[3]), c2 = double.tryParse(cells[4]);
    if (c1 == null || c2 == null) continue;
    out[cells[0]] = (c1 + c2) / 2;
  }
  return out;
}

double _median(List<double> v) {
  final s = [...v]..sort();
  final n = s.length;
  return n.isOdd ? s[n ~/ 2] : (s[n ~/ 2 - 1] + s[n ~/ 2]) / 2;
}

String _group(String name) => switch (name[0]) {
  'm' => 'men',
  'w' => 'women',
  _ => 'children',
};

Future<void> main(List<String> arguments) async {
  final parser = ArgParser()
    ..addOption(
      'data',
      help: 'Folder with WAVs (any depth), vowdata.dat, timedata.dat',
    )
    ..addOption('output', help: 'JSON report path (overwritten).')
    ..addOption('window-ms', defaultsTo: '30')
    ..addOption('ceiling', defaultsTo: '5000')
    ..addOption('lpc-order', defaultsTo: '0')
    ..addOption('label', defaultsTo: 'native');
  final o = parser.parse(arguments);
  final data = Directory(o['data'] as String);
  final window = double.parse(o['window-ms'] as String) * 1000;
  final ceiling = double.parse(o['ceiling'] as String);
  final order = int.parse(o['lpc-order'] as String);
  final refs = _readVowData(File('${data.path}/vowdata.dat'));
  final steady = _readSteadyTimesMs(File('${data.path}/timedata.dat'));
  final wavs =
      data
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.wav'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  // group -> formant index -> list of (estimate, reference)
  final pairs = <String, List<List<(double, double)>>>{};
  final eligible =
      <String, List<int>>{}; // group -> [tokens, measurable F1..F3]
  final rows = <Map<String, Object?>>[];
  final f0s = <String, List<double>>{};
  final statusCounts = <String, Map<String, int>>{};
  for (final file in wavs) {
    final name = file.uri.pathSegments.last.replaceAll('.wav', '');
    final ref = refs[name], centreMs = steady[name];
    if (ref == null || centreMs == null) continue;
    final group = _group(name);
    final wav = PcmWaveReader.open(file.path);
    final dsp = NativeDsp(
      wav.sampleRate,
      formantCeiling: ceiling,
      lpcOrder: order,
    );
    final found = [<double>[], <double>[], <double>[]];
    int? lpcOffset;
    while (wav.framesRead < wav.frameCount) {
      final mono = wav.readMono(min(8192, wav.sampleRate ~/ 100));
      final frame = dsp.process(
        mono,
        wav.framesRead * 1000000 ~/ wav.sampleRate,
      );
      if (frame == null) continue;
      lpcOffset ??= dsp.diagnostics!.timestampUs - frame.timestampUs;
      final t = frame.timestampUs + lpcOffset;
      if ((t - centreMs * 1000).abs() > window) continue;
      final status = dsp.diagnostics!.status;
      final reasons = statusCounts[group] ??= {};
      final key = status == 1
          ? (frame.f0 == null
                ? (frame.flags & 4 != 0
                      ? 'gate:clipped'
                      : frame.flags & 1 != 0
                      ? 'gate:silence'
                      : 'gate:unvoiced/unstable')
                : frame.periodicity <= .9
                ? 'gate:periodicity<=0.9'
                : 'gate:warming or not voice-like')
          : const {
              2: 'low energy',
              3: 'unstable LPC',
              4: 'residual out of range',
              5: 'no plausible triple',
              6: 'ready',
            }[status]!;
      reasons[key] = (reasons[key] ?? 0) + 1;
      final f = frame.formants;
      if (f == null) continue;
      for (var i = 0; i < 3; i++) {
        found[i].add(f[i]);
      }
    }
    dsp.dispose();
    wav.close();
    (f0s[group] ??= []).add(ref.f0);
    final count = eligible[group] ??= [0, 0, 0, 0];
    count[0]++;
    final estimate = <double?>[];
    for (var i = 0; i < 3; i++) {
      final r = ref.formants[i];
      final e = found[i].isEmpty ? null : _median(found[i]);
      estimate.add(e);
      if (r <= 0) continue;
      count[i + 1]++;
      final list = (pairs[group] ??= [[], [], []])[i];
      if (e != null) list.add((e, r));
    }
    rows.add({
      'file': name,
      'f0_ref': ref.f0,
      'ref': ref.formants,
      'est': estimate,
      'frames': found[0].length,
    });
  }

  final summary = <String, Object?>{};
  for (final group in ['men', 'women', 'children']) {
    final count = eligible[group];
    if (count == null) continue;
    final g = <String, Object?>{
      'tokens': count[0],
      'median_reference_f0_hz': _median(f0s[group]!).round(),
    };
    for (var i = 0; i < 3; i++) {
      final list = pairs[group]?[i] ?? [];
      final abs = [for (final (e, r) in list) (e - r).abs()];
      final rel = [for (final (e, r) in list) (e - r).abs() / r];
      g['F${i + 1}'] = {
        'measurable': count[i + 1],
        'coverage_pct': count[i + 1] == 0
            ? null
            : (100 * list.length / count[i + 1]).toStringAsFixed(1),
        'median_abs_error_hz': abs.isEmpty ? null : _median(abs).round(),
        'median_rel_error_pct': rel.isEmpty
            ? null
            : (100 * _median(rel)).toStringAsFixed(1),
        'within_10pct_of_estimates_pct': rel.isEmpty
            ? null
            : (100 * rel.where((x) => x <= .10).length / rel.length)
                  .toStringAsFixed(1),
        'within_10pct_of_measurable_pct': count[i + 1] == 0
            ? null
            : (100 * rel.where((x) => x <= .10).length / count[i + 1])
                  .toStringAsFixed(1),
      };
    }
    summary[group] = g;
  }
  final report = {
    'label': o['label'],
    'engine': dspEngineVersion,
    'corpus': 'Hillenbrand et al. (1995), hand-checked steady-state F1-F3',
    'window_ms': window / 1000,
    'ceiling_hz': ceiling,
    'lpc_order': order,
    'summary': summary,
    'frame_status_in_window': statusCounts,
    'tokens': rows,
  };
  File(o['output'] as String)
    ..createSync(recursive: true)
    ..writeAsStringSync(const JsonEncoder.withIndent('  ').convert(report));
  stdout.writeln(const JsonEncoder.withIndent('  ').convert(summary));
  stdout.writeln(const JsonEncoder.withIndent('  ').convert(statusCounts));
}
