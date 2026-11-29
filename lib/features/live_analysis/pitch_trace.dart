import 'dart:collection';
import 'dart:math' as math;

class PitchTracePoint {
  const PitchTracePoint(this.timestampUs, this.hz, {this.breakBefore = false});
  final int timestampUs;

  /// Derived display pitch, never a replacement for native measurements.
  final double? hz;

  /// Capture loss/clipping is a hard boundary, unlike a short speech pause.
  final bool breakBefore;
}

/// Causal display filter for ~20 ms native pitch frames.
///
/// 1. A voiced segment starts only once two consecutive frames agree within
///    1.5 semitones, so unstable onset frames do not draw "hooks".
/// 2. Median of the last three accepted frames (log-frequency) removes
///    isolated octave errors while delaying real movement by only ~20 ms.
/// 3. A 25 ms time-constant exponential smoother removes frame jitter.
///    (Tuned in test/pitch_graph_accuracy_test.dart: larger windows visibly
///    flattened vibrato and fast intonation.)
/// 4. Jumps over seven semitones need three consistent frames, then the trace
///    reacquires at the measured pitch (no octave folding).
///
/// Withheld samples stay null. Native data is untouched.
class PitchTrace {
  PitchTrace({this.windowUs = 8000000, this.maxPoints = 450});
  final int windowUs, maxPoints;

  /// Gaps longer than this restart the filter (and break the drawn line).
  static const maxGapUs = 150000;

  /// The painter bridges unvoiced gaps up to this length, so consonants, a
  /// quick breath or a comma pause don't cut the line; sentence-length
  /// silences, and capture loss or clipping (hard breaks), still do. The
  /// drawn gap is ~100 ms longer than the silence (pitch must settle again),
  /// so 600 ms covers pauses up to about half a second.
  static const connectionGapUs = 600000;
  static const _smoothingUs = 25000.0;
  static const _medianSize = 3;

  final _points = <PitchTracePoint>[];
  late final List<PitchTracePoint> points = UnmodifiableListView(_points);
  final _recent = <double>[];
  int? _lastInputUs, _lastAcceptedUs;
  double? _smoothedLog, _pendingLog, _onsetLog;
  int _pendingCount = 0;

  static double _semitones(double a, double b) => (a - b).abs() * 12 / math.ln2;

  void _clearFilter() {
    _recent.clear();
    _smoothedLog = _pendingLog = _onsetLog = null;
    _lastAcceptedUs = null;
    _pendingCount = 0;
  }

  void reset() {
    _points.clear();
    _lastInputUs = null;
    _clearFilter();
  }

  /// Filters a recorded frame sequence in one pass (used for replay graphs).
  static List<PitchTracePoint> filterAll(
    Iterable<PitchTracePoint> raw, {
    int windowUs = 1 << 52,
    int maxPoints = 1 << 30,
  }) {
    final trace = PitchTrace(windowUs: windowUs, maxPoints: maxPoints);
    for (final p in raw) {
      trace.add(p.timestampUs, p.hz, discontinuity: p.breakBefore);
    }
    return trace.points;
  }

  void add(int timestampUs, double? measuredHz, {bool discontinuity = false}) {
    if (_lastInputUs == timestampUs) return;
    if (_lastInputUs != null && timestampUs < _lastInputUs!) reset();
    if (discontinuity ||
        (_lastInputUs != null && timestampUs - _lastInputUs! > maxGapUs)) {
      _clearFilter();
    }
    _lastInputUs = timestampUs;
    final valid =
        measuredHz != null &&
        measuredHz.isFinite &&
        measuredHz >= 65 &&
        measuredHz <= 600;
    double? display;
    if (!valid) {
      _clearFilter();
    } else {
      display = _accept(timestampUs, math.log(measuredHz));
    }
    _points.add(
      PitchTracePoint(
        timestampUs,
        display,
        breakBefore: discontinuity || (measuredHz != null && !valid),
      ),
    );
    final oldest = timestampUs - windowUs;
    var drop = 0;
    while (drop < _points.length && _points[drop].timestampUs < oldest) {
      drop++;
    }
    if (_points.length - drop > maxPoints) drop = _points.length - maxPoints;
    if (drop > 0) _points.removeRange(0, drop);
  }

  double? _accept(int timestampUs, double logHz) {
    // Onset: wait for two agreeing frames before drawing anything.
    if (_smoothedLog == null && _recent.isEmpty) {
      if (_onsetLog == null || _semitones(logHz, _onsetLog!) > 1.5) {
        _onsetLog = logHz;
        return null;
      }
      _recent.add(_onsetLog!);
      _onsetLog = null;
    }
    if (_smoothedLog != null && _semitones(logHz, _smoothedLog!) > 7) {
      final consistent =
          _pendingLog != null && _semitones(logHz, _pendingLog!) <= 1;
      _pendingCount = consistent ? _pendingCount + 1 : 1;
      _pendingLog = logHz;
      if (_pendingCount < 3) return null;
      // Sustained: reacquire at the measured pitch without octave folding.
      _clearFilter();
      _recent.add(logHz);
    } else {
      _pendingLog = null;
      _pendingCount = 0;
    }
    _recent.add(logHz);
    while (_recent.length > _medianSize) {
      _recent.removeAt(0);
    }
    final ordered = [..._recent]..sort();
    final middle = ordered.length ~/ 2;
    final median = ordered.length.isOdd
        ? ordered[middle]
        : (ordered[middle - 1] + ordered[middle]) / 2;
    final dt = _lastAcceptedUs == null ? 0 : timestampUs - _lastAcceptedUs!;
    final alpha = 1 - math.exp(-dt / _smoothingUs);
    _smoothedLog = _smoothedLog == null
        ? median
        : _smoothedLog! + alpha * (median - _smoothedLog!);
    _lastAcceptedUs = timestampUs;
    return math.exp(_smoothedLog!);
  }
}
