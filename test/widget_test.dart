import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_controller.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_screen.dart';
import 'test_doubles.dart';
import 'package:voice_trainer/features/guided_vowels/guided_vowel_panel.dart';

void main() {
  testWidgets(
    'candidate window never enables Save and vowel change clears it',
    (tester) async {
      Widget panel(int time) => MaterialApp(
        theme: VoiceLabTheme.dark,
        home: Scaffold(
          body: SingleChildScrollView(
            child: GuidedVowelPanel(frame: testFrame(time: time)),
          ),
        ),
      );
      for (var i = 0; i <= 40; i++) {
        await tester.pumpWidget(panel(i * 50000));
      }
      expect(
        find.text('Candidate window — accuracy still unvalidated'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Save my baseline'),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('/u/'));
      await tester.pump();
      expect(
        find.text('Candidate window — accuracy still unvalidated'),
        findsNothing,
      );
      expect(find.text('Need supported voiced formants'), findsOneWidget);
      expect(find.text('700 Hz'), findsNothing);
    },
  );
  testWidgets(
    'mobile unavailable values, vowel controls, Stop and lifecycle clearing',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final capture = FakeCapture(),
          processor = FakeProcessor()..next = testFrame();
      final controller = LiveAnalysisController(
        capture,
        processorFactory: (_) async => processor,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: VoiceLabTheme.dark,
          home: LiveAnalysisScreen(controller: controller),
        ),
      );
      expect(find.text('— Hz'), findsOneWidget);
      expect(find.text('180.0 Hz'), findsNothing);
      await tester.tap(find.text('Vowels'));
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Save my baseline'),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('Live'));
      await tester.pump();
      await tester.tap(find.text('Start'));
      await tester.pump();
      capture.stream.add(Uint8List(4800));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pump();
      expect(find.text('180.0 Hz'), findsOneWidget);
      processor.next = testFrame(f0: null, formants: null, time: 200000);
      capture.stream.add(Uint8List(4800));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pump();
      expect(find.text('180.0 Hz'), findsOneWidget);
      expect(find.text('700 Hz'), findsOneWidget);
      await tester.runAsync(() async {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await controller.stop();
      });
      await tester.pump();
      await tester.pump();
      expect(capture.capturing, false);
      expect(controller.history, isEmpty);
      expect(find.text('— Hz'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await tester.runAsync(controller.shutdown);
      controller.dispose();
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'vowel change hides old formants and new sessions reset the clock',
    (tester) async {
      Widget panel(frame) => MaterialApp(
        theme: VoiceLabTheme.dark,
        home: Scaffold(
          body: SingleChildScrollView(child: GuidedVowelPanel(frame: frame)),
        ),
      );
      await tester.pumpWidget(panel(testFrame(time: 1000000)));
      expect(find.text('700 Hz'), findsOneWidget);
      await tester.tap(find.text('/i/'));
      await tester.pump();
      expect(find.text('700 Hz'), findsNothing);
      await tester.pumpWidget(panel(testFrame(time: 1100000)));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('700 Hz'), findsOneWidget);
      await tester.pumpWidget(panel(null));
      expect(find.text('700 Hz'), findsNothing);
      await tester.pumpWidget(panel(testFrame(time: 100000)));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('700 Hz'), findsOneWidget);
      expect(find.textContaining('Selected /i/'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('desktop panels and large text fit', (tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final capture = FakeCapture(),
        controller = LiveAnalysisController(
          FakeCapture(),
          processorFactory: (_) async => FakeProcessor(),
        );
    await tester.pumpWidget(
      MaterialApp(
        theme: VoiceLabTheme.dark,
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
          child: LiveAnalysisScreen(controller: controller),
        ),
      ),
    );
    expect(find.text('Resonance'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(controller.shutdown);
    controller.dispose();
    await capture.dispose();
  });
  testWidgets(
    'experimental steady window never enables Save and resets per vowel/session',
    (tester) async {
      Widget panel(frame) => MaterialApp(
        theme: VoiceLabTheme.dark,
        home: Scaffold(
          body: SingleChildScrollView(child: GuidedVowelPanel(frame: frame)),
        ),
      );
      for (var i = 0; i <= 20; i++) {
        await tester.pumpWidget(panel(testFrame(time: 100000 + i * 50000)));
      }
      expect(
        find.textContaining('Estimates are steady across this window'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Save my baseline'),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('/u/'));
      await tester.pump();
      expect(
        find.textContaining('Estimates are steady across this window'),
        findsNothing,
      );
      expect(find.text('700 Hz'), findsNothing);
      await tester.pumpWidget(panel(testFrame(time: 1150000)));
      expect(
        find.textContaining('Collecting a one-second window'),
        findsOneWidget,
      );
      await tester.pumpWidget(panel(null));
      expect(find.text('Unavailable'), findsOneWidget);
      expect(find.text('700 Hz'), findsNothing);
      await tester.pumpWidget(panel(testFrame(time: 100000)));
      expect(
        find.textContaining('Collecting a one-second window'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
