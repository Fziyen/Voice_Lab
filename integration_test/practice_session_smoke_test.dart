// Opt-in REAL microphone practice session. Temporary real audio is written only
// after the opt-in test supplies its one-time local audio agreement, and deleted
// in finally.
// No human acoustic accuracy assertion, upload, corpus or permanent sample.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:voice_trainer/app/lab_select.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/core/audio/record_audio_capture_service.dart';
import 'package:voice_trainer/core/models/voice_preferences.dart';
import 'package:voice_trainer/core/security/recording_vault.dart';
import 'package:voice_trainer/features/practice_sessions/practice_preferences.dart';
import 'package:voice_trainer/features/practice_sessions/practice_session_controller.dart';
import 'package:voice_trainer/features/practice_sessions/practice_session_screen.dart';
import 'package:voice_trainer/features/practice_sessions/session_models.dart';
import 'package:voice_trainer/features/practice_sessions/session_repository.dart';
import 'package:voice_trainer/features/practice_sessions/session_results_view.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const enabled = bool.fromEnvironment('VOICE_LAB_PRACTICE_MIC_TEST');
  if (enabled) {
    setUpAll(() async {
      binding.reportData = {
        'practice_test_passed': false,
        'temporary_audio_written': false,
        'test_audio_deleted': false,
      };
      binding.platformDispatcher.semanticsEnabledTestValue = true;
      final watch = Stopwatch()..start();
      var ticks = 0;
      while (watch.elapsed < const Duration(seconds: 30)) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        ticks = binding.lifecycleState == AppLifecycleState.resumed
            ? ticks + 1
            : 0;
        if (ticks >= 10) return;
      }
      throw StateError(
        'Test window must stay foregrounded; no audio requested.',
      );
    });
    tearDownAll(binding.platformDispatcher.clearSemanticsEnabledTestValue);
  }
  testWidgets(
    'real recording survives views, pause, results, seeking and saved reload',
    (tester) async {
      final directory = await Directory.systemTemp.createTemp(
        'voice-practice-hardware-',
      );
      // The real recording key from the device's Keystore/Keychain.
      await RecordingVault.load();
      final repo = SessionRepository(directory),
          c = PracticeSessionController(RecordAudioCaptureService(), repo);
      final prefs = PracticePreferences(write: (_) async {});
      try {
        await tester.pumpWidget(
          MaterialApp(
            theme: VoiceLabTheme.dark,
            home: PracticeSessionScreen(
              controller: c,
              preferences: const VoicePreferences().withAudioConsent(
                DateTime.now(),
              ),
              practicePreferences: prefs,
              defaultText: await PracticePreferences.defaultText(),
            ),
          ),
        );
        Future<void> until(
          bool Function() condition,
          String reason, {
          int seconds = 20,
        }) async {
          final watch = Stopwatch()..start();
          while (!condition() && watch.elapsed < Duration(seconds: seconds)) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          expect(
            condition(),
            true,
            reason: '$reason (${c.state.name}: ${c.error ?? c.live.message})',
          );
        }

        expect(find.byType(CheckboxListTile), findsNothing);
        await tester.tap(find.text('Start recording'));
        await until(
          () => c.state == PracticeState.recording,
          'Microphone start',
        );
        await until(
          () => c.durationUs >= 1000000 && c.live.current != null,
          'Real PCM and native data',
        );
        await tester.tap(find.byTooltip('Leave practice session'));
        await tester.pumpAndSettle();
        expect(find.text('Recording in progress'), findsOneWidget);
        expect(c.live.active, true);
        await tester.tap(find.text('Continue practice'));
        await tester.pumpAndSettle();
        expect(c.live.active, true);
        final rate = c.session!.rate, channels = c.session!.channels;
        binding.reportData!['temporary_audio_written'] = true;
        final id = c.session!.id;
        for (final label in [
          'Pitch',
          'Resonance',
          'Vocal Weight',
          'Spectrogram',
          'Reading',
          'All graphs',
          'Custom',
        ]) {
          await tester.tap(find.byType(LabSelect<SessionDisplay>));
          await tester.pumpAndSettle();
          await tester.tap(find.text(label).last);
          await tester.pump();
          expect(c.state, PracticeState.recording);
          expect(c.session!.id, id);
        }
        await tester.tap(find.text('Pause recording'));
        await until(
          () => c.state == PracticeState.paused,
          'Pause releases input',
        );
        final paused = c.durationUs;
        await tester.pump(const Duration(milliseconds: 500));
        expect(c.durationUs, paused);
        await tester.tap(find.text('Resume recording'));
        await until(() => c.state == PracticeState.recording, 'Resume input');
        await until(
          () => c.durationUs >= paused + 1000000,
          'Additional real PCM',
        );
        await tester.tap(find.text('Stop recording'));
        await until(
          () => c.state == PracticeState.results,
          'Final real audio analysis',
        );
        expect(c.live.active, false);
        expect(c.session!.summary!['rows'], greaterThan(0));
        expect(c.session!.segments.length, greaterThanOrEqualTo(2));
        expect(find.text('Practice session results'), findsOneWidget);
        await tester.ensureVisible(find.text('Inspect measurements'));
        await tester.tap(find.text('Inspect measurements'));
        await tester.pumpAndSettle();
        expect(find.text('Measurement snapshot'), findsOneWidget);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Play'));
        await until(
          () => find.text('Pause playback').evaluate().isNotEmpty,
          'Native audio playback',
        );
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.byTooltip('Forward 15 seconds'));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.byTooltip('Rewind 15 seconds'));
        await tester.pump(const Duration(milliseconds: 300));
        if (find.text('Play').evaluate().isNotEmpty) {
          await tester.tap(find.text('Play'));
          await tester.pump(const Duration(milliseconds: 300));
        }
        await tester.tap(find.text('Pause playback'));
        await tester.pump(const Duration(milliseconds: 300));
        final replay = tester
            .widget<SessionResultsView>(find.byType(SessionResultsView))
            .replay;
        await replay.seek(1000000);
        await tester.pump();
        expect(replay.history, isNotEmpty);
        expect(c.live.active, false);
        await tester.ensureVisible(find.text('Save Session'));
        await tester.pump();
        await tester.tap(find.text('Save Session'));
        await until(() => c.saved, 'Explicit Save Session');
        final reloaded = await repo.load(id, saved: true);
        expect(reloaded.durationUs, c.session!.durationUs);
        expect(reloaded.categories.lower, c.session!.categories.lower);
        expect(
          await File(
            '${repo.directory(id, saved: true).path}/acoustics.bin',
          ).exists(),
          true,
        );
        binding.reportData!.addAll({
          'practice_test_passed': true,
          'delivered_rate': rate,
          'delivered_channels': channels,
          'recorded_frames': reloaded.frames,
          'duration_us': reloaded.durationUs,
          'segments': reloaded.segments.length,
          'analysis_rows': reloaded.summary!['rows'],
          'capture_active_at_results': c.live.active,
          'safe_navigation_passed': true,
          'measurement_snapshot_passed': true,
          'permanent_audio_retained': false,
        });
        await tester.pumpWidget(const SizedBox.shrink());
      } finally {
        await c.shutdown();
        c.dispose();
        await directory.delete(recursive: true);
        binding.reportData!['test_audio_deleted'] = !await directory.exists();
      }
    },
    skip: !enabled,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
