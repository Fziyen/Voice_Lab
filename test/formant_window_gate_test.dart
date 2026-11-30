import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/core/models/analysis_frame.dart';
import 'package:voice_trainer/core/models/formant_window_gate.dart';

AnalysisFrame frame(
  int time, {
  List<double>? forms = const [700, 1100, 2500],
  double? f0 = 120,
  int flags = 0,
}) => AnalysisFrame(
  timestampUs: time,
  sampleRate: 48000,
  analysisRate: 10000,
  frameSize: 500,
  hopSize: 200,
  fftSize: 1024,
  flags: flags,
  rmsDb: -20,
  f0: f0,
  periodicity: .99,
  formants: forms,
  spectrumDb: const [],
);

void main() {
  test(
    'steady window uses real distinct snapshots and retains no baseline',
    () {
      final gate = FormantWindowGate();
      for (var i = 0; i <= 20; i++) {
        gate.add(frame(i * 50000));
      }
      expect(gate.state, FormantWindowState.steady);
      expect(gate.medians, [700, 1100, 2500]);
      expect(gate.ranges, [0, 0, 0]);
      gate.add(frame(1000000));
      expect(gate.snapshots, 21);
      gate.add(null);
      expect(gate.state, FormantWindowState.unavailable);
      expect(gate.medians, isNull);
    },
  );
  test(
    'large noisy jump is variable, recovers only after the window moves',
    () {
      final gate = FormantWindowGate();
      for (var i = 0; i <= 20; i++) {
        gate.add(frame(i * 50000));
      }
      gate.add(frame(1050000, forms: [700, 1100, 4940]));
      expect(gate.state, FormantWindowState.variable);
      expect(gate.ranges![2], 2440);
      for (var i = 22; i <= 41; i++) {
        gate.add(frame(i * 50000));
      }
      expect(gate.state, FormantWindowState.variable);
      gate.add(frame(2100000));
      expect(gate.state, FormantWindowState.steady);
    },
  );
  test(
    'gaps, session-clock restart and invalid/unvoiced values clear evidence',
    () {
      final gate = FormantWindowGate();
      gate.add(frame(500000));
      gate.add(frame(700000));
      expect(gate.snapshots, 1);
      gate.add(frame(10000));
      expect(gate.snapshots, 1);
      for (final invalid in [
        frame(20000, forms: null),
        frame(20000, f0: null),
        frame(20000, f0: double.nan),
        frame(20000, f0: 0),
        frame(-1),
        frame(20000, flags: 4),
        frame(20000, flags: 1),
        frame(20000, forms: [700, double.nan, 2500]),
        frame(20000, forms: [1100, 700, 2500]),
        frame(20000, forms: [700, 1100]),
        frame(20000, forms: [700, 1100, 6000]),
      ]) {
        gate.add(invalid);
        expect(gate.state, FormantWindowState.unavailable);
        expect(gate.snapshots, 0);
      }
      for (var i = 0; i < 200; i++) {
        gate.add(frame(i * 1000));
      }
      expect(gate.snapshots, lessThanOrEqualTo(96));
      expect(gate.state, FormantWindowState.acquiring);
    },
  );
}
