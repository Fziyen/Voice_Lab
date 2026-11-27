import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_controller.dart';
import 'test_doubles.dart';

void main() {
  test(
    '100 serialized capture restarts release every owned processor',
    () async {
      final capture = FakeCapture();
      final processors = <FakeProcessor>[];
      final controller = LiveAnalysisController(
        capture,
        processorFactory: (_) async {
          final processor = FakeProcessor();
          processors.add(processor);
          return processor;
        },
      );
      try {
        for (var i = 0; i < 100; i++) {
          await controller.start();
          expect(controller.active, true);
          await controller.stop();
          expect(controller.state, CaptureState.stopped);
          expect(capture.capturing, false);
          expect(processors.last.closed, true);
          expect(controller.current, isNull);
          expect(controller.history, isEmpty);
        }
        expect(processors, hasLength(100));
        expect(capture.streams, hasLength(100));
        expect(capture.stops, 100);
      } finally {
        await controller.shutdown();
        controller.dispose();
      }
    },
  );
  test(
    'Starting notification cannot open a second microphone session',
    () async {
      final capture = FakeCapture();
      final controller = LiveAnalysisController(
        capture,
        processorFactory: (_) async => FakeProcessor(),
      );
      var nested = false;
      controller.addListener(() {
        if (controller.state == CaptureState.starting && !nested) {
          nested = true;
          unawaited(controller.start());
        }
      });
      await controller.start();
      expect(capture.streams, hasLength(1));
      await controller.shutdown();
      controller.dispose();
    },
  );

  test(
    'Stop during the Starting notification cancels before opening input',
    () async {
      final capture = FakeCapture();
      final controller = LiveAnalysisController(
        capture,
        processorFactory: (_) async => FakeProcessor(),
      );
      Future<void>? cancelled;
      controller.addListener(() {
        if (controller.state == CaptureState.starting) {
          cancelled = controller.stop();
        }
      });
      await controller.start();
      await cancelled;
      expect(controller.state, CaptureState.stopped);
      expect(capture.capturing, false);
      expect(capture.streams, isEmpty);
      await controller.shutdown();
      controller.dispose();
    },
  );

  test(
    'Stopping notification shares the registered release operation',
    () async {
      final capture = FakeCapture();
      final controller = LiveAnalysisController(
        capture,
        processorFactory: (_) async => FakeProcessor(),
      );
      await controller.start();
      Future<void>? nestedStop;
      var nested = false;
      controller.addListener(() {
        if (controller.state == CaptureState.stopping && !nested) {
          nested = true;
          nestedStop = controller.stop();
          unawaited(controller.start());
        }
      });
      final stopped = controller.stop();
      await stopped;
      await nestedStop;
      expect(identical(stopped, nestedStop), true);
      expect(capture.stops, 1);
      expect(capture.streams, hasLength(1));
      await controller.shutdown();
      controller.dispose();
    },
  );
}
