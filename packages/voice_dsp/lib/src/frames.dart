import 'constants.dart';

const dspEngineVersion = 'voice_dsp 0.1.3 / C ABI v1';
const phonationAlgorithmVersion = 'phonation-v1';

/// Copied LPC diagnostic peak. Envelope width is NOT a fitted pole bandwidth.
class LpcPeak {
  const LpcPeak(this.frequency, this.width, this.widthEligible);
  final double frequency, width;
  final bool widthEligible;
}

/// LPC diagnostic snapshot. Coefficients represent A(z)=1+sum(a[k] z^-k); the
/// envelope is relative to it, not audio dBFS.
class LpcDiagnostics {
  const LpcDiagnostics({
    required this.timestampUs,
    required this.analysisRate,
    required this.order,
    required this.windowSamples,
    required this.status,
    required this.residualRatio,
    required this.coefficients,
    required this.envelopeDb,
    required this.peaks,
  });
  final int timestampUs, analysisRate, order, windowSamples, status;
  final double? residualRatio;
  final List<double> coefficients, envelopeDb;
  final List<LpcPeak> peaks;
  String get statusLabel => switch (status) {
    vdLpcSignalGate => 'Signal/voicing gate',
    vdLpcLowEnergy => 'Insufficient LPC energy',
    vdLpcUnstable => 'Unstable LPC fit',
    vdLpcResidual => 'Prediction residual rejected',
    vdLpcNoTriple => 'No plausible envelope triple',
    vdLpcReady => 'Experimental envelope triple',
    _ => 'Unavailable',
  };
  Map<String, Object?> toJson() => {
    'timestamp_s': timestampUs / 1000000,
    'analysis_rate': analysisRate,
    'lpc_order': order,
    'window_samples': windowSamples,
    'status': status,
    'status_label': statusLabel,
    'residual_ratio': residualRatio,
    'coefficients': coefficients,
    'envelope_grid_hz': 10,
    'envelope_db': envelopeDb,
    'peaks': [
      for (final p in peaks)
        {
          'frequency_hz': p.frequency,
          'grid_width_hz': p.width,
          'width_eligible': p.widthEligible,
        },
    ],
  };
}

/// Spectral phonation features; each is null when unavailable.
class PhonationFrame {
  const PhonationFrame({
    required this.timestampUs,
    required this.status,
    required this.harmonicCount,
    this.h1H2Db,
    this.tiltDbOctave,
    this.cppDb,
    this.harmonicContrastDb,
  });
  final int timestampUs, status, harmonicCount;
  final double? h1H2Db, tiltDbOctave, cppDb, harmonicContrastDb;
  bool get complete => h1H2Db != null && tiltDbOctave != null && cppDb != null;
  String get statusLabel => complete
      ? 'Available • experimental'
      : h1H2Db != null || tiltDbOctave != null || cppDb != null
      ? 'Partial • experimental'
      : 'Unavailable • insufficient suitable signal';
}

/// Immutable copy; no native memory crosses an isolate or survives process().
class AnalysisFrame {
  const AnalysisFrame({
    required this.timestampUs,
    required this.sampleRate,
    required this.analysisRate,
    required this.frameSize,
    required this.hopSize,
    required this.fftSize,
    required this.flags,
    required this.rmsDb,
    required this.f0,
    required this.periodicity,
    required this.formants,
    required this.spectrumDb,
    this.phonation,
  });
  final int timestampUs,
      sampleRate,
      analysisRate,
      frameSize,
      hopSize,
      fftSize,
      flags;
  final double rmsDb, periodicity;
  final double? f0;
  final List<double>? formants;
  final List<double> spectrumDb;
  final PhonationFrame? phonation;
  bool get silent => flags & vdSilence != 0;
  bool get clipped => flags & vdClipped != 0;

  /// Voiced, but too close to the background noise for formants.
  bool get noisy => flags & vdNoisy != 0;
  String get signalLabel => clipped
      ? 'Clipping — reduce input level'
      : silent
      ? 'Insufficient signal'
      : f0 == null
      ? 'Unvoiced / acquiring signal'
      : 'Voiced';
}

