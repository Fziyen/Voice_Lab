import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/core/models/analysis_frame.dart';
import 'package:voice_trainer/core/models/baseline_quality_gate.dart';

AnalysisFrame sample(
  int time, {
  double periodicity = .99,
  double rms = -20,
  double? pitch = 120,
  List<double>? forms = const [700, 1100, 2500],
  int flags = 0,
  int rate = 48000,
}) => AnalysisFrame(
  timestampUs: time,
  sampleRate: rate,
  analysisRate: 10000,
  frameSize: 500,
  hopSize: 200,
  fftSize: 1024,
  flags: flags,
  rmsDb: rms,
  f0: pitch,
  periodicity: periodicity,
  formants: forms,
  spectrumDb: const [],
);
void feed(BaselineQualityGate gate, {String key = 'test/a', int start = 0}) {
  for (var i = 0; i <= 40; i++) {
    gate.add(sample(start + i * 50000), analysisKey: key);
  }
}

void main() {
  test('candidate needs two seconds, stays fail-closed even when steady', () {
    final gate = BaselineQualityGate();
    for (var i = 0; i < 40; i++) {
      gate.add(sample(i * 50000), analysisKey: 'test/a');
      expect(gate.canSave, isFalse);
      expect(gate.candidateMedians, isNull);
    }
    gate.add(sample(2000000), analysisKey: 'test/a');
    expect(gate.state, BaselineCandidateState.candidate);
    expect(gate.candidateMedians, [700, 1100, 2500]);
    expect(gate.canSave, isFalse);
    gate.reset();
    expect(gate.snapshots, 0);
    expect(gate.candidateMedians, isNull);
  });
  test('each signal rejection clears all previous evidence', () {
    final cases = <(AnalysisFrame, BaselineCandidateState)>[
      (
        sample(2050000, periodicity: .79),
        BaselineCandidateState.weakPeriodicity,
      ),
      (
        sample(2050000, periodicity: double.nan),
        BaselineCandidateState.weakPeriodicity,
      ),
      (sample(2050000, rms: -46), BaselineCandidateState.inputLevel),
      (sample(2050000, rms: -2), BaselineCandidateState.inputLevel),
      (sample(2050000, pitch: 400), BaselineCandidateState.sparseHarmonics),
      (sample(2050000, forms: null), BaselineCandidateState.unavailable),
      (sample(2050000, flags: 4), BaselineCandidateState.unavailable),
      (sample(2050000, pitch: null), BaselineCandidateState.unavailable),
      (sample(2050000, pitch: 10), BaselineCandidateState.unavailable),
      (sample(2050000, pitch: 601), BaselineCandidateState.unavailable),
      (sample(2050000, flags: 2), BaselineCandidateState.unavailable),
      (sample(2050000, flags: 8), BaselineCandidateState.unavailable),
      (sample(2050000, flags: 16), BaselineCandidateState.unavailable),
    ];
    for (final (frame, reason) in cases) {
      final gate = BaselineQualityGate();
      feed(gate);
      gate.add(frame, analysisKey: 'test/a');
      expect(gate.state, reason);
      expect(gate.snapshots, 0);
      expect(gate.candidateMedians, isNull);
      expect(gate.canSave, isFalse);
    }
  });
  test('changing settings, device format or vowel resets acquisition', () {
    for (final (key, rate) in [('new/vowel', 48000), ('test/a', 44100)]) {
      final gate = BaselineQualityGate();
      feed(gate);
      gate.add(sample(2050000, rate: rate), analysisKey: key);
      expect(gate.snapshots, 1);
      expect(gate.state, BaselineCandidateState.collecting);
    }
    final gate = BaselineQualityGate();
    feed(gate);
    gate.add(sample(2050000), analysisKey: '');
    expect(gate.state, BaselineCandidateState.unavailable);
  });
  test(
    'stable wrong formants can be candidates, never validated baselines',
    () {
      final gate = BaselineQualityGate();
      for (var i = 0; i <= 40; i++) {
        gate.add(
          sample(i * 50000, forms: [700, 1800, 4000]),
          analysisKey: 'test/a',
        );
      }
      expect(gate.state, BaselineCandidateState.candidate);
      expect(
        gate.canSave,
        isFalse,
      ); // Counterexample: stability is not accuracy.
    },
  );
  test('variation, gaps, duplicate snapshots and restart remain bounded', () {
    final gate = BaselineQualityGate();
    feed(gate);
    gate.add(sample(2050000, forms: [700, 1300, 2500]), analysisKey: 'test/a');
    expect(gate.state, BaselineCandidateState.variable);
    gate.add(sample(2250000), analysisKey: 'test/a');
    expect(gate.snapshots, 1);
    gate.add(sample(2250000), analysisKey: 'test/a');
    expect(gate.snapshots, 1);
    gate.add(sample(0), analysisKey: 'test/a');
    expect(gate.snapshots, 1);
    for (var i = 1; i < 500; i++) {
      gate.add(sample(i * 1000), analysisKey: 'test/a');
    }
    expect(gate.snapshots, lessThanOrEqualTo(96));
    expect(gate.state, BaselineCandidateState.collecting);
  });
}
