import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/adaptive_control_dock.dart';
import 'package:voice_trainer/app/lab_select.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/core/models/analysis_frame.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_controller.dart';
import 'package:voice_trainer/features/practice_sessions/practice_recording_controls.dart';
import 'package:voice_trainer/features/practice_sessions/practice_session_controller.dart';
import 'package:voice_trainer/features/practice_sessions/session_models.dart';
import 'package:voice_trainer/features/practice_sessions/session_repository.dart';

import 'practice_session_test.dart' show tone;
import 'test_doubles.dart';

const _controlsKey = ValueKey('practice-recording-controls');

Widget _screen(
  PracticeSessionController controller, {
  double textScale = 1,
  Brightness brightness = Brightness.dark,
}) => MaterialApp(
  theme: brightness == Brightness.dark
      ? VoiceLabTheme.dark
      : VoiceLabTheme.light,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(textScaler: TextScaler.linear(textScale)),
    child: child!,
  ),
  home: Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          const Expanded(
            child: SizedBox.expand(key: ValueKey('practice-content')),
          ),
          AdaptiveControlDock(
            child: PracticeRecordingControls(
              controller: controller,
              categories: const PitchCategories(),
            ),
          ),
        ],
      ),
    ),
  ),
);

void _viewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// Disk work can complete outside the widget test's fake clock. Keep pumping
/// both zones rather than awaiting a writer's cached fake-zone future directly.
Future<void> _until(WidgetTester tester, bool Function() completed) async {
  for (var i = 0; i < 150 && !completed(); i++) {
    await tester.pump(const Duration(milliseconds: 10));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
  }
  await tester.pump();
  expect(completed(), true, reason: 'Recording operation did not settle');
}

Future<void> _close(
  WidgetTester tester,
  PracticeSessionController controller,
) async {
  await tester.pumpWidget(const SizedBox());
  for (final operation in [controller.discard, controller.shutdown]) {
    var completed = false;
    unawaited(operation().then((_) => completed = true));
    await _until(tester, () => completed);
  }
  controller.dispose();
}

class _ReadoutController extends PracticeSessionController {
  _ReadoutController()
    : super(
        FakeCapture(),
        SessionRepository(
          Directory('/private/tmp/unused-recording-controls-preview'),
        ),
        processorFactory: (_) async => FakeProcessor(),
      ) {
    consent = true;
  }

  void show(PracticeState value, {AnalysisFrame? frame}) {
    state = value;
    live.state = value == PracticeState.recording
        ? CaptureState.active
        : CaptureState.stopped;
    live.current = frame;
    notifyListeners();
  }
}

void main() {
  testWidgets('phone recording controls leave space for practice content', (
    tester,
  ) async {
    _viewport(tester, const Size(390, 844));
    final controller = _ReadoutController()
      ..show(PracticeState.recording, frame: testFrame());
    await tester.pumpWidget(_screen(controller));

    expect(
      tester.getSize(find.byKey(_controlsKey)).height,
      lessThanOrEqualTo(160),
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('practice-content'))).height,
      greaterThan(650),
    );
    expect(find.text('Recording'), findsOneWidget);
    expect(find.byTooltip('Pause recording'), findsOneWidget);
    expect(find.text('Stop recording'), findsOneWidget);
    expect(find.byType(LabSelect<SessionDisplay>), findsNothing);
    expect(tester.takeException(), isNull);

    await _close(tester, controller);
  });

  for (final configuration in [
    (const Size(320, 640), 2.0, Brightness.light),
    (const Size(640, 360), 3.0, Brightness.dark),
    (const Size(1440, 900), 1.0, Brightness.light),
  ]) {
    testWidgets('controls remain reachable at $configuration', (tester) async {
      _viewport(tester, configuration.$1);
      final controller = _ReadoutController();
      await tester.pumpWidget(
        _screen(
          controller,
          textScale: configuration.$2,
          brightness: configuration.$3,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Start recording'), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const ValueKey('practice-content'))).height,
        greaterThan(0),
      );

      controller.show(PracticeState.recording, frame: testFrame());
      await tester.pump();
      await tester.ensureVisible(find.text('Stop recording'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byTooltip('Pause recording'), findsOneWidget);
      final stop = tester.getRect(find.text('Stop recording'));
      expect(stop.top, greaterThanOrEqualTo(0));
      expect(stop.bottom, lessThanOrEqualTo(configuration.$1.height));

      controller.show(PracticeState.paused);
      await tester.pump();
      await tester.ensureVisible(find.byTooltip('Resume recording'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byTooltip('Resume recording'), findsOneWidget);
      await _close(tester, controller);
    });
  }

  testWidgets('signal changes do not resize the recording dock', (
    tester,
  ) async {
    _viewport(tester, const Size(390, 844));
    final controller = _ReadoutController()
      ..show(PracticeState.recording, frame: testFrame());
    await tester.pumpWidget(_screen(controller));
    final initial = tester.getRect(find.byKey(_controlsKey));
    final semantics = tester.ensureSemantics();
    for (final frame in [
      testFrame(f0: 350, time: 200000),
      testFrame(f0: null, formants: null, time: 300000),
      null,
      testFrame(f0: 100, time: 400000),
    ]) {
      controller.show(PracticeState.recording, frame: frame);
      await tester.pump();
      expect(tester.getRect(find.byKey(_controlsKey)), initial);
      expect(find.text('Recording'), findsOneWidget);
      expect(find.textContaining('Insufficient signal'), findsNothing);
      expect(find.textContaining('Periodicity'), findsNothing);
      expect(tester.takeException(), isNull);
    }
    semantics.dispose();
    await _close(tester, controller);
  });

  testWidgets('pause and resume controls operate the actual capture owner', (
    tester,
  ) async {
    _viewport(tester, const Size(390, 844));
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('practice-controls-actions-'),
    ))!;
    final capture = FakeCapture();
    final controller = PracticeSessionController(
      capture,
      SessionRepository(root),
      processorFactory: (_) async => FakeProcessor()..next = testFrame(),
    )..consent = true;
    await tester.pumpWidget(_screen(controller));
    expect(capture.streams, isEmpty);
    await tester.tap(find.text('Start recording'));
    await _until(
      tester,
      () => controller.state == PracticeState.recording && !controller.busy,
    );
    final sessionId = controller.session!.id;
    capture.stream.add(tone(4800));
    await tester.pump(const Duration(milliseconds: 50));
    expect(capture.capturing, true);

    await tester.tap(find.byTooltip('Pause recording'));
    await _until(
      tester,
      () => controller.state == PracticeState.paused && !controller.busy,
    );
    expect(capture.capturing, false);
    expect(controller.durationUs, 100000);
    expect(controller.live.current, isNull);
    expect(capture.streams, hasLength(1));

    await tester.tap(find.byTooltip('Resume recording'));
    await _until(
      tester,
      () => controller.state == PracticeState.recording && !controller.busy,
    );
    expect(capture.capturing, true);
    expect(capture.streams, hasLength(2));
    expect(controller.session!.id, sessionId);
    expect(controller.durationUs, 100000);
    expect(find.text('Stop recording'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _close(tester, controller);
    expect(capture.capturing, false);
    await tester.runAsync(() => root.delete(recursive: true));
  });

  testWidgets('recording action respects the saved agreement', (tester) async {
    _viewport(tester, const Size(390, 844));
    final controller = _ReadoutController()..consent = false;
    await tester.pumpWidget(_screen(controller));
    final start = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Start recording'),
    );
    expect(start.onPressed, isNull);
    expect(tester.takeException(), isNull);
    await _close(tester, controller);
  });
}
