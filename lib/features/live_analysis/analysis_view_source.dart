import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import '../../core/models/analysis_frame.dart';
import 'pitch_trace.dart';

abstract interface class AnalysisViewSource implements Listenable {
  List<AnalysisFrame> get history;
  List<PitchTracePoint> get pitchTrace;
  AnalysisFrame? get current;
  bool get active;
  int? get timelineUs;
  double get historySeconds;
}

extension AnalysisViewWindow on AnalysisViewSource {
  /// The right edge of the visible graph and the span it shows, in µs: the
  /// last 8 s live (scrolled by [viewNow]), or the playback position in a
  /// replay.
  (int now, double spanUs) viewWindow(double? viewNow) {
    final frames = history;
    final now =
        timelineUs ??
        viewNow?.round() ??
        (frames.isEmpty ? 0 : frames.last.timestampUs);
    final spanUs = timelineUs == null
        ? 8000000.0
        : math.min(historySeconds * 1000000, math.max(1000000, now)).toDouble();
    return (now, spanUs);
  }
}
