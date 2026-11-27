import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/core/models/voice_preferences.dart';
import 'package:voice_trainer/features/live_analysis/analysis_charts.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_controller.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_screen.dart';
import 'package:voice_trainer/features/live_analysis/pitch_bands.dart';
import 'navigation_ui_test.dart' show settleStopped;
import 'test_doubles.dart';

void main() {
  testWidgets(
    'expanded graph preserves capture; meter fill follows valid pitch only',
    (tester) async {
      final capture = FakeCapture(), processor = FakeProcessor();
      final controller = LiveAnalysisController(
        capture,
        processorFactory: (_) async => processor,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: VoiceLabTheme.dark,
          home: LiveAnalysisScreen(
            controller: controller,
            preferences: VoicePreferences.forGoal(VoiceGoal.feminize),
          ),
        ),
      );
      expect(find.text('Voice Lab'), findsNothing);
      expect(find.text('On device'), findsNothing);
      expect(
        tester
            .widgetList<AnalysisChart>(find.byType(AnalysisChart))
            .where((chart) => !chart.spectrogram)
            .every((chart) => chart.maxPitch == 450),
        isTrue,
      );
      await tester.tap(find.text('Start'));
      await tester.pump();
      Color? background;
      for (final value in [100.0, 160.0, 210.0, null]) {
        processor.next = testFrame(
          f0: value,
          time: (controller.history.length + 1) * 100000,
        );
        capture.stream.add(Uint8List(4800));
        await tester.pump(const Duration(milliseconds: 80));
        await tester.pump();
        final meter = tester.widget<LinearProgressIndicator>(
          find.byType(LinearProgressIndicator),
        );
        expect(meter.value, closeTo(2 / 3, .001)); // Audio level, not F0.
        expect(
          meter.color,
          PitchBands.forPitch(value, VoiceLabTheme.dark.colorScheme),
        );
        background ??= meter.backgroundColor;
        expect(meter.backgroundColor, background);
      }
      final oldHistory = controller.history.length;
      await tester.tap(find.byTooltip('Expand pitch graph'));
      await tester.pumpAndSettle();
      expect(capture.capturing, isTrue);
      expect(controller.history.length, oldHistory);
      expect(find.byType(NavigationBar), findsNothing);
      final chart = tester.widget<AnalysisChart>(find.byType(AnalysisChart));
      expect(chart.expanded, isTrue);
      expect(chart.goal, const RangeValues(180, 230));
      expect(chart.maxPitch, 450);
      expect(find.text('65–450 Hz'), findsOneWidget);
      // Android back collapses the graph rather than leaving capture orphaned.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(capture.capturing, isTrue);
      expect(
        tester
            .widgetList<AnalysisChart>(find.byType(AnalysisChart))
            .where((chart) => !chart.spectrogram)
            .every((chart) => chart.maxPitch == 450),
        isTrue,
      );
      await tester.tap(find.byTooltip('Expand pitch graph'));
      await tester.pump();
      await tester.tap(find.text('Stop'));
      await tester.pump();
      await settleStopped(tester, controller);
      expect(controller.history, isEmpty);
      expect(controller.pitchTrace, isEmpty);
      expect(find.text('— Hz'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(controller.shutdown);
      controller.dispose();
    },
  );

  testWidgets(
    'expanded portrait/landscape fits large text and exits normally',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final size in [
        const Size(320, 640),
        const Size(640, 360),
        const Size(1280, 1000),
      ]) {
        tester.view.physicalSize = size;
        final controller = LiveAnalysisController(
          FakeCapture(),
          processorFactory: (_) async => FakeProcessor(),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: VoiceLabTheme.dark,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: LiveAnalysisScreen(controller: controller),
          ),
        );
        await tester.tap(find.byTooltip('Expand pitch graph'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$size expanded 2x');
        expect(find.text('Start'), findsOneWidget);
        await tester.tap(find.byTooltip('Exit expanded pitch graph'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Resonance'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(controller.shutdown);
        controller.dispose();
      }
    },
  );
}
