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
