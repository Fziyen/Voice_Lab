import 'analysis_frame.dart';
import 'formant_window_gate.dart';

enum BaselineCandidateState {
  unavailable,
  weakPeriodicity,
  inputLevel,
  sparseHarmonics,
  collecting,
  variable,
  candidate,
}

/// Frozen research candidate. Mechanical tests are not human validation.
/// Nothing can enable baseline persistence until held-out human review exists.
class BaselineQualityGate {
  static const version = 'baseline-candidate-v1';
  static const minimumPeriodicity = .8;
  static const minimumRmsDb = -45.0, maximumRmsDb = -3.0;
  static const minimumF1PitchRatio = 2.5;
  final _window = FormantWindowGate(
    requiredWindowUs: 2000000,
    requiredSnapshots: 30,
  );
  BaselineCandidateState state = BaselineCandidateState.unavailable;
  String? _configuration;
  // Deliberately no caller-supplied "validated" switch or confidence score.
  bool get canSave => false;
  int get snapshots => _window.snapshots;
  int get spanMs => _window.spanMs;
  List<double>? get candidateMedians =>
      state == BaselineCandidateState.candidate ? _window.medians : null;

  void reset() {
    _window.reset();
    _configuration = null;
    state = BaselineCandidateState.unavailable;
  }

  void _reject(BaselineCandidateState reason) {
    _window.reset();
    state = reason;
  }

  void add(AnalysisFrame? frame, {required String analysisKey}) {
    if (frame == null || analysisKey.isEmpty) {
      reset();
      return;
    }
    final configuration =
        '$analysisKey/${frame.sampleRate}/${frame.analysisRate}'
        '/${frame.frameSize}/${frame.hopSize}/${frame.fftSize}';
    if (_configuration != configuration) _window.reset();
    _configuration = configuration;
    if (frame.sampleRate <= 0 ||
        frame.analysisRate <= 0 ||
        frame.frameSize <= 0 ||
        frame.hopSize <= 0 ||
        frame.fftSize < frame.frameSize ||
        (frame.f0 != null && (frame.f0! < 65 || frame.f0! > 600)) ||
        frame.flags & (2 | 8 | 16) != 0) {
      _reject(BaselineCandidateState.unavailable);
      return;
    }
    // Reuse the same validity/order/gap checks as the live diagnostic _window.
    _window.add(frame);
    if (_window.state == FormantWindowState.unavailable) {
      _reject(BaselineCandidateState.unavailable);
    } else if (!frame.periodicity.isFinite ||
        frame.periodicity < minimumPeriodicity ||
        frame.periodicity > 1) {
      _reject(BaselineCandidateState.weakPeriodicity);
    } else if (!frame.rmsDb.isFinite ||
        frame.rmsDb < minimumRmsDb ||
        frame.rmsDb > maximumRmsDb) {
      _reject(BaselineCandidateState.inputLevel);
    } else if (frame.formants!.first / frame.f0! < minimumF1PitchRatio) {
      _reject(BaselineCandidateState.sparseHarmonics);
    } else {
      state = switch (_window.state) {
        FormantWindowState.unavailable => BaselineCandidateState.unavailable,
        FormantWindowState.acquiring => BaselineCandidateState.collecting,
        FormantWindowState.variable => BaselineCandidateState.variable,
        FormantWindowState.steady => BaselineCandidateState.candidate,
      };
    }
  }

  String get label => switch (state) {
    BaselineCandidateState.unavailable => 'Need supported voiced formants',
    BaselineCandidateState.weakPeriodicity => 'Need a more periodic signal',
    BaselineCandidateState.inputLevel =>
      'Input level outside the research window',
    BaselineCandidateState.sparseHarmonics =>
      'Wide harmonic spacing relative to F1 — research check withheld',
    BaselineCandidateState.collecting =>
      'Collecting a two-second research window',
    BaselineCandidateState.variable =>
      'Formant estimates vary across this window',
    BaselineCandidateState.candidate =>
      'Candidate window — accuracy still unvalidated',
  };
}
