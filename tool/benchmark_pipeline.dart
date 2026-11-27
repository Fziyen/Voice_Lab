// Developer-only synthetic timing. No microphone, UI, files or voice data.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:voice_trainer/core/audio/audio_capture_service.dart';
import 'package:voice_trainer/core/audio/pcm16_buffer.dart';
import 'package:voice_trainer/core/dsp/analysis_worker.dart';

Future<void> main() async {
  const rate = 48000, channels = 2, frames = 2400;
  const warmup = 40, measured = 400;
  const format = CaptureFormat(rate, channels, 'Synthetic benchmark only');
  // Nine periods per batch: reusing these bytes is phase-continuous at 180 Hz.
  final data = ByteData(frames * channels * 2);
  for (var i = 0; i < frames; i++) {
    final phase = 2 * pi * 180 * i / rate;
    final value = (32768 * (0.24 * sin(phase) + 0.08 * sin(2 * phase))).round();
    for (var c = 0; c < channels; c++) {
      data.setInt16((i * channels + c) * 2, value, Endian.little);
    }
  }
  final bytes = data.buffer.asUint8List();
  final startup = Stopwatch()..start();
  final worker = await AnalysisWorker.create(format);
  startup.stop();
  final ingress = Pcm16Buffer(format);
  final ingressTimes = <double>[], workerTimes = <double>[];
  var pitchFrames = 0, spectra = 0, formantFrames = 0;
  var worstPitchError = 0.0;
  try {
    for (var block = 0; block < warmup + measured; block++) {
      final watch = Stopwatch()..start();
      // Odd fragments deliberately exercise interleaved channel boundaries.
      for (var offset = 0; offset < bytes.length; offset += 509) {
        if (ingress.add(
          Uint8List.sublistView(bytes, offset, min(offset + 509, bytes.length)),
        )) {
          throw StateError('Unexpected loss in bounded benchmark input');
        }
      }
      final batch = ingress.take()!;
      final ingressMs = watch.elapsedMicroseconds / 1000;
      watch.reset();
      final result = await worker.process(batch.bytes, batch.endTimeUs);
      final workerMs = watch.elapsedMicroseconds / 1000;
      if (block >= warmup) {
        ingressTimes.add(ingressMs);
        workerTimes.add(workerMs);
        if (result?.f0 != null) {
          pitchFrames++;
          worstPitchError = max(worstPitchError, (result!.f0! - 180).abs());
        }
        if (result?.spectrumDb.length == 513) spectra++;
        if (result?.formants != null) formantFrames++;
      }
    }
    if (pitchFrames != measured || spectra != measured || worstPitchError > 5) {
      throw StateError('Synthetic pitch/spectral sanity check failed');
    }
  } finally {
    ingress.clear();
    await worker.close();
  }
  Map<String, double> timing(List<double> values) {
    values.sort();
    return {
      'median_ms': values[values.length ~/ 2],
      'p95_ms': values[(values.length * 0.95).floor()],
      'maximum_ms': values.last,
    };
  }

  stdout.writeln(
    const JsonEncoder.withIndent('  ').convert({
      'scope':
          'Synthetic serial ingress + isolated PCM decoder/FFI/native DSP; '
          'excludes microphone, hardware buffering, timer cadence and UI paint. '
          'JIT host run; no real-time pacing or CPU/FPS claim.',
      'host': Platform.operatingSystem,
      'dart': Platform.version.split('\n').first,
      'sample_rate': rate,
      'channels': channels,
      'batch_ms': 50,
      'synthetic_f0_hz': 180,
      'warmup_batches': warmup,
      'measured_batches': measured,
      'worker_startup_ms': startup.elapsedMicroseconds / 1000,
      'ingress_snapshot': timing(ingressTimes),
      'worker_round_trip': timing(workerTimes),
      'available_pitch_frames': pitchFrames,
      'available_spectra': spectra,
      'formant_frames_unvalidated': formantFrames,
      'maximum_pitch_error_hz': worstPitchError,
    }),
  );
}
