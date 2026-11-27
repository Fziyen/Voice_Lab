import 'dart:typed_data';
import 'audio_capture_service.dart';

/// One owned snapshot; later input cannot overwrite these bytes. Its clock
/// includes dropped input. Discontinuity resets decoder/native history.
class PcmBatch {
  const PcmBatch(
    this.bytes,
    this.endTimeUs,
    this.discontinuity,
    this.generation,
  );
  final Uint8List bytes;
  final int endTimeUs, generation;
  final bool discontinuity;
}

/// Fixed-capacity ingress on the capture isolate. No allocation per add().
/// One snapshot copy per drain is required for asynchronous worker ownership.
/// Overflow discards pending audio, changes generation, and resumes on a full
/// interleaved sample boundary. Never stitches audio across a dropped region.
class Pcm16Buffer {
  Pcm16Buffer(CaptureFormat format, {int maxMilliseconds = 150})
    : sampleRate = format.sampleRate,
      frameBytes = format.channels * 2 {
    if (sampleRate < 8000 ||
        sampleRate > 192000 ||
        format.channels < 1 ||
        format.channels > 8 ||
        maxMilliseconds < 1 ||
        maxMilliseconds > 1000) {
      throw ArgumentError('Unsupported PCM format/buffer duration');
    }
    _bytes = Uint8List(sampleRate * maxMilliseconds ~/ 1000 * frameBytes);
  }
  final int sampleRate, frameBytes;
  late final Uint8List _bytes;
  int _length = 0, _received = 0, _generation = 0;
  bool _gap = false;
  int get capacityBytes => _bytes.length;
  int get length => _length;
  int get receivedBytes => _received;
  int get generation => _generation;

  /// Returns true when input was dropped. Even oversized chunks advance the
  /// sample clock; callers must invalidate old results and notify immediately.
  bool add(Uint8List bytes) {
    if (bytes.isEmpty) return false;
    final sourceOffset = _received;
    _received += bytes.length;
    final overflow = _length + bytes.length > _bytes.length;
    if (overflow) {
      _length = 0;
      _gap = true;
      ++_generation;
      if (bytes.length > _bytes.length) return true;
    }
    final skip = _gap && _length == 0
        ? (frameBytes - sourceOffset % frameBytes) % frameBytes
        : 0;
    if (skip < bytes.length) {
      _bytes.setRange(_length, _length + bytes.length - skip, bytes, skip);
      _length += bytes.length - skip;
    }
    return overflow;
  }

  PcmBatch? take() {
    if (_length == 0) return null;
    final batch = PcmBatch(
      Uint8List.fromList(Uint8List.sublistView(_bytes, 0, _length)),
      (_received ~/ frameBytes) * 1000000 ~/ sampleRate,
      _gap,
      _generation,
    );
    _length = 0;
    _gap = false;
    return batch;
  }

  /// Session release only. Wipe owned storage and reset clock/gap metadata.
  void clear() {
    _bytes.fillRange(0, _bytes.length, 0);
    _length = _received = _generation = 0;
    _gap = false;
  }
}
