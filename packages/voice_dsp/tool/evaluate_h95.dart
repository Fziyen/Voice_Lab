// Compares the native formant estimates with the hand-checked measurements
// of the Hillenbrand et al. (1995) vowel corpus.
//
// The corpus is NOT part of this repository. Download it yourself (see
// docs/FORMANT_VALIDATION.md), extract men/women/kids WAVs plus vowdata.dat
// and timedata.dat into one folder, then run from packages/voice_dsp:
//
//   dart run tool/evaluate_h95.dart --data <folder> --output <report.json>
//
// --condition simulates recording conditions on the same audio (repeatable,
// fixed random seeds): clean, phone (phone-microphone response: high-pass
// 150 Hz, low-pass 7 kHz), noise20 / noise10 (pink noise at 20 / 10 dB SNR),
// room (reverberant room, RT60 about 0.4 s), phone_room (all of phone, room
// and 20 dB noise).
//
// Pitch is compared with the corpus's steady-state F0 the same way.
//
// For each recording the estimate is the median of every available native
// F1/F2/F3 whose LPC window centre lies within ±[window] ms of the judges'
// mean steady-state time. Missing estimates count against coverage and are
// never filled in. Reference zeros ("not measurable") are skipped.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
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

/// Direct-form biquad (RBJ cookbook), run in place.
void _biquad(Float32List x, double rate, double f, {required bool high}) {
  final w = 2 * pi * f / rate, q = 1 / sqrt2, alpha = sin(w) / (2 * q);
  final c = cos(w);
  final b0 = high ? (1 + c) / 2 : (1 - c) / 2;
  final b1 = high ? -(1 + c) : 1 - c;
  final b2 = b0, a0 = 1 + alpha, a1 = -2 * c, a2 = 1 - alpha;
  var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0;
  for (var i = 0; i < x.length; i++) {
    final x0 = x[i].toDouble();
    final y0 = (b0 * x0 + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2) / a0;
    x2 = x1;
    x1 = x0;
    y2 = y1;
    y1 = y0;
    x[i] = y0;
  }
}

/// RMS of the loudest 200 ms, i.e. the vowel.
double _speechRms(Float32List x, int rate) {
  final n = rate ~/ 5;
  var best = 0.0;
  for (var s = 0; s + n <= x.length; s += n ~/ 2) {
    var e = 0.0;
    for (var i = s; i < s + n; i++) {
      e += x[i] * x[i];
    }
    best = max(best, sqrt(e / n));
  }
  return best;
}

/// Pink noise (Paul Kellet's filter) at [snrDb] below the vowel level.
void _addPinkNoise(Float32List x, int rate, double snrDb, Random random) {
  final noise = Float64List(x.length);
  var b0 = 0.0, b1 = 0.0, b2 = 0.0, b3 = 0.0, b4 = 0.0, b5 = 0.0, b6 = 0.0;
  var energy = 0.0;
  for (var i = 0; i < x.length; i++) {
    final w = random.nextDouble() * 2 - 1;
    b0 = .99886 * b0 + w * .0555179;
    b1 = .99332 * b1 + w * .0750759;
    b2 = .96900 * b2 + w * .1538520;
    b3 = .86650 * b3 + w * .3104856;
    b4 = .55000 * b4 + w * .5329522;
    b5 = -.7616 * b5 - w * .0168980;
    noise[i] = b0 + b1 + b2 + b3 + b4 + b5 + b6 + w * .5362;
    b6 = w * .115926;
    energy += noise[i] * noise[i];
  }
  final gain =
      _speechRms(x, rate) /
      pow(10, snrDb / 20) /
      max(1e-12, sqrt(energy / x.length));
  for (var i = 0; i < x.length; i++) {
    x[i] += noise[i] * gain;
  }
}

/// Schroeder reverberator (4 combs, 2 all-passes), RT60 about 0.4 s, mixed
/// 35% wet: a small, fairly live room.
void _addRoom(Float32List x, int rate) {
  const combMs = [29.7, 37.1, 41.1, 43.7], rt60 = .4, wet = .35;
  final wetSignal = Float64List(x.length);
  for (final ms in combMs) {
    final d = (ms / 1000 * rate).round();
    final g = pow(10, -3 * ms / 1000 / rt60).toDouble();
    final buf = Float64List(d);
    var k = 0;
    for (var i = 0; i < x.length; i++) {
      final y = buf[k];
      buf[k] = x[i] + g * y;
      k = (k + 1) % d;
      wetSignal[i] += y / combMs.length;
    }
  }
  for (final (ms, g) in [(5.0, .7), (1.7, .7)]) {
    final d = (ms / 1000 * rate).round();
    final buf = Float64List(d);
    var k = 0;
    for (var i = 0; i < x.length; i++) {
      final v = buf[k];
      final input = wetSignal[i];
      final y = -g * input + v;
      buf[k] = input + g * y;
      k = (k + 1) % d;
      wetSignal[i] = y;
    }
  }
  for (var i = 0; i < x.length; i++) {
    x[i] = (1 - wet) * x[i] + wet * wetSignal[i];
  }
}

void _phone(Float32List x, int rate) {
  _biquad(x, rate.toDouble(), 150, high: true);
  _biquad(x, rate.toDouble(), 7000, high: false);
}

Float32List _condition(
  Float32List clean,
  int rate,
  String condition,
  int seed,
) {
  final x = Float32List.fromList(clean);
  final random = Random(seed);
  switch (condition) {
    case 'clean':
      break;
    case 'phone':
      _phone(x, rate);
    case 'noise20':
      _addPinkNoise(x, rate, 20, random);
    case 'noise10':
      _addPinkNoise(x, rate, 10, random);
    case 'room':
      _addRoom(x, rate);
    case 'phone_room':
      _addRoom(x, rate);
      _phone(x, rate);
      _addPinkNoise(x, rate, 20, random);
    default:
      throw ArgumentError('Unknown condition $condition');
  }
  // Keep within full scale like a real capture (clip guard sees it).
  var peak = 0.0;
  for (final v in x) {
    peak = max(peak, v.abs());
  }
  if (peak > .99) {
    for (var i = 0; i < x.length; i++) {
      x[i] = x[i] / peak * .99;
    }
  }
  return x;
}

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
    ..addOption('label', defaultsTo: 'native')
    ..addOption('condition', defaultsTo: 'clean');
  final o = parser.parse(arguments);
  final data = Directory(o['data'] as String);
  final window = double.parse(o['window-ms'] as String) * 1000;
  final ceiling = double.parse(o['ceiling'] as String);
  final order = int.parse(o['lpc-order'] as String);
  final condition = o['condition'] as String;
  final pitchPairs = <String, List<(double, double)>>{};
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
    final rate = wav.sampleRate;
    final cleanAudio = Float32List(wav.frameCount);
    for (var at = 0; wav.framesRead < wav.frameCount;) {
      final part = wav.readMono(8192);
      cleanAudio.setAll(at, part);
      at += part.length;
    }
    wav.close();
    final audio = _condition(cleanAudio, rate, condition, name.hashCode);
    final dsp = NativeDsp(rate, formantCeiling: ceiling, lpcOrder: order);
    final found = [<double>[], <double>[], <double>[]];
    final pitches = <double>[];
    int? lpcOffset;
    final chunk = min(8192, rate ~/ 100);
    for (var start = 0; start < audio.length; start += chunk) {
      final end = min(audio.length, start + chunk);
      final mono = Float32List.sublistView(audio, start, end);
      final frame = dsp.process(mono, end * 1000000 ~/ rate);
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
      if (frame.f0 != null) pitches.add(frame.f0!);
      final f = frame.formants;
      if (f == null) continue;
      for (var i = 0; i < 3; i++) {
        found[i].add(f[i]);
      }
    }
    dsp.dispose();
    (f0s[group] ??= []).add(ref.f0);
    final pitch = pitches.isEmpty ? null : _median(pitches);
    if (ref.f0 > 0) {
      final list = pitchPairs[group] ??= [];
      if (pitch != null) list.add((pitch, ref.f0));
    }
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
      'f0_est': pitch,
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
    final pp = pitchPairs[group] ?? [];
    final prel = [for (final (e, r) in pp) (e - r).abs() / r];
    final measurableF0 = rows
        .where((r) => _group(r['file'] as String) == group)
        .where((r) => (r['f0_ref'] as double) > 0)
        .length;
    g['F0'] = {
      'measurable': measurableF0,
      'coverage_pct': (100 * pp.length / max(1, measurableF0)).toStringAsFixed(
        1,
      ),
      'median_rel_error_pct': prel.isEmpty
          ? null
          : (100 * _median(prel)).toStringAsFixed(1),
      'within_5pct_of_estimates_pct': prel.isEmpty
          ? null
          : (100 * prel.where((x) => x <= .05).length / prel.length)
                .toStringAsFixed(1),
      'gross_errors_over_20pct': prel.where((x) => x > .20).length,
    };
    summary[group] = g;
  }
  final report = {
    'label': o['label'],
    'condition': condition,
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
