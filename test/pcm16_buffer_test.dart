import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/core/audio/audio_capture_service.dart';
import 'package:voice_trainer/core/audio/pcm16_buffer.dart';

void main() {
  test(
    'bounded ingress owns its snapshots and uses a complete-sample clock',
    () {
      final buffer = Pcm16Buffer(const CaptureFormat(48000, 2, 'Synthetic'));
      expect(buffer.capacityBytes, 28800);
      final source = Uint8List.fromList([1, 2, 3]);
      buffer.add(source);
      source.fillRange(0, 3, 0);
      final first = buffer.take()!;
      expect(first.bytes, [1, 2, 3]);
      expect(first.endTimeUs, 0);
      buffer.add(Uint8List.fromList([4, 5, 6, 7, 8]));
      final second = buffer.take()!;
      expect(second.endTimeUs, 2 * 1000000 ~/ 48000);
      expect(first.bytes, [1, 2, 3]);
      expect(second.discontinuity, false);
      expect(buffer.take(), isNull);
    },
  );

  test(
    'overflow drops older pending data and resumes on stereo boundaries',
    () {
      final buffer = Pcm16Buffer(
        const CaptureFormat(8000, 2, 'Synthetic'),
        maxMilliseconds: 1,
      );
      buffer.add(Uint8List(29));
      expect(
        buffer.add(Uint8List.fromList([91, 92, 93, 10, 11, 12, 13])),
        true,
      );
      final batch = buffer.take()!;
      expect(batch.bytes, [10, 11, 12, 13]);
      expect(batch.discontinuity, true);
      expect(batch.generation, 1);
      expect(batch.endTimeUs, 1125); // Nine received stereo samples, not one.
      buffer.add(Uint8List.fromList([20, 21, 22, 23]));
      expect(buffer.take()!.discontinuity, false);
    },
  );

  test('oversized/odd chunks advance clock but cannot stitch across loss', () {
    final buffer = Pcm16Buffer(
      const CaptureFormat(8000, 2, 'Synthetic'),
      maxMilliseconds: 1,
    );
    expect(buffer.add(Uint8List(33)), true);
    expect(buffer.length, 0);
    expect(buffer.take(), isNull);
    for (var i = 0; i < 3; i++) {
      buffer.add(Uint8List.fromList([255]));
      expect(buffer.take(), isNull); // Skip incomplete old channel sample.
    }
    buffer.add(Uint8List.fromList([1, 2, 3, 4]));
    final batch = buffer.take()!;
    expect(batch.bytes, [1, 2, 3, 4]);
    expect(batch.discontinuity, true);
    expect(batch.endTimeUs, 1250);
    final generation = buffer.generation;
    expect(buffer.add(Uint8List(0)), false);
    expect(buffer.generation, generation);
    buffer.clear();
    expect(buffer.length, 0);
    expect(buffer.receivedBytes, 0);
    buffer.add(Uint8List(4));
    expect(buffer.take()!.endTimeUs, 125);
  });

  test('invalid format/capacity is rejected before allocation', () {
    for (final format in [
      const CaptureFormat(0, 1, 'Invalid'),
      const CaptureFormat(48000, 0, 'Invalid'),
      const CaptureFormat(192001, 1, 'Invalid'),
      const CaptureFormat(48000, 9, 'Invalid'),
    ]) {
      expect(() => Pcm16Buffer(format), throwsArgumentError);
    }
    for (final duration in [0, -1, 1001]) {
      expect(
        () => Pcm16Buffer(
          const CaptureFormat(48000, 1, 'Synthetic'),
          maxMilliseconds: duration,
        ),
        throwsArgumentError,
      );
    }
  });

  test('fragmented 1–8 channel PCM matches exact known sample averages', () {
    for (var channels = 1; channels <= 8; channels++) {
      const frames = 31;
      final bytes = ByteData(frames * channels * 2);
      final expected = Float32List(frames);
      for (var i = 0; i < frames; i++) {
        var sum = 0.0;
        for (var c = 0; c < channels; c++) {
          final value = ((i * 787 + c * 1193) % 65536) - 32768;
          bytes.setInt16((i * channels + c) * 2, value, Endian.little);
          sum += value / 32768;
        }
        expected[i] = sum / channels;
      }
      for (var stride = 1; stride <= channels * 2 + 1; stride++) {
        final decoder = Pcm16Decoder(channels);
        final actual = <double>[];
        final input = bytes.buffer.asUint8List();
        for (var start = 0; start < input.length; start += stride) {
          final end = (start + stride).clamp(0, input.length);
          actual.addAll(
            decoder.decode(Uint8List.sublistView(input, start, end)),
          );
          expect(decoder.decode(Uint8List(0)), isEmpty);
        }
        expect(actual, expected, reason: '$channels channels / stride $stride');
        decoder.decode(Uint8List.fromList([255]));
        decoder.reset();
        expect(decoder.decode(Uint8List(channels * 2)), [0]);
      }
    }
  });
}
