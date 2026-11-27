// Explicit test-only generated PCM. Never imported by the production app.
// Profile native worker + actual painters; no microphone or recording writes.
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' show FrameTiming;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/core/audio/audio_capture_service.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_controller.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_screen.dart';

class SyntheticRenderCapture implements AudioCaptureService {
  StreamController<Uint8List>? _stream;
  Timer? _timer;
  int _block = 0;
  final _harmonic = syntheticPcm(false), _vowel = syntheticPcm(true);
  @override
  Future<CaptureSession> start() async {
    _stream = StreamController<Uint8List>.broadcast();
    _timer = Timer.periodic(const Duration(milliseconds: 20), (_) {
      final pcm = (_block ~/ 200).isEven ? _harmonic : _vowel;
      final offset = (_block++ % 50) * 1920;
      _stream!.add(Uint8List.sublistView(pcm, offset, offset + 1920));
    });
    return CaptureSession(
      const CaptureFormat(
        48000,
        1,
        'SYNTHETIC render benchmark; no microphone',
      ),
      _stream!.stream,
    );
  }

  @override
  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    await _stream?.close();
    _stream = null;
  }

  @override
  Future<void> dispose() => stop();
}

// Test-only 1-second periodic sources, prepared outside timed processing.
Uint8List syntheticPcm(bool vowel) {
  final samples = List<double>.filled(48000, 0);
  final states = List.generate(3, (_) => [0.0, 0.0]);
  final radius = exp(-pi * 90 / 48000);
  final coefficients = [
    700,
    1100,
    2500,
  ].map((f) => 2 * radius * cos(2 * pi * f / 48000)).toList();
  var peak = 0.0;
  for (var i = 0; i < samples.length; i++) {
    final phase = 2 * pi * 180 * i / 48000;
    var value = sin(phase) + .4 * sin(2 * phase);
    if (vowel) {
      value = i % 400 == 0 ? 1 : 0;
      for (var k = 0; k < 3; k++) {
        value +=
            coefficients[k] * states[k][0] - radius * radius * states[k][1];
        states[k][1] = states[k][0];
        states[k][0] = value;
      }
    }
    samples[i] = value;
    peak = max(peak, value.abs());
  }
  final data = ByteData(samples.length * 2);
  for (var i = 0; i < samples.length; i++) {
    data.setInt16(
      i * 2,
      (samples[i] / peak * .7 * 32767).round(),
      Endian.little,
    );
  }
  return data.buffer.asUint8List();
}

Map<String, Object?> statistics(List<double> values) {
  if (values.isEmpty) return {'n': 0};
  final sorted = [...values]..sort();
  return {
    'n': values.length,
    'mean': values.reduce((a, b) => a + b) / values.length,
    'median': sorted.length.isEven
        ? (sorted[sorted.length ~/ 2 - 1] + sorted[sorted.length ~/ 2]) / 2
        : sorted[sorted.length ~/ 2],
    'p95': sorted[(sorted.length * .95).ceil() - 1],
    'max': sorted.last,
  };
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // Default live-test policy suppresses frames between explicit pumps.
  // Measure normal scheduled rendering rather than a pump-driven fixture.
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  const enabled = bool.fromEnvironment('VOICE_LAB_RENDER_TEST');
  testWidgets(
    'profile synthetic paced DSP and analysis painters; no mic',
    (tester) async {
      if (!kProfileMode) throw StateError('Run with flutter drive --profile');
      binding.reportData = {
        'synthetic_only': true,
        'microphone_used': false,
        'raw_audio_saved': false,
        'build_mode': 'profile',
        'os': Platform.operatingSystemVersion,
        'scope': 'software timings; excludes physical microphone/OS buffering',
      };
      final activation = Stopwatch()..start();
      while (binding.lifecycleState != AppLifecycleState.resumed &&
          activation.elapsed < const Duration(seconds: 30)) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      if (binding.lifecycleState != AppLifecycleState.resumed) {
        throw StateError(
          'Profile window not active; no synthetic stream started',
        );
      }
      final controller = LiveAnalysisController(SyntheticRenderCapture());
      addTearDown(() async {
        await controller.shutdown();
        controller.dispose();
      });
      await tester.pumpWidget(
        MaterialApp(
          title: 'Voice Lab SYNTHETIC performance test',
          theme: VoiceLabTheme.dark,
          home: LiveAnalysisScreen(controller: controller),
        ),
      );
      await controller.start();
      final processing = <double>[], ages = <double>[], intervals = <double>[];
      final watch = Stopwatch()..start();
      var previous = 0, lastNative = -1;
      void observe() {
        final frame = controller.current;
        if (frame == null || frame.timestampUs == lastNative) return;
        lastNative = frame.timestampUs;
        if (processing.length >= 256) return;
        processing.add(controller.processingMs);
        ages.add(controller.publicationAgeMs);
        if (previous > 0) {
          intervals.add((watch.elapsedMicroseconds - previous) / 1000);
        }
        previous = watch.elapsedMicroseconds;
      }

      controller.addListener(observe);
      final frameTimings = <FrameTiming>[];
      var timingsRegistered = false;
      void timings(List<FrameTiming> values) {
        frameTimings.addAll(values.take(2048 - frameTimings.length));
      }

      try {
        // Flush prior frames. Direct engine callbacks do not require VM-service
        // client networking inside the sandboxed app. GC/CPU/RSS not measured.
        await Future<void>.delayed(const Duration(seconds: 2));
        binding.addTimingsCallback(timings);
        timingsRegistered = true;
        await Future<void>.delayed(const Duration(seconds: 8));
        binding.removeTimingsCallback(timings);
        timingsRegistered = false;
        binding.reportData!.addAll({
          'native_worker_roundtrip_ms': statistics(processing),
          'software_publication_age_ms': statistics(ages),
          'publication_interval_ms': statistics(intervals),
          'dropped_batches': controller.droppedBatches,
          'retained_snapshots': controller.history.length,
          'fixtures':
              'harmonic180 and synthetic all-pole a120, alternating every 4 seconds',
          'frame_timing_scope':
              'callbacks delivered during 8-second window after 2-second flush; capped at 2048, no GC/CPU/RSS or physical latency',
          'frame_build_ms': statistics(
            frameTimings
                .map((f) => f.buildDuration.inMicroseconds / 1000)
                .toList(),
          ),
          'frame_raster_ms': statistics(
            frameTimings
                .map((f) => f.rasterDuration.inMicroseconds / 1000)
                .toList(),
          ),
          'frame_total_span_ms': statistics(
            frameTimings.map((f) => f.totalSpan.inMicroseconds / 1000).toList(),
          ),
          'frames_over_16_667ms_build_or_raster': frameTimings
              .where(
                (f) =>
                    f.buildDuration.inMicroseconds > 16667 ||
                    f.rasterDuration.inMicroseconds > 16667,
              )
              .length,
          'retained_valid_formant_snapshots': controller.history
              .where((f) => f.formants != null)
              .length,
        });
        expect(frameTimings.length, greaterThan(20));
        expect(controller.history.length, lessThanOrEqualTo(180));
        expect(processing.length, greaterThan(50));
        expect(controller.history.any((f) => f.formants != null), true);
      } finally {
        if (timingsRegistered) binding.removeTimingsCallback(timings);
        controller.removeListener(observe);
        await controller.stop();
      }
      await tester.pumpWidget(const SizedBox());
    },
    skip: !enabled,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
