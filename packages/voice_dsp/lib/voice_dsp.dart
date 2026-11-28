import 'dart:ffi';
import 'dart:typed_data';
import 'package:ffi/ffi.dart';
import 'voice_dsp_bindings_generated.dart' as native;

const dspEngineVersion = 'voice_dsp 0.1.1 / C ABI v1';
const phonationAlgorithmVersion = 'phonation-v1';

/// Copied LPC diagnostic peak. Envelope width is NOT a fitted pole bandwidth.
class LpcPeak {
  const LpcPeak(this.frequency, this.width, this.widthEligible);
  final double frequency, width;
  final bool widthEligible;
}

/// Experimental diagnostic snapshot: lengths exclude unused native capacity.
/// Coefficients represent A(z)=1+sum(a[k] z^-k). Envelope is relative to this
/// prediction polynomial, NOT audio dBFS. No roots or confidence fabricated.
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
    native.VD_LPC_SIGNAL_GATE => 'Signal/voicing gate',
    native.VD_LPC_LOW_ENERGY => 'Insufficient LPC energy',
    native.VD_LPC_UNSTABLE => 'Unstable LPC fit',
    native.VD_LPC_RESIDUAL => 'Prediction residual rejected',
    native.VD_LPC_NO_TRIPLE => 'No plausible envelope triple',
    native.VD_LPC_READY => 'Experimental envelope triple',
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

/// Experimental output-spectrum phonation features, never a weight score.
/// Separate nullable fields preserve partial availability and legacy recordings.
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
  bool get silent => flags & native.VD_SILENCE != 0;
  bool get clipped => flags & native.VD_CLIPPED != 0;

  /// Voiced, but too close to the background noise for formants.
  bool get noisy => flags & native.VD_NOISY != 0;
  String get signalLabel => clipped
      ? 'Clipping — reduce input level'
      : silent
      ? 'Insufficient signal'
      : f0 == null
      ? 'Unvoiced / acquiring signal'
      : 'Voiced';
}

/// Synchronous engine: call only on a DSP worker, never from a widget.
/// Owns one C state and fixed caller-side input/result allocations.
/// Dispose is idempotent; using a disposed instance throws. No finalizer races.
class NativeDsp {
  NativeDsp(
    int sampleRate, {
    double formantCeiling = 5000,
    int lpcOrder = 0,
    double lpcWindowMs = 50,
  }) {
    _state = native.vd_create_config(
      sampleRate,
      formantCeiling,
      lpcOrder,
      lpcWindowMs,
    );
    if (_state == nullptr) {
      throw ArgumentError(
        'Unsupported sample rate/ceiling or allocation failed',
      );
    }
    _input = calloc<Float>(8192);
    _inputView = _input.asTypedList(8192);
    _result = calloc<native.vd_result>();
    _diagnostics = calloc<native.vd_diagnostics>();
    _phonation = calloc<native.vd_phonation>();
  }
  late Pointer<native.vd_state> _state;
  late final Pointer<Float> _input;
  late final Float32List _inputView;
  late final Pointer<native.vd_result> _result;
  late final Pointer<native.vd_diagnostics> _diagnostics;
  late final Pointer<native.vd_phonation> _phonation;
  bool _disposed = false;
  void _check() {
    if (_disposed) throw StateError('DSP is disposed');
  }

  void reset() {
    _check();
    native.vd_reset(_state);
  }

  AnalysisFrame? process(Float32List mono, int endTimeUs) {
    _check();
    if (mono.isEmpty || mono.length > 8192) {
      throw ArgumentError('Frame count must be 1..8192');
    }
    _inputView.setRange(0, mono.length, mono);
    final code = native.vd_process(
      _state,
      _input,
      mono.length,
      endTimeUs,
      _result,
    );
    if (code < 0) {
      throw ArgumentError(native.vd_error(code).cast<Utf8>().toDartString());
    }
    if (code == 0) return null;
    final r = _result.ref;
    return AnalysisFrame(
      timestampUs: r.timestamp_us,
      phonation: phonation,
      sampleRate: r.sample_rate,
      analysisRate: r.analysis_rate,
      frameSize: r.frame_size,
      hopSize: r.hop_size,
      fftSize: r.fft_size,
      flags: r.flags,
      rmsDb: r.rms_db,
      f0: r.f0_hz > 0 ? r.f0_hz : null,
      periodicity: r.periodicity,
      formants: r.flags & native.VD_FORMANTS_UNAVAILABLE == 0
          ? List.unmodifiable([r.f1_hz, r.f2_hz, r.f3_hz])
          : null,
      spectrumDb: List.unmodifiable(
        List.generate(513, (i) => r.spectrum_db[i]),
      ),
    );
  }

  PhonationFrame? get phonation {
    _check();
    final code = native.vd_copy_phonation(_state, _phonation);
    if (code == 0) return null;
    if (code < 0) throw StateError('Native phonation copy failed');
    final p = _phonation.ref;
    double? value(int bit, double v) =>
        p.valid_mask & bit != 0 && v.isFinite ? v : null;
    return PhonationFrame(
      timestampUs: p.timestamp_us,
      status: p.status,
      harmonicCount: p.harmonic_count,
      h1H2Db: value(native.VD_PHONATION_H1_H2, p.h1_h2_db),
      tiltDbOctave: value(native.VD_PHONATION_TILT, p.tilt_db_octave),
      cppDb: value(native.VD_PHONATION_CPP, p.cpp_db),
      harmonicContrastDb: p.valid_mask != 0 && p.harmonic_contrast_db.isFinite
          ? p.harmonic_contrast_db
          : null,
    );
  }

  /// Latest complete native frame; call after process returns a ready result.
  /// Reset clears it. Every list is copied, and may safely outlive this engine.
  LpcDiagnostics? get diagnostics {
    _check();
    final code = native.vd_copy_diagnostics(_state, _diagnostics);
    if (code == 0) return null;
    if (code < 0) throw StateError('Native diagnostics copy failed');
    final d = _diagnostics.ref;
    return LpcDiagnostics(
      timestampUs: d.timestamp_us,
      analysisRate: d.analysis_rate,
      order: d.lpc_order,
      windowSamples: d.window_samples,
      status: d.status,
      residualRatio: d.coefficient_count > 0 ? d.residual_ratio : null,
      coefficients: List.unmodifiable(
        List.generate(d.coefficient_count, (i) => d.coefficients[i]),
      ),
      envelopeDb: List.unmodifiable(
        List.generate(d.envelope_count, (i) => d.envelope_db[i]),
      ),
      peaks: List.unmodifiable(
        List.generate(
          d.peak_count,
          (i) => LpcPeak(
            d.peak_hz[i],
            d.peak_width_hz[i],
            d.peak_eligible[i] != 0,
          ),
        ),
      ),
    );
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    native.vd_destroy(_state);
    calloc.free(_input);
    calloc.free(_result);
    calloc.free(_diagnostics);
    calloc.free(_phonation);
    _state = nullptr;
  }
}
