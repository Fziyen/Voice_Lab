import 'dart:math' as math;
import 'dart:typed_data';

/// Raises little-endian PCM16 audio by [db] decibels, saturating at full
/// scale. With no boost the same stream comes back untouched.
///
/// A pure gain leaves pitch and resonance as they are: the analysis only
/// compares the voice with itself, apart from the silence gates, which the
/// boost exists to clear.
Stream<Uint8List> applyInputGain(
  Stream<Uint8List> pcm,
  double db, {
  required int samplesPerSecond,
}) {
  if (!(db > 0)) return pcm;
  final gain = InputGain(db, samplesPerSecond: samplesPerSecond);
  return pcm.map(gain.process);
}

/// The gain itself, kept across stream chunks: a sample split between two
/// chunks is completed from the next one.
class InputGain {
  InputGain(double db, {required this.samplesPerSecond})
    : _db = db.clamp(0, 60).toDouble() {
    if (samplesPerSecond <= 0) throw ArgumentError('samplesPerSecond');
    _factor = math.pow(10, _db / 20).toDouble();
  }

  final int samplesPerSecond;
  double _db;
  late double _factor;
  int? _carry;
  int _blockSamples = 0, _blockClipped = 0;

  /// The boost in use. It drops 6 dB at a time when more than 1% of a
  /// second's samples reach full scale (a louder microphone plugged in),
  /// and never rises again within a recording.
  double get db => _db;

  /// Whole samples only; a trailing odd byte waits for the next chunk.
  Uint8List process(Uint8List bytes) {
    final carry = _carry;
    final total = bytes.length + (carry == null ? 0 : 1);
    final out = Uint8List(total & ~1);
    final data = ByteData.sublistView(out);
    var read = 0, write = 0;
    if (carry != null && bytes.isNotEmpty) {
      _put(data, 0, carry | (bytes[0] << 8));
      read = 1;
      write = 2;
      _carry = null;
    }
    while (read + 1 < bytes.length) {
      _put(data, write, bytes[read] | (bytes[read + 1] << 8));
      read += 2;
      write += 2;
    }
    if (read < bytes.length) _carry = bytes[read];
    return out;
  }

  void _put(ByteData data, int offset, int raw) {
    final sample = raw >= 0x8000 ? raw - 0x10000 : raw;
    final scaled = (sample * _factor).round();
    final clipped = scaled >= 32767 || scaled <= -32768;
    data.setInt16(offset, scaled.clamp(-32768, 32767), Endian.little);
    if (clipped) _blockClipped++;
    if (++_blockSamples < samplesPerSecond) return;
    if (_blockClipped * 100 > _blockSamples && _db > 0) {
      _db = math.max(0, _db - 6);
      _factor = math.pow(10, _db / 20).toDouble();
    }
    _blockSamples = _blockClipped = 0;
  }
}
