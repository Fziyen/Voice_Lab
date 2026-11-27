import 'dart:math';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/core/audio/audio_capture_service.dart';
import 'package:voice_trainer/core/dsp/analysis_worker.dart';
import 'package:voice_trainer/core/models/analysis_frame.dart';

void main() {
  test('concurrent close callers await the same native release', () async {
    final worker = await AnalysisWorker.create(
      const CaptureFormat(48000, 1, 'Synthetic ownership regression'),
    );
    final processing = worker.process(Uint8List(6000), 62500);
    final first = worker.close();
    final second = worker.close();
    await processing;
    await Future.wait([first, second]);
    expect(identical(first, second), true);
    expect(() => worker.process(Uint8List(2), 62521), throwsStateError);
  });

  test('25 native isolate restarts never retain pre-reset evidence', () async {
    final data = ByteData(2400 * 2);
    for (var i = 0; i < 2400; i++) {
      data.setInt16(
        i * 2,
        (10000 * sin(2 * pi * 180 * i / 48000)).round(),
        Endian.little,
      );
    }
    final pcm = data.buffer.asUint8List();
    for (var restart = 0; restart < 25; restart++) {
      final worker = await AnalysisWorker.create(
        const CaptureFormat(48000, 1, 'Synthetic restart test'),
      );
      try {
        AnalysisFrame? frame;
        for (var block = 0; block < 10; block++) {
          frame = await worker.process(pcm, (block + 1) * 50000) ?? frame;
        }
        expect(frame?.f0, closeTo(180, 5));
        expect(
          await worker.process(Uint8List(2), 500021, discontinuity: true),
          isNull,
        );
      } finally {
        await worker.close();
      }
    }
  });
  test(
    'real worker isolate -> native FFI -> typed pitch/spectrum; close/restart',
    () async {
      final worker = await AnalysisWorker.create(
        const CaptureFormat(44100, 2, 'Synthetic test only'),
      );
      AnalysisFrame? last;
      for (var block = 0; block < 20; block++) {
        final data = ByteData(2205 * 4);
        for (var i = 0; i < 2205; i++) {
          final value = (10000 * sin(2 * pi * 240 * (block * 2205 + i) / 44100))
              .round();
          data.setInt16(i * 4, value, Endian.little);
          data.setInt16(i * 4 + 2, value, Endian.little);
        }
        last =
            await worker.process(
              data.buffer.asUint8List(),
              (block + 1) * 50000,
            ) ??
            last;
      }
      expect(last!.f0, closeTo(240, 5));
      expect(last.sampleRate, 44100);
      expect(last.spectrumDb.length, 513);
      expect(last.formants, isNull);
      final empty = await worker.process(
        Uint8List(4),
        1000001,
        discontinuity: true,
      );
      expect(empty, isNull);
      await worker.close();
      await worker.close();
      final second = await AnalysisWorker.create(
        const CaptureFormat(48000, 1, 'Test'),
      );
      expect(await second.process(Uint8List(6000), 62500), isNotNull);
      await second.close();
    },
  );
}
