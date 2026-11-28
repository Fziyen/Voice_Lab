import 'dart:math';
import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:voice_dsp/voice_dsp.dart';

void main() {
  test('build-hook FFI, copied results, reset and allocation lifetime', () {
    final dsp = NativeDsp(48000);
    AnalysisFrame? last;
    for (var offset = 0; offset < 48000; offset += 480) {
      final frame = dsp.process(
        Float32List.fromList(
          List.generate(
            480,
            (i) => 0.4 * sin(2 * pi * 180 * (offset + i) / 48000),
          ),
        ),
        (offset + 480) * 1000000 ~/ 48000,
      );
      last = frame ?? last;
    }
    expect(last!.f0, closeTo(180, 5));
    expect(last.formants, isNull);
    final copied = last.spectrumDb.toList();
    dsp.reset();
    expect(dsp.process(Float32List(1), 0), isNull);
    expect(last.spectrumDb, copied);
    expect(() => dsp.process(Float32List(0), 0), throwsArgumentError);
    expect(
      () => dsp.process(Float32List.fromList([double.nan]), 0),
      throwsArgumentError,
    );
    dsp.dispose();
    dsp.dispose();
    expect(() => dsp.reset(), throwsStateError);
  });
  test('reject invalid metadata', () {
    expect(() => NativeDsp(0), throwsArgumentError);
    expect(
      () => NativeDsp(48000, formantCeiling: double.nan),
      throwsArgumentError,
    );
    for (final order in [-1, 7, 20]) {
      expect(() => NativeDsp(48000, lpcOrder: order), throwsArgumentError);
    }
    for (final window in [19.0, 51.0, double.nan]) {
      expect(() => NativeDsp(48000, lpcWindowMs: window), throwsArgumentError);
    }
  });
  test(
    'configured diagnostics are copied and cleared across reset/dispose',
    () {
      final dsp = NativeDsp(48000, lpcOrder: 6, lpcWindowMs: 25);
      expect(dsp.diagnostics, isNull);
      for (var offset = 0; offset < 24000; offset += 480) {
        dsp.process(
          Float32List.fromList(
            List.generate(480, (i) {
              var value = 0.0;
              for (var k = 1; k <= 30; k++) {
                value += sin(2 * pi * 120 * k * (offset + i) / 48000) / k;
              }
              return value * .2;
            }),
          ),
          (offset + 480) * 1000000 ~/ 48000,
        );
      }
      final copied = dsp.diagnostics!;
      expect(copied.order, 6);
      expect(copied.windowSamples, 250);
      expect(copied.coefficients, hasLength(7));
      expect(copied.envelopeDb, hasLength(501));
      expect(copied.coefficients.every((v) => v.isFinite), isTrue);
      final coefficients = copied.coefficients.toList();
      expect(() => copied.coefficients[0] = 0, throwsUnsupportedError);
      dsp.reset();
      expect(dsp.diagnostics, isNull);
      for (var i = 0; i < 10; i++) {
        dsp.process(Float32List(480), (i + 1) * 10000);
      }
      final silent = dsp.diagnostics!;
      expect(silent.statusLabel, 'Signal/voicing gate');
      expect(silent.coefficients, isEmpty);
      expect(silent.envelopeDb, isEmpty);
      expect(silent.peaks, isEmpty);
      expect(silent.residualRatio, isNull);
      dsp.dispose();
      expect(copied.coefficients, coefficients);
      expect(() => dsp.diagnostics, throwsStateError);
    },
  );

  /// A vowel-like voice (source + three resonators), optionally after one
  /// second of noise only and with noise mixed in at [snrDb].
  List<AnalysisFrame> runVowel({double? snrDb, int seconds = 2}) {
    const rate = 16000;
    final random = Random(7);
    final samples = <double>[];
    final r = [
      for (final b in [80.0, 90.0, 120.0]) exp(-pi * b / rate),
    ];
    final f = [700.0, 1220.0, 2600.0];
    final y1 = [0.0, 0.0, 0.0], y2 = [0.0, 0.0, 0.0];
    var phase = 0.0;
    final voice = <double>[];
    for (var i = 0; i < rate * seconds; i++) {
      phase += 2 * pi * 140 / rate;
      var v = 0.0;
      for (var h = 1; h * 140 < 4000; h++) {
        v += sin(h * phase) / (h * h);
      }
      for (var k = 0; k < 3; k++) {
        final c = 2 * r[k] * cos(2 * pi * f[k] / rate);
        final out = (1 - c + r[k] * r[k]) * v + c * y1[k] - r[k] * r[k] * y2[k];
        y2[k] = y1[k];
        y1[k] = out;
        v = out;
      }
      voice.add(v);
    }
    final peak = voice.map((v) => v.abs()).reduce(max);
    final speechRms = sqrt(
      voice
              .map((v) => v / peak * .3 * (v / peak * .3))
              .reduce((a, b) => a + b) /
          voice.length,
    );
    final noiseRms = snrDb == null ? 0.0 : speechRms / pow(10, snrDb / 20);
    double noise() => noiseRms * sqrt(3) * (random.nextDouble() * 2 - 1);
    for (var i = 0; i < rate; i++) {
      samples.add(noise());
    }
    for (final v in voice) {
      samples.add(v / peak * .3 + noise());
    }
    final dsp = NativeDsp(rate);
    final frames = <AnalysisFrame>[];
    for (var at = 0; at < samples.length; at += 160) {
      final frame = dsp.process(
        Float32List.fromList(samples.sublist(at, at + 160)),
        (at + 160) * 1000000 ~/ rate,
      );
      if (frame != null && at > rate * 1.5) frames.add(frame);
    }
    dsp.dispose();
    return frames;
  }

  test('formants are withheld, not guessed, when noise is too close', () {
    final clean = runVowel();
    expect(clean.where((f) => f.formants != null), isNotEmpty);
    expect(clean.where((f) => f.noisy), isEmpty);
    final noisy = runVowel(snrDb: 8);
    // Pitch still works in noise.
    expect(noisy.where((f) => f.f0 != null).length, greaterThan(20));
    expect(noisy.where((f) => f.noisy), isNotEmpty);
    expect(noisy.where((f) => f.formants != null), isEmpty);
  });

  test('a long held vowel keeps its formants (it never becomes the noise)', () {
    final frames = runVowel(seconds: 10);
    final lastSecond = frames.sublist(frames.length - 50);
    expect(lastSecond.where((f) => f.noisy), isEmpty);
    expect(lastSecond.where((f) => f.formants != null).length, greaterThan(40));
  });
}
