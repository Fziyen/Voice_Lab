// REAL microphone integration test. Explicit opt-in required; never saves PCM.
// Does not establish calibrated pitch/formant accuracy or OS-revocation support.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/core/audio/record_audio_capture_service.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_controller.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_screen.dart';
import 'package:voice_trainer/features/reference_samples/reference_capture_controller.dart';
import 'package:voice_trainer/features/reference_samples/reference_files.dart';
import 'package:voice_trainer/features/reference_samples/reference_sample_store.dart';
import 'package:voice_trainer/features/reference_samples/reference_samples_screen.dart';
import 'package:voice_trainer/features/reference_samples/reference_take.dart';

/// This hardware smoke must never persist real input, even accidentally.
class NoWriteReferenceStore implements ReferenceSampleStore {
  @override
  Future<ReferenceFiles> readFiles(String id) =>
      throw StateError('No reads in microphone smoke test');
  @override
  Future<List<SavedReferenceSample>> list() =>
      LocalReferenceSampleStore().list();
  @override
  Future<SavedReferenceSample> save(
    ReferenceTake take, {
    required bool Function() cancelled,
  }) => throw StateError('Hardware smoke must not save real PCM');
  @override
  Future<void> delete(String id) =>
      throw StateError('Hardware smoke must not delete files');
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const enabled = bool.fromEnvironment('VOICE_LAB_MIC_TEST');
  if (enabled) {
    // Keep accessibility enabled before each test's handle-count snapshot.
    // Native accessibility inspection during a desktop run may otherwise
    // enable the platform-owned handle mid-test and look like a leaked handle.
    // This does not suppress leak verification or substitute microphone data.
    setUpAll(() async {
      binding.reportData = {
        'live_test_passed': false,
        'reference_test_passed': false,
        'raw_audio_saved': false,
      };
      binding.platformDispatcher.semanticsEnabledTestValue = true;
      if (Platform.isMacOS) {
        debugPrint('MIC_SMOKE_SETUP: activate the test window; capture is off');
        final watch = Stopwatch()..start();
        var resumedTicks = 0;
        // Real timer polling, not pump(): a hidden Mac window may not render
        // the frame that pump waits for. Never request input while hidden.
        while (watch.elapsed < const Duration(seconds: 30)) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          resumedTicks = binding.lifecycleState == AppLifecycleState.resumed
              ? resumedTicks + 1
              : 0;
          if (resumedTicks >= 10) return;
        }
        throw StateError(
          'Mac test window did not stay active. Activate it and rerun; no capture was requested.',
        );
      }
    });
    tearDownAll(binding.platformDispatcher.clearSemanticsEnabledTestValue);
  }
  testWidgets(
    'real PCM, charts, Stop/restart, navigation and lifecycle clearing',
    (tester) async {
      final controller = LiveAnalysisController(RecordAudioCaptureService());
      addTearDown(() async {
        await controller.shutdown();
        controller.dispose();
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: VoiceLabTheme.dark,
          home: LiveAnalysisScreen(controller: controller),
        ),
      );
      Future<void> until(
        bool Function() condition,
        String reason, {
        int seconds = 15,
      }) async {
        final watch = Stopwatch()..start();
        while (!condition() && watch.elapsed < Duration(seconds: seconds)) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(
          condition(),
          isTrue,
          reason: '$reason (${controller.state.name}: ${controller.message})',
        );
      }

      Future<void> start() async {
        await tester.tap(find.text('Start'));
        await until(
          () =>
              controller.current != null ||
              controller.state == CaptureState.denied ||
              controller.state == CaptureState.error,
          'Waiting for real native results',
        );
        expect(controller.active, isTrue, reason: controller.message);
        expect(controller.format?.sampleRate, 48000);
        expect(controller.format?.channels, 1);
        final frame = controller.current!;
        expect(frame.spectrumDb.length, 513);
        expect(frame.spectrumDb.every((v) => v.isFinite), isTrue);
        expect(frame.rmsDb.isFinite, isTrue);
        expect(frame.sampleRate, controller.format!.sampleRate);
      }

      void cleared() {
        expect(controller.active, isFalse);
        expect(controller.current, isNull);
        expect(controller.history, isEmpty);
        expect(controller.pitchTrace, isEmpty);
      }

      await start();
      await until(
        () => controller.history.length >= 20,
        'Need distinct display snapshots',
      );
      final firstSessionSnapshots = controller.history.length;
      expect(controller.history.length, lessThanOrEqualTo(180));
      await tester.tap(find.byTooltip('Expand pitch graph'));
      await tester.pump();
      expect(controller.active, isTrue);
      await tester.tap(find.byTooltip('Exit expanded pitch graph'));
      await tester.pump();
      await tester.tap(find.text('Stop'));
      await until(
        () => controller.state == CaptureState.stopped,
        'Stop releases capture',
      );
      cleared();
      await start();
      await tester.tap(find.text('Vowels'));
      await until(
        () => controller.state == CaptureState.stopped,
        'Navigation releases capture',
      );
      cleared();
      await start();
      // Framework notification tests our lifecycle handler; does NOT simulate
      // actual OS sleep, route removal or permission revocation.
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await until(
        () => controller.state == CaptureState.stopped,
        'Inactive releases capture',
      );
      cleared();
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 500));
      cleared(); // Foreground never restarts recording automatically.
      binding.reportData = {
        'live_test_passed': true,
        'reference_test_passed': false,
        'platform': Platform.operatingSystem,
        'os': Platform.operatingSystemVersion,
        'sample_rate': 48000,
        'channels': 1,
        'first_session_snapshots': firstSessionSnapshots,
        'raw_audio_saved': false,
        'calibrated_acoustics': false,
        'lifecycle_notification':
            'framework-injected, not actual OS background',
      };
      debugPrint('REAL_MIC_SMOKE: ${binding.reportData}');
      await tester.pumpWidget(const SizedBox());
    },
    skip: !enabled,
    timeout: const Timeout(Duration(minutes: 3)),
  );
  testWidgets(
    'real reference uses first-run agreement, reviews then discards; no disk writes',
    (tester) async {
      final lifecycle = AppLifecycleListener(
        onStateChange: (state) =>
            debugPrint('REFERENCE_SMOKE_LIFECYCLE: ${state.name}'),
      );
      addTearDown(lifecycle.dispose);
      final controller = ReferenceCaptureController(
        RecordAudioCaptureService(),
        NoWriteReferenceStore(),
        audioConsentAcceptedAt: DateTime.now().toUtc(),
      );
      addTearDown(() async {
        await controller.shutdown();
        controller.dispose();
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: VoiceLabTheme.dark,
          home: ReferenceSamplesScreen(controller: controller),
        ),
      );
      // Explicit test opt-in supplies the accepted setup agreement; settle focus
      // before the separate Record action opens the microphone.
      await tester.pump(const Duration(seconds: 1));
      expect(controller.canRecord, true);
      expect(find.byType(CheckboxListTile), findsNothing);
      String? requestedInputId;
      if (controller.inputSelectionSupported) {
        await tester.ensureVisible(find.text('Capture setup (optional)'));
        await tester.tap(find.text('Capture setup (optional)'));
        await tester
            .pumpAndSettle(); // Finish expansion before scroll/hit testing.
        await tester.ensureVisible(find.text('List microphones'));
        await tester.tap(find.text('List microphones'));
        expect(controller.listingInputs, isTrue);
        final listingWatch = Stopwatch()..start();
        while (controller.listingInputs &&
            listingWatch.elapsed < const Duration(seconds: 15)) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(
          controller.inputs,
          isNotEmpty,
          reason:
              '${controller.inputMessage}; lifecycle=${binding.lifecycleState?.name}',
        );
        requestedInputId = controller.inputs.first.id;
        controller.selectInputId(requestedInputId);
        controller.setSetup(
          microphone: 'Hardware smoke only; no persisted take',
        );
        await tester.pump();
      }
      await tester.ensureVisible(find.text('Record vowel'));
      await tester.tap(find.text('Record vowel'));
      final watch = Stopwatch()..start();
      while (controller.seconds < 3 &&
          controller.state != ReferenceCaptureState.error &&
          watch.elapsed < const Duration(seconds: 15)) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        controller.seconds,
        greaterThanOrEqualTo(3),
        reason: controller.message,
      );
      await tester.ensureVisible(find.text('Stop take'));
      await tester.tap(find.text('Stop take'));
      await controller.stop();
      await tester.pump();
      expect(controller.take, isNotNull, reason: controller.message);
      expect(controller.loadingSamples, false);
      expect(
        controller.storageError,
        isNull,
        reason: 'Real application-support directory lookup must succeed',
      );
      expect(controller.take!.format.sampleRate, 48000);
      expect(controller.take!.format.channels, 1);
      final diagnostics = controller.take!.format.diagnostics!;
      expect(diagnostics.requestedInput?.id, requestedInputId);
      expect(diagnostics.toJson()['actual_input'], isNull);
      expect(diagnostics.toJson()['hardware_sample_rate'], isNull);
      expect(controller.take!.seconds, inInclusiveRange(3, 6));
      expect(
        controller.take!.summary.peaks.every(
          (v) => v.isFinite && v >= 0 && v <= 1,
        ),
        true,
      );
      final frames = controller.take!.pcm.length ~/ 2;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await controller.discard();
      await tester.pump();
      expect(controller.take, isNull);
      expect(controller.seconds, 0);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(controller.recording, false);
      debugPrint(
        'REAL_REFERENCE_SMOKE: sample_rate=48000 channels=1 frames=$frames input_selected=${requestedInputId != null} raw_audio_saved=false accuracy_validated=false actual_route_verified=false',
      );
      binding.reportData!.addAll({
        'reference_test_passed': true,
        'reference_frames': frames,
        'raw_audio_saved': false,
        'accuracy_validated': false,
        'actual_route_verified': false,
      });
      await tester.pumpWidget(const SizedBox());
    },
    skip: !enabled,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
