// End-to-end live pitch line accuracy: synthetic harmonic voices through the
// real native engine and isolate worker in 50 ms capture batches, then the
// display filter. Synthetic signals only; this is not human-voice validation.
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/core/audio/audio_capture_service.dart';
import 'package:voice_trainer/core/dsp/analysis_worker.dart';
import 'package:voice_trainer/features/live_analysis/pitch_trace.dart';

typedef Contour = double Function(double seconds);

class _Result {
  _Result(this.fps, this.rmsCents, this.p95Cents, this.breaks, this.coverage);
  final double fps, rmsCents, p95Cents, coverage;
  final int breaks;
  @override
  String toString() =>
      'fps ${fps.toStringAsFixed(1)}, rms ${rmsCents.toStringAsFixed(1)}¢, '
      'p95 ${p95Cents.toStringAsFixed(1)}¢, breaks $breaks, '
      'coverage ${(coverage * 100).toStringAsFixed(0)}%';
}

Future<_Result> _run(
  Contour f0, {
  int rate = 48000,
  double seconds = 3,
  double noise = 0,
}) async {
  final n = (rate * seconds).round();
  final pcm = ByteData(n * 2);
  var phase = 0.0;
  var seed = 7;
  for (var i = 0; i < n; i++) {
    phase += 2 * pi * f0(i / rate) / rate;
    // Voice-like source: falling harmonic amplitudes.
    var v = 0.0;
    for (var h = 1; h <= 8; h++) {
      v += sin(h * phase) / (h * 1.3);
    }
    seed = (1103515245 * seed + 12345) & 0x7fffffff;
    v = v * .22 + noise * (seed / 0x7fffffff - .5);
    pcm.setInt16(i * 2, (v.clamp(-1, 1) * 32767).round(), Endian.little);
  }
  final worker = await AnalysisWorker.create(
    CaptureFormat(rate, 1, 'Synthetic pitch-line accuracy'),
  );
  final trace = PitchTrace(windowUs: 1 << 40, maxPoints: 1 << 20);
  var frames = 0;
  try {
    final batch = rate ~/ 20; // 50 ms, like live capture ticks.
    for (var start = 0; start < n; start += batch) {
      final end = min(n, start + batch);
      final bytes = pcm.buffer.asUint8List(start * 2, (end - start) * 2);
      final out = await worker.processAll(
        Uint8List.fromList(bytes),
        end * 1000000 ~/ rate,
      );
      for (final f in out) {
        frames++;
        trace.add(
          f.timestampUs,
          f.silent || f.clipped ? null : f.f0,
          discontinuity: f.clipped,
        );
      }
    }
  } finally {
    await worker.close();
  }
  // Evaluate after warm-up; allow the causal filter's ~50 ms group delay by
  // comparing against the best lag in 0..100 ms.
  final pts = trace.points.where((p) => p.timestampUs > 400000).toList();
  var bestRms = double.infinity, bestP95 = 0.0;
  for (var lagMs = 0; lagMs <= 100; lagMs += 10) {
    final errors = <double>[];
    for (final p in pts) {
      if (p.hz == null) continue;
      final truth = f0((p.timestampUs / 1e6) - lagMs / 1000);
      errors.add((1200 * log(p.hz! / truth) / ln2).abs());
    }
    if (errors.isEmpty) continue;
    final rms = sqrt(
      errors.map((e) => e * e).reduce((a, b) => a + b) / errors.length,
    );
    if (rms < bestRms) {
      errors.sort();
      bestRms = rms;
      bestP95 =
          errors[(errors.length * .95).floor().clamp(0, errors.length - 1)];
    }
  }
  var breaks = 0;
  for (var i = 1; i < pts.length; i++) {
    if (pts[i - 1].hz != null && pts[i].hz == null) breaks++;
  }
  final coverage = pts.where((p) => p.hz != null).length / max(1, pts.length);
  return _Result(frames / seconds, bestRms, bestP95, breaks, coverage);
}

void main() {
  test('every 20 ms frame reaches the graph', () async {
    final r = await _run((t) => 180);
    // ignore: avoid_print
    print('steady 180 Hz: $r');
    expect(r.fps, greaterThan(45));
    expect(r.rmsCents, lessThan(5));
    expect(r.breaks, 0);
    expect(r.coverage, greaterThan(.98));
  });

  test('glides and vibrato are followed closely without breaks', () async {
    final cases = <String, Contour>{
      'glide 130→260 Hz': (t) => 130 * pow(2, t / 3).toDouble(),
      'glide 300→150 Hz': (t) => 300 * pow(2, -t / 3).toDouble(),
      'vibrato 220 Hz ±40¢ 5.5 Hz': (t) =>
          220 * pow(2, (40 * sin(2 * pi * 5.5 * t)) / 1200).toDouble(),
      'speech-like 110–200 Hz': (t) =>
          150 *
          pow(
            2,
            (0.45 * sin(2 * pi * .9 * t) + .2 * sin(2 * pi * 2.3 * t)),
          ).toDouble(),
    };
    for (final entry in cases.entries) {
      final r = await _run(entry.value);
      // ignore: avoid_print
      print('${entry.key}: $r');
      expect(r.fps, greaterThan(45), reason: entry.key);
      expect(r.rmsCents, lessThan(20), reason: entry.key);
      expect(r.breaks, 0, reason: entry.key);
      expect(r.coverage, greaterThan(.95), reason: entry.key);
    }
  });

  test('moderate background noise keeps the line continuous', () async {
    final r = await _run(
      (t) => 200 * pow(2, (30 * sin(2 * pi * 5 * t)) / 1200).toDouble(),
      noise: .05,
    );
    // ignore: avoid_print
    print('vibrato + noise: $r');
    expect(r.breaks, lessThanOrEqualTo(1));
    expect(r.rmsCents, lessThan(12));
  });
}
