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
}
