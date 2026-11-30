import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/measurement_summary.dart';
import 'package:voice_trainer/app/review_keyboard_controls.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/core/models/analysis_frame.dart';
import 'package:voice_trainer/core/models/voice_preferences.dart';
import 'package:voice_trainer/features/live_analysis/analysis_view_source.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_controller.dart';
import 'package:voice_trainer/features/live_analysis/pitch_trace.dart';
import 'package:voice_trainer/features/onboarding/introduction_screen.dart';
import 'package:voice_trainer/features/onboarding/personal_goals_screen.dart';
import 'package:voice_trainer/features/practice_sessions/practice_preferences.dart';
import 'package:voice_trainer/features/practice_sessions/practice_session_controller.dart';
import 'package:voice_trainer/features/practice_sessions/practice_session_screen.dart';
import 'package:voice_trainer/features/practice_sessions/session_analysis.dart';
import 'package:voice_trainer/features/practice_sessions/session_models.dart';
import 'package:voice_trainer/features/practice_sessions/session_replay_controller.dart';
import 'package:voice_trainer/features/practice_sessions/session_repository.dart';
import 'package:voice_trainer/features/settings/recording_storage_screen.dart';
import 'package:voice_trainer/main.dart';

import 'practice_session_test.dart' show metadata, tone, FakeSessionPlayer;
import 'test_doubles.dart';
import 'ui_flow_test.dart' show EmptySessionRepository;
import 'voice_preferences_test.dart' show MemoryPreferencesStore;

class FixtureSource extends ChangeNotifier implements AnalysisViewSource {
  AnalysisFrame? frame = testFrame();
  @override
  AnalysisFrame? get current => frame;
  @override
  bool get active => frame != null;
  @override
  int? get timelineUs => null;
  @override
  double get historySeconds => 8;
  @override
  List<AnalysisFrame> get history => frame == null ? [] : [frame!];
  @override
  List<PitchTracePoint> get pitchTrace => [];
  void clear() {
    frame = null;
    notifyListeners();
  }
}

Future<void> pumpDiskUntil(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
  await tester.pump();
  expect(done(), true, reason: 'Disk-backed UI did not settle');
}

Future<void> closePractice(
  WidgetTester tester,
  PracticeSessionController c,
) async {
  var done = false;
  unawaited(c.discard().then((_) => done = true));
  await pumpDiskUntil(tester, () => done);
  done = false;
  unawaited(c.shutdown().then((_) => done = true));
  await pumpDiskUntil(tester, () => done);
  c.dispose();
}

void main() {
  test(
    'additive preference migration preserves existing targets and validates goals',
    () async {
      final original = VoicePreferences.forGoal(VoiceGoal.masculinize);
      final old = jsonDecode(original.encode()) as Map<String, dynamic>
        ..remove('practiceGoals');
      final migrated = VoicePreferences.decode(jsonEncode(old));
      expect(migrated.lower, 90);
      expect(migrated.practiceGoals, isEmpty);
      final selected = VoicePreferences.decode(
        migrated.withGoals([
          PracticeGoal.reading,
          PracticeGoal.resonance,
        ]).encode(),
      );
      expect(selected.practiceGoals, [
        PracticeGoal.reading,
        PracticeGoal.resonance,
      ]);
      expect(selected.lower, 90);
      expect(selected.appearance, original.appearance);
      expect(
        () => VoicePreferences.decode(
          jsonEncode({
            ...old,
            'practiceGoals': ['unknown'],
          }),
        ),
        throwsFormatException,
      );
      expect(
        () => VoicePreferences.decode(
          jsonEncode({...old, 'practiceGoals': 'reading'}),
        ),
        throwsFormatException,
      );
    },
  );
  test(
    'preferred modes survive cold load; old practice preferences gain defaults',
    () async {
      String? encoded;
      final p = PracticePreferences(write: (s) async => encoded = s)
        ..liveDisplay = SessionDisplay.reading
        ..replayDisplay = SessionDisplay.resonance;
      await p.save();
      final loaded = await PracticePreferences.load(read: () async => encoded);
      expect(loaded.liveDisplay, SessionDisplay.reading);
      expect(loaded.replayDisplay, SessionDisplay.resonance);
      final old = jsonDecode(encoded!) as Map<String, dynamic>
        ..remove('liveDisplay')
        ..remove('replayDisplay');
      expect(
        (await PracticePreferences.load(
          read: () async => jsonEncode(old),
        )).liveDisplay,
        SessionDisplay.all,
      );
      // Unknown or removed views (e.g. the old Vocal Weight view) fall back
      // to all graphs so sessions still open.
      for (final bad in [
        {'liveDisplay': 'unknown'},
        {'liveDisplay': 'weight'},
        {'replayDisplay': 'reading'},
      ]) {
        final p = await PracticePreferences.load(
          read: () async => jsonEncode({...old, ...bad}),
        );
        expect(p.liveDisplay, SessionDisplay.all);
        expect(p.replayDisplay, SessionDisplay.all);
      }
      final legacyMask = await PracticePreferences.load(
        read: () async => jsonEncode({...old, 'live': 15, 'replay': 8}),
      );
      expect(legacyMask.liveMask, 7);
      expect(legacyMask.replayMask, 0);
    },
  );
  testWidgets(
    'complete optional goals onboarding, persist, reopen and preserve personal target',
    (tester) async {
      final store = MemoryPreferencesStore();
      final capture = FakeCapture();
      final live = LiveAnalysisController(
        capture,
        processorFactory: (_) async => FakeProcessor(),
      );
      await tester.pumpWidget(
        VoiceLabApp(
          preferencesStore: store,
          microphonePermission: FakeMicrophonePermission(),
          controller: live,
          sessionRepository: EmptySessionRepository(),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(String label) async {
        await tester.ensureVisible(find.text(label));
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      await tap('Get started');
      await tap('Just exploring');
      await tap('Practise reading aloud');
      await tap('Explore resonance');
      for (var i = 0; i < 4; i++) {
        await tap('Continue');
      }
      await tap('Agree and enable microphone');
      await tap('Not now');
      await tap('Start practising');
      expect(
        (await store.load()).practiceGoals,
        containsAll([PracticeGoal.reading, PracticeGoal.resonance]),
      );
      expect((await store.load()).lower, isNull);
      expect(capture.streams, isEmpty);
      expect(find.text('Reading practice'), findsOneWidget);
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Reopen introduction'));
      await tester.tap(find.text('Reopen introduction'));
      await tester.pumpAndSettle();
      expect(find.text('Welcome to Voice Lab'), findsOneWidget);
      await tester.tap(find.text('Close introduction'));
      await tester.pumpAndSettle();
      expect(find.text('Welcome to Voice Lab'), findsNothing);
      expect(capture.streams, isEmpty);
      expect((await store.load()).practiceGoals.length, 2);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(live.shutdown);
      live.dispose();
    },
  );
  testWidgets('Just explore clears optional goals without forcing a target', (
    tester,
  ) async {
    List<PracticeGoal>? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: PersonalGoalsScreen(
          initial: const [PracticeGoal.pitch],
          onSave: (g) async => saved = g,
        ),
      ),
    );
    await tester.tap(find.text('Just explore'));
    await tester.pump();
    await tester.ensureVisible(find.text('Save goals'));
    await tester.tap(find.text('Save goals'));
    await tester.pumpAndSettle();
    expect(saved, isEmpty);
  });
  for (final size in [
    const Size(320, 640),
    const Size(640, 360),
    const Size(1440, 900),
  ]) {
    testWidgets('introduction fits $size at 3x text in both themes', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final theme in [VoiceLabTheme.light, VoiceLabTheme.dark]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            builder: (c, child) => MediaQuery(
              data: MediaQuery.of(c).copyWith(
                textScaler: const TextScaler.linear(3),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: IntroductionScreen(
              key: UniqueKey(),
              initial: const VoicePreferences(),
              microphonePermission: FakeMicrophonePermission(),
              onComplete: (_) async {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        // The button (or choice) that moves on from each page in turn.
        const advance = [
          'Get started',
          'Just exploring',
          'Continue',
          'Continue',
          'Continue',
          'Continue',
          'Agree and enable microphone',
          'Not now',
        ];
        for (var i = 0; i < advance.length; i++) {
          expect(tester.takeException(), isNull, reason: '$size / step $i');
          // Skipping is offered on the tour, never on the agreement.
          if (i == 0 || i == 7) {
            expect(
              find.text('Skip onboarding'),
              i == 0 ? findsOneWidget : findsNothing,
            );
          }
          await tester.ensureVisible(find.text(advance[i]));
          await tester.tap(find.text(advance[i]));
          await tester.pumpAndSettle();
        }
        expect(find.text('Start practising'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: '$size / done');
      }
    });
  }
  testWidgets('measurement snapshot is real, fixed and manually refreshed', (
    tester,
  ) async {
    final source = FixtureSource();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: MeasurementSummaryButton(source: source)),
      ),
    );
    await tester.tap(find.text('Inspect measurements'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Current pitch: 180.0 hertz'), findsOneWidget);
    source.clear();
    await tester.pump();
    expect(find.textContaining('Current pitch: 180.0 hertz'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Inspect measurements'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Pitch unavailable'), findsOneWidget);
    expect(find.textContaining('Microphone inactive'), findsOneWidget);
    source.dispose();
  });
  testWidgets(
    'review shortcuts act on controls but never consume editor keys',
    (tester) async {
      var toggles = 0, back = 0, forward = 0;
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReviewKeyboardControls(
              toggle: () => toggles++,
              backward: () => back++,
              forward: () => forward++,
              child: Column(
                children: [
                  TextField(focusNode: focus),
                  TextButton(
                    onPressed: () {},
                    child: const Text('Focus playback'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      Future<void> shortcut(LogicalKeyboardKey key) async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(key);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.pump();
      }

      await tester.tap(find.text('Focus playback'));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      // Focus a visible playback button explicitly, exactly as Tab would do.
      Focus.of(tester.element(find.text('Focus playback'))).requestFocus();
      await tester.pump();
      await shortcut(LogicalKeyboardKey.keyP);
      await shortcut(LogicalKeyboardKey.arrowLeft);
      await shortcut(LogicalKeyboardKey.arrowRight);
      expect([toggles, back, forward], [1, 1, 1]);
      focus.requestFocus();
      await tester.pump();
      await shortcut(LogicalKeyboardKey.keyP);
      await shortcut(LogicalKeyboardKey.arrowLeft);
      await shortcut(LogicalKeyboardKey.arrowRight);
      expect([toggles, back, forward], [1, 1, 1]);
    },
  );
  testWidgets(
    'Back asks before stopping capture; Continue keeps stream; Stop reviews',
    (tester) async {
      final root = await tester.runAsync(
        () => Directory.systemTemp.createTemp('m7-back-'),
      );
      final capture = FakeCapture();
      final c = PracticeSessionController(
        capture,
        SessionRepository(root!),
        processorFactory: (_) async => FakeProcessor(),
      )..consent = true;
      final p = PracticePreferences(write: (_) async {})
        ..liveDisplay = SessionDisplay.reading;
      await tester.pumpWidget(
        MaterialApp(
          home: PracticeSessionScreen(
            controller: c,
            preferences: const VoicePreferences().withAudioConsent(
              DateTime.utc(2026, 10, 19),
            ),
            practicePreferences: p,
            defaultText: 'Read at your own pace.',
            replayFactory: (path, session) => SessionReplayController(
              path,
              session,
              player: FakeSessionPlayer(),
              reader: (_, at, d, v) async =>
                  ReplayWindow(const [], null, const [], 0, d),
            ),
          ),
        ),
      );
      await tester.runAsync(c.start);
      await tester.pump();
      expect(
        find.byKey(const PageStorageKey('practice-reader')),
        findsOneWidget,
      );
      await tester.runAsync(() async {
        capture.stream.add(tone(48000));
        await c.writer!.drain();
      });
      await tester.tap(find.byTooltip('Leave practice session'));
      await tester.pumpAndSettle();
      expect(find.text('Recording in progress'), findsOneWidget);
      expect(capture.capturing, true);
      await tester.tap(find.text('Continue practice'));
      await tester.pumpAndSettle();
      expect(capture.capturing, true);
      expect(capture.streams.length, 1);
      await tester.tap(find.byTooltip('Leave practice session'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stop and Review'));
      for (
        var i = 0;
        i < 100 && (c.state != PracticeState.results || c.busy);
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
      }
      await tester.pump();
      expect(c.state, PracticeState.results);
      expect(capture.capturing, false);
      expect(c.session!.frames, 48000);
      await tester.pumpWidget(const SizedBox());
      var discarded = false, shutdown = false;
      unawaited(c.discard().then((_) => discarded = true));
      for (var i = 0; i < 100 && !discarded; i++) {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      expect(discarded, true);
      unawaited(c.shutdown().then((_) => shutdown = true));
      for (var i = 0; i < 100 && !shutdown; i++) {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      expect(shutdown, true);
      await tester.runAsync(() => root.delete(recursive: true));
      c.dispose();
    },
  );
  testWidgets(
    'practice permission denial offers explicit retry without a second session',
    (tester) async {
      final root = await tester.runAsync(
        () => Directory.systemTemp.createTemp('m7-denial-'),
      );
      final capture = FakeCapture()..denied = true;
      final c = PracticeSessionController(
        capture,
        SessionRepository(root!),
        processorFactory: (_) async => FakeProcessor(),
      )..consent = true;
      await tester.pumpWidget(
        MaterialApp(
          home: PracticeSessionScreen(
            controller: c,
            preferences: const VoicePreferences().withAudioConsent(
              DateTime.utc(2026, 10, 19),
            ),
            practicePreferences: PracticePreferences(write: (_) async {}),
            defaultText: 'Read',
          ),
        ),
      );
      await tester.runAsync(c.start);
      await tester.pumpAndSettle();
      expect(c.session, isNull);
      expect(find.text('Retry microphone'), findsOneWidget);
      capture.denied = false;
      await tester.tap(find.text('Retry microphone'));
      await pumpDiskUntil(
        tester,
        () => c.state == PracticeState.recording && !c.busy,
      );
      expect(c.state, PracticeState.recording);
      expect(capture.streams.length, 1);
      await tester.pumpWidget(const SizedBox());
      await closePractice(tester, c);
      await tester.runAsync(() => root.delete(recursive: true));
    },
  );
  testWidgets(
    'bulk deletion confirms, removes audio and analysis, keeps unrelated data',
    (tester) async {
      final root = await tester.runAsync(
        () => Directory.systemTemp.createTemp('m7-delete-'),
      );
      final repo = SessionRepository(root!);
      await tester.runAsync(() async {
        await repo.save(metadata(id: 'saved'));
        await repo.write(metadata(id: 'draft'));
        await File(
          '${repo.directory('saved', saved: true).path}/audio-fixture.wav',
        ).writeAsString('test-only');
        await File(
          '${repo.directory('saved', saved: true).path}/acoustics.bin',
        ).writeAsString('test-only');
        await File('${root.path}/unrelated-preference').writeAsString('kept');
      });
      await tester.pumpWidget(
        MaterialApp(home: RecordingStorageScreen(repository: repo)),
      );
      await pumpDiskUntil(
        tester,
        () => find.text('Delete all local practice data').evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete all local practice data'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect((await tester.runAsync(repo.list))!.length, 2);
      await tester.tap(find.text('Delete all local practice data'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await pumpDiskUntil(
        tester,
        () => find
            .text('No practice recordings to manage.')
            .evaluate()
            .isNotEmpty,
      );
      await tester.pumpAndSettle();
      expect(await tester.runAsync(repo.list), isEmpty);
      expect(
        await tester.runAsync(
          () => File('${root.path}/unrelated-preference').exists(),
        ),
        true,
      );
      await tester.runAsync(() => root.delete(recursive: true));
    },
  );
  testWidgets(
    'corrupt app preferences offer confirmed recovery without deleting recordings',
    (tester) async {
      final store = MemoryPreferencesStore()..encoded = '{broken';
      final live = LiveAnalysisController(
        FakeCapture(),
        processorFactory: (_) async => FakeProcessor(),
      );
      await tester.pumpWidget(
        VoiceLabApp(
          preferencesStore: store,
          controller: live,
          sessionRepository: EmptySessionRepository(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restore app preferences'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(store.encoded, '{broken');
      await tester.tap(find.text('Restore app preferences'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();
      expect(find.text('Welcome to Voice Lab'), findsOneWidget);
      expect((await store.load()).onboardingComplete, false);
      expect(live.active, false);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(live.shutdown);
      live.dispose();
    },
  );
  testWidgets(
    'system high contrast strengthens borders without changing goals',
    (tester) async {
      final store = MemoryPreferencesStore()
        ..encoded = const VoicePreferences(
          onboardingComplete: true,
        ).withAudioConsent(DateTime.utc(2026, 10, 19)).encode();
      tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(
            highContrast: true,
            disableAnimations: true,
          );
      addTearDown(
        tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final live = LiveAnalysisController(
        FakeCapture(),
        processorFactory: (_) async => FakeProcessor(),
      );
      await tester.pumpWidget(
        VoiceLabApp(
          preferencesStore: store,
          controller: live,
          sessionRepository: EmptySessionRepository(),
        ),
      );
      await tester.pumpAndSettle();
      final theme = Theme.of(
        tester.element(find.byKey(const ValueKey('home-greeting'))),
      );
      expect(theme.colorScheme.outlineVariant, theme.colorScheme.outline);
      expect(theme.colorScheme.onSurfaceVariant, theme.colorScheme.onSurface);
      expect(
        tester
            .widget<MaterialApp>(find.byType(MaterialApp))
            .themeAnimationDuration,
        Duration.zero,
      );
      expect((await store.load()).lower, isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(live.shutdown);
      live.dispose();
    },
  );
  testWidgets('reading controls fit a short window at 3x text', (tester) async {
    tester.view.physicalSize = const Size(640, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final c = PracticeSessionController(
      FakeCapture(),
      SessionRepository(Directory('/private/tmp/unused-reading-m7')),
      processorFactory: (_) async => FakeProcessor(),
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(3)),
          child: child!,
        ),
        home: PracticeSessionScreen(
          controller: c,
          preferences: const VoicePreferences().withAudioConsent(
            DateTime.utc(2026, 10, 19),
          ),
          practicePreferences: PracticePreferences(
            liveDisplay: SessionDisplay.reading,
            write: (_) async {},
          ),
          defaultText: 'A comfortable reading passage.',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Start recording'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(c.shutdown);
    c.dispose();
  });
}
