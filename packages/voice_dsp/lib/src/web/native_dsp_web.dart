import 'dart:typed_data';

import 'package:voice_io/wasm.dart';

import '../constants.dart';
import '../frames.dart';
import 'module.g.dart';

WasmModule? _module;

/// Compiles the WebAssembly engine. Call once before the first [NativeDsp];
/// without it the first engine compiles it synchronously.
Future<void> initVoiceDsp() async {
  _module ??= await WasmModule.load(wasmModuleBase64);
}

WasmModule get _dsp => _module ??= WasmModule.sync(wasmModuleBase64);

// Layouts of src/voice_dsp.h's structs on wasm32.
const _resultBytes = 2112, _diagnosticsBytes = 3624, _phonationBytes = 40;
const _bins = 513;

/// The browser's [NativeDsp]: the same C engine (src/voice_dsp.c) compiled to
/// WebAssembly, with the same API and results as the FFI one. Dispose is
/// idempotent; a disposed instance throws.
class NativeDsp {
  NativeDsp(
    int sampleRate, {
    double formantCeiling = 5000,
    int lpcOrder = 0,
    double lpcWindowMs = 50,
  }) : _m = _dsp {
    _state = _m.callPointer('vd_create_config', [
      sampleRate,
      formantCeiling,
      lpcOrder,
      lpcWindowMs,
    ]);
    if (_state == 0) {
      throw ArgumentError(
        'Unsupported sample rate/ceiling or allocation failed',
      );
    }
    _input = _m.calloc(8192 * 4);
    _result = _m.calloc(_resultBytes);
    _diagnostics = _m.calloc(_diagnosticsBytes);
    _phonation = _m.calloc(_phonationBytes);
  }
  final WasmModule _m;
  late int _state;
  late final int _input, _result, _diagnostics, _phonation;
  bool _disposed = false;
  void _check() {
    if (_disposed) throw StateError('DSP is disposed');
  }

  void reset() {
    _check();
    _m.callVoid('vd_reset', [_state]);
  }

  AnalysisFrame? process(Float32List mono, int endTimeUs) {
    _check();
    if (mono.isEmpty || mono.length > 8192) {
      throw ArgumentError('Frame count must be 1..8192');
    }
    Float32List.view(_m.buffer, _input, mono.length).setAll(0, mono);
    final code = _m.callInt('vd_process', [
      _state,
      _input,
      mono.length,
      I64(endTimeUs),
      _result,
    ]);
    if (code < 0) {
      throw ArgumentError(_m.string(_m.callPointer('vd_error', [code])));
    }
    if (code == 0) return null;
    final frame = phonation;
    final r = _m.bytes(_result, _resultBytes);
    int i32(int offset) => r.getInt32(offset, Endian.little);
    double f32(int offset) => r.getFloat32(offset, Endian.little);
    final flags = i32(28), f0 = f32(36);
    return AnalysisFrame(
      timestampUs: readInt64(r, 0),
      phonation: frame,
      sampleRate: i32(8),
      analysisRate: i32(12),
      frameSize: i32(16),
      hopSize: i32(20),
      fftSize: i32(24),
      flags: flags,
      rmsDb: f32(32),
      f0: f0 > 0 ? f0 : null,
      periodicity: f32(40),
      formants: flags & vdFormantsUnavailable == 0
          ? List.unmodifiable([f32(44), f32(48), f32(52)])
          : null,
      spectrumDb: List.unmodifiable(
        List.generate(_bins, (i) => f32(56 + 4 * i)),
      ),
    );
  }

  PhonationFrame? get phonation {
    _check();
    final code = _m.callInt('vd_copy_phonation', [_state, _phonation]);
    if (code == 0) return null;
    if (code < 0) throw StateError('Native phonation copy failed');
    final p = _m.bytes(_phonation, _phonationBytes);
    final mask = p.getInt32(8, Endian.little);
    double f32(int offset) => p.getFloat32(offset, Endian.little);
    double? value(int bit, double v) => mask & bit != 0 && v.isFinite ? v : null;
    final contrast = f32(32);
    return PhonationFrame(
      timestampUs: readInt64(p, 0),
      status: p.getInt32(12, Endian.little),
      harmonicCount: p.getInt32(16, Endian.little),
      h1H2Db: value(vdPhonationH1H2, f32(20)),
      tiltDbOctave: value(vdPhonationTilt, f32(24)),
      cppDb: value(vdPhonationCpp, f32(28)),
      harmonicContrastDb: mask != 0 && contrast.isFinite ? contrast : null,
    );
  }

  /// Latest complete native frame; call after process returns a ready result.
  /// Reset clears it. Every list is copied, and may safely outlive this engine.
  LpcDiagnostics? get diagnostics {
    _check();
    final code = _m.callInt('vd_copy_diagnostics', [_state, _diagnostics]);
    if (code == 0) return null;
    if (code < 0) throw StateError('Native diagnostics copy failed');
    final d = _m.bytes(_diagnostics, _diagnosticsBytes);
    int i32(int offset) => d.getInt32(offset, Endian.little);
    double f32(int offset) => d.getFloat32(offset, Endian.little);
    final coefficients = i32(24), envelope = i32(28), peaks = i32(32);
    return LpcDiagnostics(
      timestampUs: readInt64(d, 0),
      analysisRate: i32(8),
      order: i32(12),
      windowSamples: i32(16),
      status: i32(20),
      residualRatio: coefficients > 0
          ? d.getFloat64(40, Endian.little)
          : null,
      coefficients: List.unmodifiable(
        List.generate(
          coefficients,
          (i) => d.getFloat64(48 + 8 * i, Endian.little),
        ),
      ),
      envelopeDb: List.unmodifiable(
        List.generate(envelope, (i) => f32(200 + 4 * i)),
      ),
      peaks: List.unmodifiable(
        List.generate(
          peaks,
          (i) => LpcPeak(
            f32(3404 + 4 * i),
            f32(3476 + 4 * i),
            i32(3548 + 4 * i) != 0,
          ),
        ),
      ),
    );
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _m.callVoid('vd_destroy', [_state]);
    _m.free(_input);
    _m.free(_result);
    _m.free(_diagnostics);
    _m.free(_phonation);
    _state = 0;
  }
}
