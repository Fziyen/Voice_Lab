import 'dart:math' as math;
import 'dart:typed_data';

/// Equal-temperament helpers for a descriptive pitch-matching exercise.
/// Targets stay inside the native 65–600 Hz analysis range.
abstract final class PitchNotes {
  static const minHz = 65.0, maxHz = 600.0;
  static const _names = [
    'C',
    'C#',
    'D',
    'D#',
    'E',
    'F',
    'F#',
    'G',
    'G#',
    'A',
    'A#',
    'B',
  ];

  /// MIDI note number for [hz] (A4 = 69 = 440 Hz), unrounded.
  static double midi(double hz) => 69 + 12 * math.log(hz / 440) / math.ln2;
  static double hz(int midi) => 440 * math.pow(2, (midi - 69) / 12).toDouble();
  static String name(int midi) => '${_names[midi % 12]}${midi ~/ 12 - 1}';

  /// Signed deviation of [sungHz] from [targetHz] in cents.
  static double cents(double sungHz, double targetHz) =>
      1200 * math.log(sungHz / targetHz) / math.ln2;

  /// Supported whole notes (C2 ≈ 65.4 Hz … D5 ≈ 587 Hz).
  static List<int> get supported => [
    for (var m = 36; m <= 74; m++)
      if (hz(m) >= minHz && hz(m) <= maxHz) m,
  ];

  /// Nearest supported note to [hzValue].
  static int nearest(double hzValue) {
    final notes = supported;
    final m = midi(hzValue.clamp(minHz, maxHz)).round();
    return m.clamp(notes.first, notes.last);
  }
}

/// Counts time spent within tolerance of the target. A "match" is a
/// continuous hold of [holdUs]. Frames without pitch break the hold;
/// short gaps up to [gapUs] (consonants, breaths) are bridged.
class PitchMatchTracker {
  PitchMatchTracker({
    this.toleranceCents = 50,
    this.holdUs = 1000000,
    this.gapUs = 250000,
  });
  final double toleranceCents;
  final int holdUs, gapUs;
  int? _holdStartUs, _lastInUs, _lastTimestampUs;
  int matches = 0;
  double? lastCents;

  /// Microseconds of the current in-tolerance hold, or 0.
  int heldUs(int nowUs) =>
      _holdStartUs == null ? 0 : math.max(0, nowUs - _holdStartUs!);
  double progress(int nowUs) => (heldUs(nowUs) / holdUs).clamp(0, 1);

  /// Returns true when this frame completes a new match.
  bool add(int timestampUs, double? f0, double targetHz) {
    if (_lastTimestampUs != null && timestampUs <= _lastTimestampUs!) {
      return false;
    }
    _lastTimestampUs = timestampUs;
    if (f0 == null || !f0.isFinite || f0 <= 0) {
      lastCents = null;
      if (_lastInUs != null && timestampUs - _lastInUs! > gapUs) {
        _holdStartUs = null;
      }
      return false;
    }
    final c = PitchNotes.cents(f0, targetHz);
    lastCents = c;
    if (c.abs() > toleranceCents) {
      _holdStartUs = null;
      _lastInUs = null;
      return false;
    }
    if (_lastInUs != null && timestampUs - _lastInUs! > gapUs) {
      _holdStartUs = null;
    }
    _holdStartUs ??= timestampUs;
    _lastInUs = timestampUs;
    if (timestampUs - _holdStartUs! >= holdUs) {
      matches++;
      _holdStartUs = null;
      _lastInUs = null;
      return true;
    }
    return false;
  }

  void reset() {
    _holdStartUs = _lastInUs = _lastTimestampUs = null;
    lastCents = null;
  }
}

/// A soft reference tone: fundamental plus gentle 2nd/3rd harmonics with
/// 30 ms raised-cosine fades, as 16-bit mono PCM WAV bytes.
Uint8List synthesizeToneWav(
  double hz, {
  int rate = 44100,
  double seconds = 1.6,
  double amplitude = .35,
}) {
  if (!hz.isFinite || hz <= 0 || hz >= rate / 2) {
    throw ArgumentError.value(hz, 'hz');
  }
  final n = (rate * seconds).round();
  final fade = (rate * .03).round();
  final bytes = Uint8List(44 + n * 2);
  final d = ByteData.sublistView(bytes);
  void tag(int o, String s) => bytes.setRange(o, o + s.length, s.codeUnits);
  tag(0, 'RIFF');
  d.setUint32(4, 36 + n * 2, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  d.setUint32(16, 16, Endian.little);
  d.setUint16(20, 1, Endian.little);
  d.setUint16(22, 1, Endian.little);
  d.setUint32(24, rate, Endian.little);
  d.setUint32(28, rate * 2, Endian.little);
  d.setUint16(32, 2, Endian.little);
  d.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  d.setUint32(40, n * 2, Endian.little);
  for (var i = 0; i < n; i++) {
    final t = i / rate, w = 2 * math.pi * hz * t;
    var v = math.sin(w) + .35 * math.sin(2 * w) + .12 * math.sin(3 * w);
    v /= 1.47;
    final edge = math.min(i, n - 1 - i);
    if (edge < fade) v *= .5 - .5 * math.cos(math.pi * edge / fade);
    d.setInt16(
      44 + i * 2,
      (v * amplitude * 32767).round().clamp(-32768, 32767),
      Endian.little,
    );
  }
  return bytes;
}
