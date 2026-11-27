import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_controller.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_screen.dart';
import 'test_doubles.dart';

// Cancellation crosses fake-clock and event-loop work. Pump both without
// awaiting a fake-zone future inside runAsync (which deadlocks the test).
Future<void> settleStopped(
  WidgetTester tester,
  LiveAnalysisController controller,
) async {
  for (var i = 0; i < 20 && controller.state == CaptureState.stopping; i++) {
    await tester.pump(const Duration(milliseconds: 20));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  }
  await tester.pumpAndSettle();
  expect(controller.state, CaptureState.stopped);
}

void main() {
  testWidgets(
    'switching tools stops and clears, range and overlay preferences work',
    (tester) async {
      final semantics = tester.ensureSemantics();
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final capture = FakeCapture();
      final controller = LiveAnalysisController(
        capture,
        processorFactory: (_) async => FakeProcessor()..next = testFrame(),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: VoiceLabTheme.dark,
          home: LiveAnalysisScreen(controller: controller),
        ),
      );
      await tester.tap(find.text('Start'));
      await tester.pump();
      capture.stream.add(Uint8List(4800));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pump();
      expect(find.text('180.0 Hz'), findsOneWidget);
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('Microphone input level'))
            .getSemanticsData()
            .value,
        '-20.0 dBFS',
      );
      await tester.tap(find.text('Vowels'));
      await tester.pump();
      await settleStopped(tester, controller);
      expect(capture.capturing, isFalse);
      expect(controller.history, isEmpty);
      expect(find.text('180.0 Hz'), findsNothing);
      expect(find.text('— Hz'), findsOneWidget);
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('Microphone input level'))
            .getSemanticsData()
            .value,
        'Unavailable',
      );
      await tester.tap(find.text('Start'));
      await tester.pump();
      capture.stream.add(Uint8List(4800));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pump();
      expect(controller.active, isTrue);
      expect(controller.current?.formants, [700, 1100, 2500]);
      expect(find.text('700 Hz'), findsOneWidget);
      await tester.tap(find.text('Settings'));
      await tester.pump();
      await settleStopped(tester, controller);
      expect(capture.capturing, isFalse);
      expect(controller.current, isNull);
      expect(find.text('Start'), findsNothing);
      await tester.enterText(find.widgetWithText(TextField, 'Lower Hz'), '250');
      await tester.enterText(find.widgetWithText(TextField, 'Upper Hz'), '150');
      await tester.ensureVisible(
        find.widgetWithText(FilledButton, 'Apply range'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply range'));
      await tester.pump();
      expect(find.textContaining('Enter an increasing range'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Lower Hz'), '150');
      await tester.enterText(find.widgetWithText(TextField, 'Upper Hz'), '250');
      await tester.ensureVisible(
        find.widgetWithText(FilledButton, 'Apply range'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply range'));
      await tester.pump();
      expect(find.textContaining('Enter an increasing range'), findsNothing);
      expect(find.text('Current range: 150–250 Hz'), findsOneWidget);
      await tester.ensureVisible(find.text('Show formant tracks'));
      await tester.tap(find.text('Show formant tracks'));
      await tester.pump();
      expect(
        tester
            .widget<SwitchListTile>(
              find.widgetWithText(SwitchListTile, 'Show formant tracks'),
            )
            .value,
        isFalse,
      );
      await tester.tap(find.text('Live'));
      await tester.pump();
      expect(find.text('Your range: 150–250 Hz'), findsOneWidget);
      expect(find.textContaining('amber formant dots'), findsNothing);
      expect(capture.capturing, isFalse); // No automatic restart.
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(controller.shutdown);
      controller.dispose();
      semantics.dispose();
    },
  );

  testWidgets(
    'switching away during permission cannot leave late capture active',
    (tester) async {
      final capture = FakeCapture()..permission = Completer<void>();
      final controller = LiveAnalysisController(
        capture,
        processorFactory: (_) async => FakeProcessor(),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: VoiceLabTheme.dark,
          home: LiveAnalysisScreen(controller: controller),
        ),
      );
      await tester.tap(find.text('Start'));
      await tester.pump();
      expect(controller.state, CaptureState.starting);
      await tester.tap(find.text('Settings'));
      await tester.pump();
      expect(find.text('YOUR PITCH RANGE'), findsOneWidget);
      capture.permission!.complete();
      await tester.pump();
      await settleStopped(tester, controller);
      expect(controller.state, CaptureState.stopped);
      expect(capture.capturing, isFalse);
      expect(controller.current, isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(controller.shutdown);
      controller.dispose();
    },
  );

  testWidgets('denial remains readable and Start stays available for retry', (
    tester,
  ) async {
    final capture = FakeCapture()..denied = true;
    final controller = LiveAnalysisController(
      capture,
      processorFactory: (_) async => FakeProcessor(),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: VoiceLabTheme.dark,
        home: LiveAnalysisScreen(controller: controller),
      ),
    );
    await tester.tap(find.text('Start'));
    await tester.runAsync(
      () async => await Future<void>.delayed(Duration.zero),
    );
    await tester.pump();
    expect(find.text('Permission denied'), findsOneWidget);
    expect(find.textContaining('Enable it in system settings'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Start'))
          .onPressed,
      isNotNull,
    );
    expect(capture.capturing, isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(controller.shutdown);
    controller.dispose();
  });

  testWidgets('small phones, landscape and desktop fit at large text sizes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final size in [
      const Size(320, 640),
      const Size(640, 360),
      const Size(1280, 1000),
    ]) {
      tester.view.physicalSize = size;
      final capture = FakeCapture();
      final controller = LiveAnalysisController(
        capture,
        processorFactory: (_) async => FakeProcessor()..next = testFrame(),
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
      await tester.tap(find.text('Start'));
      await tester.pump();
      capture.stream.add(Uint8List(4800));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pump();
      for (final destination in ['Vowels', 'Settings', 'Live']) {
        await tester.tap(find.text(destination));
        await tester.pump();
        await settleStopped(tester, controller);
        expect(
          tester.takeException(),
          isNull,
          reason: '$size / $destination / 2x text',
        );
      }
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(controller.shutdown);
      controller.dispose();
    }
  });
}
