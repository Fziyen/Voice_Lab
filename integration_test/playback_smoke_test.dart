// Opt-in local playback: temporary SYNTHETIC PCM only, microphone never opened.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:voice_trainer/core/audio/audio_capture_service.dart';
import 'package:voice_trainer/core/audio/local_playback_service.dart';
import 'package:voice_trainer/features/reference_samples/reference_take.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const enabled = bool.fromEnvironment('VOICE_LAB_PLAYBACK_TEST');
  testWidgets(
    'native saved-file playback completes and Stop releases player',
    (tester) async {
      final root = await Directory.systemTemp.createTemp(
        'voice-synthetic-playback-only-',
      );
      final player = AudioplayersLocalPlayback();
      addTearDown(() async {
        await player.dispose();
        await root.delete(recursive: true);
      });
      const rate = 48000;
      final pcm = Uint8List(rate * 2 * 3);
      final view = ByteData.sublistView(pcm);
      for (var i = 0; i < rate * 3; i++) {
        // Quiet 180 Hz tone with 50ms fades; synthetic test, no human reference.
        final fade = math.min(
          1.0,
          math.min(i, rate * 3 - i - 1) / (rate * .05),
        );
        view.setInt16(
          i * 2,
          (1500 * fade * math.sin(2 * math.pi * 180 * i / rate)).round(),
          Endian.little,
        );
      }
      final file = File('${root.path}/synthetic-only.wav');
      await file.writeAsBytes(
        pcmWave(pcm, const CaptureFormat(rate, 1, 'SYNTHETIC TEST ONLY')),
      );
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Text('Synthetic local playback test • Microphone off'),
          ),
        ),
      );
      var completions = 0;
      final subscription = player.completed.listen((_) => completions++);
      addTearDown(subscription.cancel);
      await player.play(file.path);
      final watch = Stopwatch()..start();
      while (completions == 0 && watch.elapsed < const Duration(seconds: 12)) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        completions,
        1,
        reason: 'Real native completion event for local PCM16 WAV',
      );
      await player.play(file.path);
      await tester.pump(const Duration(milliseconds: 200));
      await player.stop();
      await tester.pump(const Duration(milliseconds: 3500));
      expect(
        completions,
        1,
        reason: 'Stopped playback must not report later completion',
      );
      binding.reportData = {
        'local_file_playback': true,
        'completion_observed': true,
        'stop_checked': true,
        'synthetic_only': true,
        'microphone_opened': false,
        'audible_output_manually_confirmed': false,
      };
      debugPrint('LOCAL_PLAYBACK_SMOKE: ${binding.reportData}');
      await tester.pumpWidget(const SizedBox());
    },
    skip: !enabled,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
