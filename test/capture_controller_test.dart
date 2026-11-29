import 'dart:async';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/core/audio/audio_capture_service.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_controller.dart';
import 'test_doubles.dart';

void main() {
  test(
    'permission denied is recoverable; Start/Stop/Start clears values',
    () async {
      final capture = FakeCapture()..denied = true;
      final processors = <FakeProcessor>[];
      final controller = LiveAnalysisController(
        capture,
        processorFactory: (_) async {
          final p = FakeProcessor()..next = testFrame();
          processors.add(p);
          return p;
        },
      );
      await controller.start();
      expect(controller.state, CaptureState.denied);
      expect(capture.capturing, false);
      capture.denied = false;
      await controller.start();
      expect(controller.active, true);
      capture.stream.add(Uint8List(4800));
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(controller.current?.f0, 180);
      expect(controller.publicationAgeMs, greaterThanOrEqualTo(0));
      // The line starts once a second frame agrees (no onset "hooks").
      expect(controller.pitchTrace.last.hz, isNull);
      processors.last.next = testFrame(time: 120000);
      capture.stream.add(Uint8List(4800));
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(controller.pitchTrace.last.hz, closeTo(180, 1e-9));
      expect(controller.current?.formants, isNotNull);
      await controller.stop();
      expect(capture.capturing, false);
      expect(processors.first.closed, true);
      expect(controller.current, isNull);
      expect(controller.history, isEmpty);
      expect(controller.pitchTrace, isEmpty);
      await controller.start();
      expect(controller.active, true);
      expect(controller.current, isNull);
      expect(controller.pitchTrace, isEmpty);
      capture.stream.addError(StateError('device disconnected'));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(controller.state, CaptureState.error);
      expect(capture.capturing, false);
      await controller.shutdown();
      controller.dispose();
    },
  );
  test('Stop during permission request cannot leave capture running', () async {
    final capture = FakeCapture()..permission = Completer<void>();
    final controller = LiveAnalysisController(
      capture,
      processorFactory: (_) async => FakeProcessor(),
    );
    final start = controller.start(), stop = controller.stop();
    capture.permission!.complete();
    await start;
    await stop;
    expect(capture.capturing, false);
    expect(controller.state, CaptureState.stopped);
    await controller.shutdown();
    controller.dispose();
  });
  test(
    'unexpected end stops; oversized buffer drops and resets rather than growing',
    () async {
      final capture = FakeCapture(),
          processor = FakeProcessor()
            ..next = testFrame(f0: null, formants: null);
      final controller = LiveAnalysisController(
        capture,
        processorFactory: (_) async => processor,
      );
      await controller.start();
      capture.stream.add(Uint8List(200001));
      capture.stream.add(Uint8List.fromList([255, 0, 64, 0]));
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(controller.droppedBatches, 1);
      expect(processor.sawGap, true);
      expect(processor.lastBytes, [0, 64, 0]);
      expect(processor.lastTime, 100002 * 1000000 ~/ 48000);
      expect(controller.current?.f0, isNull);
      expect(controller.current?.formants, isNull);
      await capture.stream.close();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(capture.capturing, false);
      expect(controller.state, CaptureState.error);
      await controller.shutdown();
      controller.dispose();
    },
  );
  test('lost audio keeps what was already measured on the graphs', () async {
    final capture = FakeCapture(), processor = FakeProcessor();
    final controller = LiveAnalysisController(
      capture,
      processorFactory: (_) async => processor,
    );
    await controller.start();
    for (var i = 0; i < 3; i++) {
      processor.next = testFrame(time: 100000 + i * 20000);
      capture.stream.add(Uint8List(4800));
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
    final measured = controller.history.length;
    expect(measured, 3);
    expect(controller.pitchTrace.last.hz, isNotNull);
    // The analysis falls behind and the input buffer overflows.
    capture.stream.add(Uint8List(200001));
    expect(controller.droppedBatches, 1);
    expect(controller.current, isNull);
    expect(controller.history.length, measured);
    expect(controller.pitchTrace.where((p) => p.hz != null), isNotEmpty);
    // The line does not bridge the lost audio.
    processor.next = testFrame(time: 300000);
    capture.stream.add(Uint8List(4800));
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(controller.history.length, measured + 1);
    expect(controller.pitchTrace.last.breakBefore, isTrue);
    await controller.shutdown();
    controller.dispose();
  });
  test('a slow analysis pass shorter than a second loses no audio', () async {
    final capture = FakeCapture(), processor = FakeProcessor();
    final controller = LiveAnalysisController(
      capture,
      processorFactory: (_) async => processor,
    );
    await controller.start();
    // 800 ms of audio arriving at once (e.g. after a UI stall).
    for (var i = 0; i < 8; i++) {
      capture.stream.add(Uint8List(9600));
    }
    expect(controller.droppedBatches, 0);
    await controller.shutdown();
    controller.dispose();
  });
  test('PCM16 arbitrary byte splits and stereo averaging', () {
    final decoder = Pcm16Decoder(2);
    final bytes = ByteData(8)
      ..setInt16(0, 16384, Endian.little)
      ..setInt16(2, -16384, Endian.little)
      ..setInt16(4, 8192, Endian.little)
      ..setInt16(6, 24576, Endian.little);
    expect(decoder.decode(bytes.buffer.asUint8List(0, 3)), isEmpty);
    expect(decoder.decode(bytes.buffer.asUint8List(3)), [0, 0.5]);
    decoder.decode(Uint8List(1));
    decoder.reset();
    expect(decoder.decode(Uint8List(4)), [0]);
  });
}
