// Mic-off renders of the reworked navigation, Pitch match and
// History/progress. History uses clearly synthetic in-memory summaries only.
// Run: VOICE_LAB_FONT_DIR=<flutter>/bin/cache/artifacts/material_fonts \
//   flutter test tool/redesign_preview_test.dart
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:voice_trainer/core/audio/audio_capture_service.dart';
import 'package:voice_trainer/core/dsp/analysis_worker.dart';
import 'package:voice_trainer/core/models/analysis_frame.dart';
import 'package:voice_trainer/core/models/voice_preferences.dart';
import 'package:voice_trainer/core/security/recording_vault.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_controller.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/features/practice_sessions/practice_preferences.dart';
import 'package:voice_trainer/features/practice_sessions/practice_session_controller.dart';
import 'package:voice_trainer/features/practice_sessions/practice_session_screen.dart';
import 'package:voice_trainer/features/practice_sessions/session_analysis.dart';
import 'package:voice_trainer/features/practice_sessions/session_models.dart';
import 'package:voice_trainer/features/practice_sessions/session_replay_controller.dart';
import 'package:voice_trainer/features/practice_sessions/session_repository.dart';
import 'package:voice_trainer/features/practice_sessions/streaming_session_writer.dart';
import 'package:voice_trainer/main.dart';
import '../test/practice_session_test.dart' show FakeSessionPlayer;
import '../test/test_doubles.dart';
import '../test/voice_preferences_test.dart' show MemoryPreferencesStore;

/// Replays genuine native frames (computed from synthetic audio up front)
/// one capture batch at a time, so the fake-clock widget test shows a real
/// pitch line without a microphone.
class ReplayProcessor implements AnalysisProcessor {
  ReplayProcessor(this.batches);
  final List<List<AnalysisFrame>> batches;
  var _next = 0;
  @override
  Future<List<AnalysisFrame>> processAll(
    Uint8List pcm,
    int endTimeUs, {
    bool discontinuity = false,
  }) async => _next < batches.length ? batches[_next++] : const [];
  @override
  Future<AnalysisFrame?> process(
    Uint8List pcm,
    int endTimeUs, {
    bool discontinuity = false,
  }) async {
    final b = await processAll(pcm, endTimeUs);
    return b.isEmpty ? null : b.last;
  }

  @override
  Future<void> close() async {}
}

/// Speech-like synthetic voice as 48 kHz mono PCM16: gliding intonation with
/// short pauses, through three formant resonators.
Uint8List syntheticSpeechPcm({double seconds = 7.5}) {
  const rate = 48000;
  final n = (rate * seconds).round();
  final pcm = ByteData(n * 2);
  var phase = 0.0;
  // A vocal tract: three formant resonators for an open vowel, 6% brighter
  // than the adult average, so formants and the resonance meter look real.
  const formants = [700.0 * 1.06, 1220.0 * 1.06, 2600.0 * 1.06];
  const bandwidths = [90.0, 110.0, 160.0];
  final b1 = <double>[], b2 = <double>[], gain = <double>[];
  for (var k = 0; k < 3; k++) {
    final r = math.exp(-math.pi * bandwidths[k] / rate);
    b1.add(2 * r * math.cos(2 * math.pi * formants[k] / rate));
    b2.add(-r * r);
    gain.add(1 - b1[k] - b2[k]);
  }
  final y1 = [0.0, 0.0, 0.0], y2 = [0.0, 0.0, 0.0];
  var peak = 1e-9;
  final raw = Float64List(n);
  for (var i = 0; i < n; i++) {
    final t = i / rate;
    final voiced = (t % 1.9) < 1.55;
    final f0 =
        175 *
        math.pow(
          2,
          .32 * math.sin(2 * math.pi * .55 * t) +
              .12 * math.sin(2 * math.pi * 1.7 * t),
        );
    phase += 2 * math.pi * f0 / rate;
    var v = 0.0;
    if (voiced) {
      // A glottal-like source: many harmonics, falling 12 dB per octave.
      for (var h = 1; h * f0 < 4500; h++) {
        v += math.sin(h * phase) / (h * h);
      }
    }
    for (var k = 0; k < 3; k++) {
      final out = gain[k] * v + b1[k] * y1[k] + b2[k] * y2[k];
      y2[k] = y1[k];
      y1[k] = out;
      v = out;
    }
    raw[i] = v;
    peak = math.max(peak, v.abs());
  }
  for (var i = 0; i < n; i++) {
    pcm.setInt16(i * 2, (raw[i] / peak * .5 * 32767).round(), Endian.little);
  }
  return pcm.buffer.asUint8List();
}

/// [syntheticSpeechPcm] analysed by the real native engine, one 50 ms capture
/// batch at a time.
Future<List<List<AnalysisFrame>>> syntheticSpeech() async {
  const rate = 48000;
  final bytes = syntheticSpeechPcm();
  final n = bytes.length ~/ 2;
  final worker = await AnalysisWorker.create(
    const CaptureFormat(rate, 1, 'Synthetic preview voice'),
  );
  final batches = <List<AnalysisFrame>>[];
  try {
    const batch = rate ~/ 20;
    for (var start = 0; start < n; start += batch) {
      final end = math.min(n, start + batch);
      batches.add(
        await worker.processAll(
          Uint8List.sublistView(bytes, start * 2, end * 2),
          end * 1000000 ~/ rate,
        ),
      );
    }
  } finally {
    await worker.close();
  }
  return batches;
}

class SyntheticHistory extends SessionRepository {
  SyntheticHistory() : super(Directory('/nonexistent-preview'));
  @override
  Future<List<SessionEntry>> list() async => [
    for (var i = 7; i >= 0; i--)
      SessionEntry(
        's$i',
        true,
        PracticeSession(
          id: 's$i',
          // The past eight evenings, so Home shows a streak and a week.
          created: () {
            final d = DateTime.now().subtract(Duration(days: 7 - i));
            return DateTime(d.year, d.month, d.day, 18, 30);
          }(),
          rate: 48000,
          channels: 1,
          segments: [SessionSegment('part-000001.wav', 48000 * (180 + i * 40))],
          categories: const PitchCategories(),
          name: 'Practice session ${i + 1}',
          summary: {
            'median_hz': 150.0 + i * 6 + (i.isEven ? 4 : -3),
            'minimum_hz': 118.0 + i * 5,
            'maximum_hz': 205.0 + i * 7,
            'percentages': [40 - i * 4, 35, 25 + i * 4],
          },
        ),
        null,
      ),
  ];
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
  });

  testWidgets('render reworked destinations', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final output = Directory('build/redesign-preview')
      ..createSync(recursive: true);
    final speech = (await tester.runAsync(syntheticSpeech))!;
    for (final (prefix, size, appearance) in [
      ('phone-dark', const Size(390, 844), AppAppearance.dark),
      ('phone-light', const Size(390, 844), AppAppearance.light),
      ('phone-amoled', const Size(390, 844), AppAppearance.amoled),
      ('desktop-dark', const Size(1440, 960), AppAppearance.dark),
      ('desktop-light', const Size(1440, 960), AppAppearance.light),
    ]) {
      tester.view.physicalSize = size;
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
                appearance: appearance,
                lower: 165,
                upper: 220,
              ).withAudioConsent(DateTime.utc(2026, 10, 19)).encode(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> shot(String name) async {
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.takeException(), isNull, reason: name);
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 1);
          try {
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await File(
              '${output.path}/$prefix-$name.png',
            ).writeAsBytes(bytes!.buffer.asUint8List());
          } finally {
            image.dispose();
          }
        });
      }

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

      await shot('home');
      await go(1);
      await shot('live');
      await tester.tap(find.text('Start'));
      await tester.pump();
      for (var i = 0; i < speech.length; i++) {
        capture.stream.add(Uint8List(4800));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await shot('live-voice');
      await tester.tap(find.text('Stop'));
      await tester.pump();
      await tester.tap(find.text('Pitch match'));
      await shot('pitch-match');
      await go(2);
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await shot('history');
      await go(3);
      await shot('settings');
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(controller.shutdown);
      controller.dispose();
    }
  });

  testWidgets('render practice recording with full-screen pitch', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final output = Directory('build/redesign-preview')
      ..createSync(recursive: true);
    final speech = (await tester.runAsync(syntheticSpeech))!;
    final text = await tester.runAsync(PracticePreferences.defaultText);
    for (final (prefix, size, dark) in [
      ('phone-dark', const Size(390, 844), true),
      ('phone-light', const Size(390, 844), false),
    ]) {
      tester.view.physicalSize = size;
      final root = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('voice-practice-preview-'),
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
                lower: 165,
                upper: 220,
              ).withAudioConsent(DateTime.utc(2026, 10, 19)),
              practicePreferences: PracticePreferences(
                write: (_) async {},
                liveDisplay: SessionDisplay.pitch,
              ),
              defaultText: text!,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Recording starts on the real clock (it writes files), so its
      // analysis timer is real too: feed the synthetic voice in real time.
      await tester.runAsync(() async {
        await c.start();
        for (var i = 0; i < speech.length; i++) {
          capture.stream.add(Uint8List(4800));
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        await Future<void>.delayed(const Duration(milliseconds: 150));
      });
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(tester.takeException(), isNull);
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 1);
        try {
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            '${output.path}/$prefix-practice-recording.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      });
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        await c.shutdown();
        await root.delete(recursive: true);
      });
      c.dispose();
    }
  });

  // Store-ready screenshots at the exact pixel sizes each store accepts.
  // Output: docs/store/screenshots/<store>/NN-name.png
  storeResonance();

  testWidgets(
    'render store screenshots',
    (tester) => renderStoreSet(tester, const [
      ('app-store-iphone-6.9', Size(1320, 2868), 3.0),
      ('app-store-ipad-13', Size(2064, 2752), 2.0),
      ('google-play-phone', Size(1080, 1920), 2.5),
    ]),
  );

  // Google Play tablets, landscape 16:9: the app's tablet layout (side
  // rail, Live cards side by side).
  testWidgets(
    'render store tablet screenshots',
    (tester) => renderStoreSet(tester, const [
      ('google-play-tablet-7', Size(1920, 1080), 2.0),
      ('google-play-tablet-10', Size(2560, 1440), 2.0),
    ]),
  );
}

/// Store screenshots for each (folder, physical size, pixel ratio) target:
/// home, live, practice, results, pitch match, progress and settings, in
/// dark mode, written to `docs/store/screenshots/<folder>/`.
Future<void> renderStoreSet(
  WidgetTester tester,
  List<(String, Size, double)> targets,
) async {
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final speech = (await tester.runAsync(syntheticSpeech))!;
  final text = (await tester.runAsync(PracticePreferences.defaultText))!;
  // End on a moment of voiced speech, not a pause.
  final voicedEnd = speech.lastIndexWhere(
    (b) => b.isNotEmpty && b.last.f0 != null && !b.last.silent,
    speech.length - 10,
  );
  const prefs = VoicePreferences(
    onboardingComplete: true,
    goal: VoiceGoal.feminize,
    appearance: AppAppearance.dark,
    lower: 165,
    upper: 220,
  );
  for (final (store, physical, dpr) in targets) {
    tester.view.physicalSize = physical;
    tester.view.devicePixelRatio = dpr;
    final output = Directory('docs/store/screenshots/$store')
      ..createSync(recursive: true);
    final key = GlobalKey();
    Future<void> shot(String name) async {
      await tester.pump(const Duration(milliseconds: 500));
      // One more frame: a few controls take their final colours on the
      // second frame after a screen opens.
      await tester.pump();
      expect(tester.takeException(), isNull, reason: '$store $name');
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: dpr);
        try {
          expect(image.width, physical.width.round());
          expect(image.height, physical.height.round());
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            '${output.path}/$name.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      });
    }

    // App destinations.
    final capture = FakeCapture();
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
            ..encoded = prefs
                .withAudioConsent(DateTime.utc(2026, 10, 19))
                .encode(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    Future<void> go(int destination) async {
      final rail = find.byType(NavigationRail);
      if (rail.evaluate().isNotEmpty) {
        tester.widget<NavigationRail>(rail).onDestinationSelected!(destination);
      } else {
        await tester.tap(find.byType(NavigationDestination).at(destination));
      }
      await tester.pumpAndSettle();
    }

    await shot('01-home');
    await go(1);
    await tester.tap(find.text('Start'));
    await tester.pump();
    for (var i = 0; i <= voicedEnd; i++) {
      capture.stream.add(Uint8List(4800));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await shot('02-live-analysis');
    await tester.tap(find.text('Stop'));
    // Let the microphone finish stopping before the next screen.
    for (var i = 0; i < 10 && controller.state != CaptureState.stopped; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.tap(find.text('Pitch match'));
    await shot('05-pitch-match');
    await go(2);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    await shot('06-progress');
    await go(3);
    await shot('07-settings');
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(controller.shutdown);
    controller.dispose();

    // Practice recording with the full-screen pitch graph.
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('voice-store-preview-'),
    ))!;
    final practiceCapture = FakeCapture();
    final c = PracticeSessionController(
      practiceCapture,
      SessionRepository(root),
      processorFactory: (_) async => ReplayProcessor(speech),
    );
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          theme: VoiceLabTheme.dark,
          debugShowCheckedModeBanner: false,
          home: PracticeSessionScreen(
            controller: c,
            preferences: prefs.withAudioConsent(DateTime.utc(2026, 10, 19)),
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
    await tester.runAsync(() async {
      await c.start();
      for (var i = 0; i <= voicedEnd; i++) {
        practiceCapture.stream.add(Uint8List(4800));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await shot('03-practice-session');
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(c.shutdown);
    c.dispose();

    // Results of an analysed 20-second recording.
    final repo = SessionRepository(root);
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
    final results = PracticeSessionController(
      FakeCapture(),
      repo,
      processorFactory: (_) async => FakeProcessor(),
    );
    results.session = session;
    results.state = PracticeState.results;
    SessionReplayController? replay;
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          theme: VoiceLabTheme.dark,
          debugShowCheckedModeBanner: false,
          home: PracticeSessionScreen(
            controller: results,
            preferences: prefs.withAudioConsent(DateTime.utc(2026, 10, 19)),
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
    await shot('04-results');
    // Removing the screen disposes its replay.
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => root.delete(recursive: true));
  }
}

/// Extra Google Play screenshots, rendered on their own so the main set
/// is left untouched: `flutter test tool/redesign_preview_test.dart
/// --plain-name "render store resonance screenshot"`.
void storeResonance() {
  testWidgets('render store resonance screenshot', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const physical = Size(1080, 1920), dpr = 2.5;
    tester.view.physicalSize = physical;
    tester.view.devicePixelRatio = dpr;
    final speech = (await tester.runAsync(syntheticSpeech))!;
    final voicedEnd = speech.lastIndexWhere(
      (b) => b.isNotEmpty && b.last.f0 != null && !b.last.silent,
      speech.length - 10,
    );
    final output = Directory('docs/store/screenshots/google-play-phone')
      ..createSync(recursive: true);
    final key = GlobalKey();
    Future<void> shot(String name) async {
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: name);
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: dpr);
        try {
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            '${output.path}/$name.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      });
    }

    final capture = FakeCapture();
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
            ..encoded = const VoicePreferences(
              onboardingComplete: true,
              goal: VoiceGoal.feminize,
              appearance: AppAppearance.dark,
              lower: 165,
              upper: 220,
            ).withAudioConsent(DateTime.utc(2026, 10, 19)).encode(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(NavigationDestination).at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start'));
    await tester.pump();
    for (var i = 0; i <= voicedEnd; i++) {
      capture.stream.add(Uint8List(4800));
      await tester.pump(const Duration(milliseconds: 50));
    }
    // The Live resonance card, just under the mode tabs: score, the
    // darker-to-brighter bar and the F1-F3 readouts.
    await tester.ensureVisible(find.text('Resonance').first);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 36));
    await shot('08-resonance');
    await tester.pumpWidget(const SizedBox());
    // Shutting the controller down here can stall the test runner: the
    // screenshot is written, so just release it.
    controller.dispose();
  });
}
