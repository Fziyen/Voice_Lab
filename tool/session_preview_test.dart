// Mic-off previews. Results are generated from explicitly synthetic PCM using
// the production native analysis + replay reader. Never shipped as app data.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/lab_select.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/core/models/voice_preferences.dart';
import 'package:voice_trainer/features/practice_sessions/practice_session_controller.dart';
import 'package:voice_trainer/features/practice_sessions/practice_session_screen.dart';
import 'package:voice_trainer/features/practice_sessions/practice_preferences.dart';
import 'package:voice_trainer/features/practice_sessions/session_models.dart';
import 'package:voice_trainer/features/practice_sessions/session_repository.dart';
import 'package:voice_trainer/features/practice_sessions/session_replay_controller.dart';
import 'package:voice_trainer/features/practice_sessions/session_result_cards.dart';
import 'package:voice_trainer/features/practice_sessions/session_analysis.dart';
import 'package:voice_trainer/features/practice_sessions/streaming_session_writer.dart';
import '../test/test_doubles.dart';
import '../test/practice_session_test.dart'
    show metadata, FakeSessionPlayer, tone;

void main() {
  setUpAll(() async {
    final directory = Platform.environment['VOICE_LAB_FONT_DIR'];
    if (directory == null) {
      throw StateError(
        'Set VOICE_LAB_FONT_DIR to the Flutter SDK material_fonts directory.',
      );
    }
    final roboto = FontLoader('Roboto');
    for (final name in [
      'Roboto-Regular.ttf',
      'Roboto-Medium.ttf',
      'Roboto-Bold.ttf',
    ]) {
      roboto.addFont(
        File(
          '$directory/$name',
        ).readAsBytes().then((b) => ByteData.sublistView(b)),
      );
    }
    await roboto.load();
    await (FontLoader('DM Serif Display')..addFont(
          File(
            'assets/fonts/DMSerifDisplay-Regular.ttf',
          ).readAsBytes().then(ByteData.sublistView),
        ))
        .load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(
        File(
          '$directory/MaterialIcons-Regular.otf',
        ).readAsBytes().then((b) => ByteData.sublistView(b)),
      );
    await icons.load();
  });
  testWidgets('render practice reading and synthetic recorded results', (
    tester,
  ) async {
    final root = await tester.runAsync(
      () => Directory.systemTemp.createTemp('voice-session-preview-'),
    );
    final output = Directory(
      Platform.environment['VOICE_LAB_PREVIEW_OUTPUT'] ?? 'build/m6-previews',
    );
    await tester.runAsync(() => output.create(recursive: true));
    final text = await PracticePreferences.defaultText();
    Future<void> shot(String name) async {
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('preview')),
      );
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 1);
        try {
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            '${output.path}/$name.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      });
      debugPrint('Rendered $name');
    }

    try {
      for (final size in [const Size(390, 844), const Size(1440, 1000)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        final capture = FakeCapture();
        final c = PracticeSessionController(
          capture,
          SessionRepository(root!),
          processorFactory: (_) async => FakeProcessor(),
        );
        final prefs = PracticePreferences(write: (_) async {});
        await tester.pumpWidget(
          RepaintBoundary(
            key: const ValueKey('preview'),
            child: MaterialApp(
              theme: VoiceLabTheme.dark,
              debugShowCheckedModeBanner: false,
              home: PracticeSessionScreen(
                controller: c,
                preferences: const VoicePreferences(
                  lower: 165,
                  upper: 220,
                ).withAudioConsent(DateTime.utc(2026, 10, 19)),
                practicePreferences: prefs,
                defaultText: text,
              ),
            ),
          ),
        );
        await shot(size.width < 500 ? 'phone-ready' : 'desktop-ready');
        await tester.tap(find.byType(LabSelect<SessionDisplay>));
        await tester.pumpAndSettle();
        await shot(size.width < 500 ? 'phone-menu' : 'desktop-menu');
        await tester.tap(find.text('Reading').last);
        await tester.pumpAndSettle();
        await shot(size.width < 500 ? 'phone-reading' : 'desktop-reading');
        // Test-owned microphone adapter and explicitly synthetic PCM. No OS
        // microphone is opened, and these values never ship as app content.
        await tester.runAsync(c.start);
        await tester.runAsync(() async {
          capture.stream.add(tone(24000));
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await shot(
          size.width < 500
              ? 'phone-recording-reading'
              : 'desktop-recording-reading',
        );
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(c.shutdown);
        c.dispose();
      }
      final w = StreamingSessionWriter(root!, 48000, 1);
      await tester.runAsync(() async {
        w.add(tone(192000));
        await w.close();
      });
      final analyzed = await tester.runAsync(
        () => analyzeSession(root.path, metadata(segments: w.segments)),
      );
      final measured = await tester.runAsync(
        () => readReplayWindow(root.path, 2000000, analyzed!.durationUs, 30),
      );
      final c = PracticeSessionController(
        FakeCapture(),
        SessionRepository(root),
        processorFactory: (_) async => FakeProcessor(),
      );
      c.session = analyzed;
      c.state = PracticeState.results;
      SessionReplayController? replay;
      tester.view.physicalSize = const Size(1440, 1100);
      await tester.pumpWidget(
        RepaintBoundary(
          key: const ValueKey('preview'),
          child: MaterialApp(
            theme: VoiceLabTheme.dark,
            debugShowCheckedModeBanner: false,
            home: PracticeSessionScreen(
              controller: c,
              preferences: const VoicePreferences(
                lower: 165,
                upper: 220,
              ).withAudioConsent(DateTime.utc(2026, 10, 19)),
              practicePreferences: PracticePreferences(write: (_) async {}),
              defaultText: text,
              replayFactory: (path, s) => replay = SessionReplayController(
                root.path,
                s,
                player: FakeSessionPlayer(),
                reader: (p, at, d, v) async => measured!,
              ),
            ),
          ),
        ),
      );
      replay!.positionUs = 2000000;
      await tester.runAsync(replay!.refresh);
      await shot('desktop-results-top');
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      await shot('phone-results-top');
      await tester.ensureVisible(find.byType(ResonanceResultCard));
      await shot('phone-results-resonance');
      tester.view.physicalSize = const Size(1440, 1100);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Recorded audio • 00:02'));
      await tester.pumpAndSettle();
      await shot('desktop-recorded-graphs');
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(c.shutdown);
      c.dispose();
    } finally {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      await tester.runAsync(() => root!.delete(recursive: true));
    }
  });
}
