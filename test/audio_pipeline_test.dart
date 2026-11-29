import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/core/models/analysis_frame.dart';
import 'package:voice_trainer/features/guided_vowels/guided_vowel_panel.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_controller.dart';
import 'test_doubles.dart';

class HeldProcessor extends FakeProcessor {
  final result = Completer<AnalysisFrame?>();
  @override
  Future<AnalysisFrame?> process(
    Uint8List pcm,
    int endTimeUs, {
    bool discontinuity = false,
  }) {
    requests++;
    lastBytes = pcm;
    lastTime = endTimeUs;
    sawGap |= discontinuity;
    return requests == 1 ? result.future : Future.value(next);
  }
}

void main() {
  testWidgets('overflow blanks the readouts at once, keeping graphed history', (
    tester,
  ) async {
    final capture = FakeCapture();
    final processor = FakeProcessor()..next = testFrame();
    final controller = LiveAnalysisController(
      capture,
      processorFactory: (_) async => processor,
    );
    addTearDown(() async {
      await tester.runAsync(controller.shutdown);
      controller.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: ListenableBuilder(
          listenable: controller,
          builder: (_, _) => Column(
            children: [
              Text('Pitch: ${controller.current?.f0 ?? 'Unavailable'}'),
              FormantValues(formants: controller.current?.formants),
            ],
          ),
        ),
      ),
    );
    await controller.start();
    capture.stream.add(Uint8List(4800));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    expect(find.text('Pitch: 180.0'), findsOneWidget);
    expect(find.text('700 Hz'), findsOneWidget);
    capture.stream.add(Uint8List(200001));
    await tester.pump();
    expect(find.text('Pitch: Unavailable'), findsOneWidget);
    expect(find.text('—'), findsNWidgets(3));
    // The readouts blank, but what was measured stays on the graphs.
    expect(controller.history, hasLength(1));
    expect(controller.pitchTrace, hasLength(1));
    await tester.runAsync(controller.shutdown);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('a late pre-gap result cannot repopulate pitch or formants', (
    tester,
  ) async {
    final capture = FakeCapture();
    final processor = HeldProcessor()..next = testFrame(time: 450000);
    final controller = LiveAnalysisController(
      capture,
      processorFactory: (_) async => processor,
    );
    addTearDown(() async {
      if (!processor.result.isCompleted) processor.result.complete(null);
      await tester.runAsync(controller.shutdown);
      controller.dispose();
    });
    await controller.start();
    capture.stream.add(Uint8List(4800));
    await tester.pump(const Duration(milliseconds: 50));
    expect(processor.requests, 1);
    capture.stream.add(Uint8List(200001));
    processor.result.complete(testFrame());
    await tester.pump();
    expect(controller.current, isNull);
    expect(controller.history, isEmpty);
    capture.stream.add(Uint8List.fromList([255, 0, 64, 0]));
    await tester.pump(const Duration(milliseconds: 50));
    expect(processor.sawGap, true);
    expect(processor.lastBytes, [0, 64, 0]);
    expect(controller.current?.f0, 180);
    expect(controller.current?.formants, [700, 1100, 2500]);
    await tester.runAsync(controller.shutdown);
    controller.dispose();
  });

  testWidgets('a prior session request cannot block or overwrite a new one', (
    tester,
  ) async {
    final capture = FakeCapture();
    final first = HeldProcessor();
    final second = FakeProcessor()..next = testFrame(f0: 240, time: 100000);
    var session = 0;
    final controller = LiveAnalysisController(
      capture,
      processorFactory: (_) async => session++ == 0 ? first : second,
    );
    addTearDown(() async {
      if (!first.result.isCompleted) first.result.complete(null);
      await tester.runAsync(controller.shutdown);
      controller.dispose();
    });
    await controller.start();
    capture.stream.add(Uint8List(4800));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.runAsync(controller.stop);
    await controller.start();
    capture.stream.add(Uint8List(4800));
    await tester.pump(const Duration(milliseconds: 50));
    expect(second.requests, 1);
    expect(controller.current?.f0, 240);
    first.result.complete(testFrame(f0: 100));
    await tester.pump();
    expect(controller.current?.f0, 240);
    await tester.runAsync(controller.shutdown);
    controller.dispose();
  });

  test('empty packets cannot keep a disconnected input alive', () async {
    var timeUs = 0;
    final capture = FakeCapture();
    final controller = LiveAnalysisController(
      capture,
      clockUs: () => timeUs,
      processorFactory: (_) async => FakeProcessor(),
    );
    addTearDown(() async {
      await controller.shutdown();
      controller.dispose();
    });
    final failed = Completer<void>();
    controller.addListener(() {
      if (controller.state == CaptureState.error && !failed.isCompleted) {
        failed.complete();
      }
    });
    await controller.start();
    timeUs = 1900000;
    capture.stream.add(Uint8List(0));
    expect(controller.active, true);
    timeUs = 2100000;
    capture.stream.add(Uint8List(0));
    await failed.future.timeout(const Duration(seconds: 2));
    expect(controller.active, false);
    expect(controller.state, CaptureState.error);
    expect(controller.message, contains('No audio'));
    expect(capture.capturing, false);
  });

  testWidgets(
    'repeated packet loss coalesces UI notifications to timer ticks',
    (tester) async {
      final capture = FakeCapture();
      final controller = LiveAnalysisController(
        capture,
        processorFactory: (_) async => FakeProcessor(),
      );
      await controller.start();
      var notifications = 0;
      controller.addListener(() => notifications++);
      for (var i = 0; i < 100; i++) {
        capture.stream.add(Uint8List(200001));
      }
      expect(notifications, 1); // Immediate first invalidation.
      expect(controller.droppedBatches, 100);
      await tester.pump(const Duration(milliseconds: 50));
      expect(notifications, 2); // One coalesced counter update.
      await tester.runAsync(controller.shutdown);
      controller.dispose();
    },
  );
}
