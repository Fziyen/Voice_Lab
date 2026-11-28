import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/core/models/voice_preferences.dart';
import 'package:voice_trainer/features/live_analysis/analysis_charts.dart';
import 'package:voice_trainer/features/live_analysis/formant_history_chart.dart';
import 'package:voice_trainer/features/practice_sessions/practice_preferences.dart';
import 'package:voice_trainer/features/practice_sessions/practice_session_controller.dart';
import 'package:voice_trainer/features/practice_sessions/practice_session_screen.dart';
import 'package:voice_trainer/features/practice_sessions/session_graphs.dart';
import 'package:voice_trainer/features/practice_sessions/session_models.dart';
import 'package:voice_trainer/features/practice_sessions/session_repository.dart';
import 'analysis_layout_stability_test.dart' show ReadoutSource;
import 'test_doubles.dart';

void main() {
  Future<ReadoutSource> pumpGraphs(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: VoiceLabTheme.light,
        home: Scaffold(body: child),
      ),
    );
    await tester.pumpAndSettle();
    return ReadoutSource();
  }

  for (final (tooltip, title, isChart) in [
    (
      'Expand pitch graph',
      'Pitch',
      (Widget w) => w is AnalysisChart && !w.spectrogram,
    ),
    (
      'Expand resonance graph',
      'Resonance • experimental',
      (Widget w) => w is FormantHistoryChart,
    ),
    (
      'Expand spectrogram',
      'Spectrogram',
      (Widget w) => w is AnalysisChart && w.spectrogram,
    ),
  ]) {
    testWidgets('$title opens full screen and returns', (tester) async {
      final source = ReadoutSource()..publish(testFrame(f0: 200));
      await pumpGraphs(
        tester,
        SingleChildScrollView(
          child: SessionGraphs(
            source: source,
            mask: 7,
            preferences: const VoicePreferences(lower: 180, upper: 230),
          ),
        ),
      );
      await tester.ensureVisible(find.byTooltip(tooltip));
      await tester.tap(find.byTooltip(tooltip));
      await tester.pumpAndSettle();
      expect(find.byType(FullScreenGraphPage), findsOneWidget);
      final chart = find.descendant(
        of: find.byType(FullScreenGraphPage),
        matching: find.byWidgetPredicate(isChart),
      );
      expect(chart, findsOneWidget);
      // Fills the screen: full width, nearly full height.
      expect(tester.getSize(chart).width, 390);
      expect(tester.getSize(chart).height, greaterThan(844 - 120));
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Exit full screen'));
      await tester.pumpAndSettle();
      expect(find.byType(FullScreenGraphPage), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(source.shutdown);
    });
  }

  testWidgets('the recording pitch view can go full screen too', (
    tester,
  ) async {
    final source = ReadoutSource()..publish(testFrame(f0: 200));
    await pumpGraphs(
      tester,
      SizedBox(height: 600, child: PitchFullView(source: source)),
    );
    await tester.tap(find.byTooltip('Expand pitch graph'));
    await tester.pumpAndSettle();
    expect(find.byType(FullScreenGraphPage), findsOneWidget);
    expect(find.text('200.0 Hz'), findsWidgets);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(FullScreenGraphPage), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(source.shutdown);
  });

  testWidgets('recording carries on while a graph is full screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final dir = await tester.runAsync(
      () => Directory.systemTemp.createTemp('fullscreen-test-'),
    );
    final capture = FakeCapture(),
        c = PracticeSessionController(
          capture,
          SessionRepository(dir!),
          processorFactory: (_) async => FakeProcessor(),
        )..consent = true;
    await tester.pumpWidget(
      MaterialApp(
        home: PracticeSessionScreen(
          controller: c,
          preferences: const VoicePreferences().withAudioConsent(
            DateTime.utc(2026, 10, 19),
          ),
          practicePreferences: PracticePreferences(
            write: (_) async {},
            liveDisplay: SessionDisplay.all,
          ),
          defaultText: 'Rainbow',
        ),
      ),
    );
    await tester.runAsync(c.start);
    await tester.pump();
    for (final tooltip in [
      'Expand pitch graph',
      'Expand resonance graph',
      'Expand spectrogram',
    ]) {
      await tester.ensureVisible(find.byTooltip(tooltip).first);
      await tester.tap(find.byTooltip(tooltip).first);
      // Recording keeps the frames coming, so step the page transition.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(FullScreenGraphPage), findsOneWidget, reason: tooltip);
      expect(capture.capturing, true, reason: tooltip);
      expect(capture.streams.length, 1, reason: 'never restarted');
      await tester.tap(find.byTooltip('Exit full screen'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(FullScreenGraphPage), findsNothing);
    }
    expect(capture.capturing, true);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await c.discard();
      await c.shutdown();
      c.dispose();
      await dir.delete(recursive: true);
    });
  });
}
