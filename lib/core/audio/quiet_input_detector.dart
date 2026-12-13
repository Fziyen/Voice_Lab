import 'dart:collection';

/// Spots a microphone that hears speech too quietly for the silence gate:
/// some Android phones deliver their unprocessed source at −70 to −60 dBFS,
/// so Live says "No voice" until you shout. It only reads frame levels.
///
/// Over the last 8 s of microphone time (400 frames of 20 ms) it looks for
/// sound clearly above the background that still never reaches the gate. A
/// normal microphone crosses the gate as soon as you speak, and silence or
/// a steady hum has no such spread, so neither sets it off.
class QuietInputDetector {
  QuietInputDetector({this.frames = 400});

  /// How many frames to judge at once.
  final int frames;
  final _levels = ListQueue<double>();
  // Judged every 25 frames (0.5 s), first as soon as the window is full.
  int _sinceCheck = 24;

  /// The engine's silence gate (voice_dsp.c).
  static const gateDb = -55.0;

  /// Where a boost aims to put the loud end of your speech.
  static const targetDb = -40.0;

  /// The background must stay under the gate after the boost.
  static const backgroundCeilingDb = -58.0;
  static const minBoostDb = 12.0, maxBoostDb = 30.0, stepDb = 6.0;

  /// Adds one frame's level. Returns the boost to offer, in dB, when the
  /// last [frames] frames look like speech the gate can't hear; else null.
  double? add(double rmsDb) {
    if (!rmsDb.isFinite) return null;
    _levels.addLast(rmsDb);
    if (_levels.length > frames) _levels.removeFirst();
    if (_levels.length < frames || ++_sinceCheck < 25) return null;
    _sinceCheck = 0;
    return judge(_levels);
  }

  /// The boost to offer for these frame levels, or null.
  static double? judge(Iterable<double> levels) {
    final sorted = levels.where((l) => l.isFinite).toList()..sort();
    if (sorted.isEmpty) return null;
    final heard = sorted.where((l) => l >= gateDb).length;
    // The gate already hears this microphone now and then.
    if (heard * 100 >= sorted.length) return null;
    double at(double p) => sorted[((sorted.length - 1) * p).round()];
    final loud = at(.95), background = at(.10);
    if (loud >= gateDb || loud < -80) return null;
    // No sound clearly above the background: silence or a steady hum.
    if (loud - background < 12) return null;
    final room = [
      targetDb - loud,
      backgroundCeilingDb - background,
    ].reduce((a, b) => a < b ? a : b);
    final stepped = (room / stepDb).floorToDouble() * stepDb;
    return stepped.clamp(minBoostDb, maxBoostDb);
  }

  void reset() {
    _levels.clear();
    _sinceCheck = 24;
  }
}
