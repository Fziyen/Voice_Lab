// Regenerates the README screenshots in docs/screenshots from the real app.
// No microphone: a synthetic voice (analysed by the real native engine) and
// in-memory demo sessions stand in for a person.
//
// Run:
//   VOICE_LAB_FONT_DIR=<flutter>/bin/cache/artifacts/material_fonts \
//     flutter test tool/readme_screenshots_test.dart
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/lab_select.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/core/models/voice_preferences.dart';
import 'package:voice_trainer/core/security/recording_vault.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_controller.dart';
import 'package:voice_trainer/features/onboarding/introduction_screen.dart';
import 'package:voice_trainer/features/practice_sessions/practice_preferences.dart';
import 'package:voice_trainer/features/practice_sessions/practice_session_controller.dart';
import 'package:voice_trainer/features/practice_sessions/practice_session_screen.dart';
import 'package:voice_trainer/features/practice_sessions/session_analysis.dart';
import 'package:voice_trainer/features/practice_sessions/session_models.dart';
import 'package:voice_trainer/features/practice_sessions/session_replay_controller.dart';
import 'package:voice_trainer/features/practice_sessions/session_repository.dart';
import 'package:voice_trainer/features/practice_sessions/streaming_session_writer.dart';
import 'package:voice_trainer/features/reminders/reminder_service.dart';
import 'package:voice_trainer/main.dart';
import '../test/first_run_consent_test.dart' show FixtureMicrophonePermission;
import '../test/practice_session_test.dart' show FakeSessionPlayer;
import '../test/reminders_test.dart' show FakeNotifier;
import '../test/test_doubles.dart';
import '../test/voice_preferences_test.dart' show MemoryPreferencesStore;
import 'redesign_preview_test.dart'
    show ReplayProcessor, SyntheticHistory, syntheticSpeech, syntheticSpeechPcm;

const _phone = Size(390, 844), _desktop = Size(1440, 960);
const _out = 'docs/screenshots';
final _consent = DateTime.utc(2026, 10, 19);

void _viewport(WidgetTester tester, Size logical, double ratio) {
  tester.view.physicalSize = logical * ratio;
  tester.view.devicePixelRatio = ratio;
}

Future<void> _shot(
  WidgetTester tester,
  GlobalKey key,
  String name, {
  bool settle = true,
}) async {
  if (settle) await tester.pump(const Duration(milliseconds: 500));
  expect(tester.takeException(), isNull, reason: name);
  final ratio = tester.view.devicePixelRatio;
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: ratio);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$_out/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
  debugPrint('Rendered $name');
}

void main() {
  setUpAll(() async {
    final root = Platform.environment['VOICE_LAB_FONT_DIR'];
    if (root == null) {
      throw StateError('Set VOICE_LAB_FONT_DIR to SDK material_fonts');
    }
    for (final (family, names) in [
      (
        'Roboto',
        ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf'],
      ),
      ('MaterialIcons', ['MaterialIcons-Regular.otf']),
    ]) {
      final loader = FontLoader(family);
      for (final name in names) {
        loader.addFont(
          File('$root/$name').readAsBytes().then(ByteData.sublistView),
        );
      }
      await loader.load();
    }
    await (FontLoader('DM Serif Display')..addFont(
          File(
            'assets/fonts/DMSerifDisplay-Regular.ttf',
          ).readAsBytes().then(ByteData.sublistView),
        ))
        .load();
    // Recordings are always encrypted: give this run its own key.
    // ignore: invalid_use_of_visible_for_testing_member
    RecordingVault.useKey(VaultKey.random());
    Directory(_out).createSync(recursive: true);
  });
  testWidgets('home, live, pitch match, settings and history', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final speech = (await tester.runAsync(syntheticSpeech))!;
    for (final (label, size, ratio, appearance) in [
      ('light', _phone, 2.0, AppAppearance.light),
      ('dark', _phone, 2.0, AppAppearance.dark),
      ('desktop', _desktop, 1.0, AppAppearance.dark),
    ]) {
      _viewport(tester, size, ratio);
      final capture = FakeCapture(), key = GlobalKey();
      final controller = LiveAnalysisController(
        capture,
        processorFactory: (_) async => ReplayProcessor(speech),
      );
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: VoiceLabApp(
            controller: controller,
            sessionRepository: SyntheticHistory(),
            preferencesStore: MemoryPreferencesStore()
              ..encoded = VoicePreferences(
                onboardingComplete: true,
                goal: VoiceGoal.feminize,
                appearance: appearance,
                lower: 165,
                upper: 220,
              ).withAudioConsent(_consent).encode(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      Future<void> go(int destination) async {
        final rail = find.byType(NavigationRail);
        if (rail.evaluate().isNotEmpty) {
          tester.widget<NavigationRail>(rail).onDestinationSelected!(
            destination,
          );
        } else {
          await tester.tap(find.byType(NavigationDestination).at(destination));
        }
        await tester.pumpAndSettle();
      }

      // End on a moment of voiced speech, not a pause.
      final voicedEnd = speech.lastIndexWhere(
        (b) => b.isNotEmpty && b.last.f0 != null && !b.last.silent,
        speech.length - 10,
      );
      Future<void> speak() async {
        await tester.tap(find.text('Start'));
        await tester.pump();
        for (var i = 0; i <= voicedEnd; i++) {
          capture.stream.add(Uint8List(4800));
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      // Let the microphone finish stopping before the next screen.
      Future<void> stop() async {
        await tester.tap(find.text('Stop'));
        for (
          var i = 0;
          i < 10 && controller.state != CaptureState.stopped;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      switch (label) {
        case 'light':
          await _shot(tester, key, 'home-light');
          await go(1);
          await speak();
          await _shot(tester, key, 'live-light');
          await stop();
          await tester.tap(find.text('Pitch match'));
          await _shot(tester, key, 'pitch-match');
          await go(3);
          await _shot(tester, key, 'settings');
        case 'dark':
          await _shot(tester, key, 'home-dark');
        case 'desktop':
          await go(1);
          await speak();
          await _shot(tester, key, 'desktop-live-dark');
          await stop();
          await go(2);
          await tester.runAsync(() => Future<void>.delayed(Duration.zero));
          await tester.pump();
          await _shot(tester, key, 'desktop-history');
      }
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(controller.shutdown);
      controller.dispose();
    }
  });

  testWidgets('practice recording, display menu and reading', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final speech = (await tester.runAsync(syntheticSpeech))!;
    final text = (await tester.runAsync(PracticePreferences.defaultText))!;
    for (final dark in [false, true]) {
      _viewport(tester, _phone, 2);
      final root = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('voice-readme-practice-'),
      ))!;
      final capture = FakeCapture(), key = GlobalKey();
      final c = PracticeSessionController(
        capture,
        SessionRepository(root),
        processorFactory: (_) async => ReplayProcessor(speech),
      );
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            theme: dark ? VoiceLabTheme.dark : VoiceLabTheme.light,
            debugShowCheckedModeBanner: false,
            home: PracticeSessionScreen(
              controller: c,
              preferences: const VoicePreferences(
                goal: VoiceGoal.feminize,
                lower: 165,
                upper: 220,
              ).withAudioConsent(_consent),
              practicePreferences: PracticePreferences(
                write: (_) async {},
                liveDisplay: SessionDisplay.pitch,
              ),
              defaultText: text,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Recording writes real (encrypted) files, so it runs on the real
      // clock: feed the synthetic voice in real time.
      // End on a moment of voiced speech, not a pause.
      final voicedEnd = speech.lastIndexWhere(
        (b) => b.isNotEmpty && b.last.f0 != null && !b.last.silent,
        speech.length - 10,
      );
      await tester.runAsync(() async {
        await c.start();
        for (var i = 0; i <= voicedEnd; i++) {
          capture.stream.add(Uint8List(4800));
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        await Future<void>.delayed(const Duration(milliseconds: 150));
      });
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await _shot(
        tester,
        key,
        dark ? 'practice-recording-dark' : 'practice-recording-light',
        settle: false,
      );
      if (!dark) {
        await tester.tap(find.byType(LabSelect<SessionDisplay>));
        await tester.pumpAndSettle();
        await _shot(tester, key, 'display-menu', settle: false);
        await tester.tap(find.text('Reading').last);
        await tester.pumpAndSettle();
        await _shot(tester, key, 'reading', settle: false);
      }
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        await c.shutdown();
        await root.delete(recursive: true);
      });
      c.dispose();
    }
  });

  testWidgets('results of an analysed recording', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    _viewport(tester, _phone, 2);
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('voice-readme-results-'),
    ))!;
    final repo = SessionRepository(root);
    final text = (await tester.runAsync(PracticePreferences.defaultText))!;
    final session = (await tester.runAsync(() async {
      final dir = repo.directory('demo');
      await dir.create(recursive: true);
      final w = StreamingSessionWriter(dir, 48000, 1);
      w.add(syntheticSpeechPcm(seconds: 20));
      await w.close();
      final s = PracticeSession(
        id: 'demo',
        created: DateTime(2026, 11, 29, 18, 30),
        rate: 48000,
        channels: 1,
        segments: w.segments,
        categories: const PitchCategories(),
        name: 'Evening reading',
      );
      await repo.write(s);
      return analyzeSession(dir.path, s);
    }))!;
    final c = PracticeSessionController(
      FakeCapture(),
      repo,
      processorFactory: (_) async => FakeProcessor(),
    );
    c.session = session;
    c.state = PracticeState.results;
    SessionReplayController? replay;
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          theme: VoiceLabTheme.light,
          debugShowCheckedModeBanner: false,
          home: PracticeSessionScreen(
            controller: c,
            preferences: const VoicePreferences(
              goal: VoiceGoal.feminize,
              lower: 165,
              upper: 220,
            ).withAudioConsent(_consent),
            practicePreferences: PracticePreferences(write: (_) async {}),
            defaultText: text,
            replayFactory: (path, s) => replay = SessionReplayController(
              path,
              s,
              player: FakeSessionPlayer(),
            ),
          ),
        ),
      ),
    );
    replay!.positionUs = 6000000;
    await tester.runAsync(replay!.refresh);
    await tester.pump(const Duration(milliseconds: 500));
    await _shot(tester, key, 'results', settle: false);
    // Removing the screen disposes its replay.
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => root.delete(recursive: true));
  });

  testWidgets('introduction', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    _viewport(tester, _phone, 2);
    String? stored;
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: VoiceLabTheme.light,
          // The welcome animations loop forever; hold them still.
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: IntroductionScreen(
            initial: const VoicePreferences(),
            microphonePermission: FixtureMicrophonePermission(),
            reminders: Reminders(
              notifier: FakeNotifier(),
              read: () async => stored,
              write: (v) async => stored = v,
            ),
            onComplete: (_) async {},
          ),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await settle();
    Future<void> tap(String text) async {
      await tester.ensureVisible(find.text(text).last);
      await tester.tap(find.text(text).last);
      await settle();
    }

    await _shot(tester, key, 'onboarding-welcome', settle: false);
    await tap('Get started');
    await tap('Feminizing');
    // Back to the top of the page, as a person arriving on it sees it.
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 300));
    await settle();
    await _shot(tester, key, 'onboarding-direction', settle: false);
    await tap('Continue');
    await tap('Continue');
    await tap('Continue');
    await tap('Continue');
    await tap('Agree and enable microphone');
    await tap('Morning · 9:00 AM');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 300));
    await settle();
    await _shot(tester, key, 'onboarding-reminders', settle: false);
  });
}
