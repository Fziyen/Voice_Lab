import 'dart:collection';
import 'dart:math';
import 'analysis_frame.dart';

enum FormantWindowState { unavailable, acquiring, variable, steady }

/// Research prototype: temporal consistency is NOT accuracy or baseline consent.
/// Operates on actual display snapshots, not on all native analysis hops.
/// Provisional bounds are deliberately separate from the disabled baseline API.
class FormantWindowGate {
  FormantWindowGate({
    this.requiredWindowUs = windowUs,
    this.requiredSnapshots = minimumSnapshots,
  }) : assert(requiredWindowUs >= windowUs && requiredWindowUs <= 3000000),
       assert(requiredSnapshots >= minimumSnapshots && requiredSnapshots <= 60);
  final int requiredWindowUs, requiredSnapshots;
  final _frames = ListQueue<AnalysisFrame>();
  static const windowUs = 1000000, maxGapUs = 150000, minimumSnapshots = 12;
  FormantWindowState state = FormantWindowState.unavailable;
  List<double>? medians, ranges;
  int get snapshots => _frames.length;
  int get spanMs => _frames.length < 2
      ? 0
      : (_frames.last.timestampUs - _frames.first.timestampUs) ~/ 1000;

  void reset() {
    _frames.clear();
    medians = ranges = null;
    state = FormantWindowState.unavailable;
  }

  void add(AnalysisFrame? frame) {
    final values = frame?.formants;
    if (frame == null ||
        frame.f0 == null ||
        !frame.f0!.isFinite ||
        frame.f0! <= 0 ||
        frame.timestampUs < 0 ||
        frame.silent ||
        frame.clipped ||
        values == null ||
        values.length != 3 ||
        values.any(
          (v) => !v.isFinite || v <= 0 || v >= frame.analysisRate / 2,
        ) ||
        values[0] >= values[1] ||
        values[1] >= values[2]) {
      reset();
      return;
    }
    if (_frames.isNotEmpty) {
      final gap = frame.timestampUs - _frames.last.timestampUs;
      if (gap == 0) return; // Rebuilds cannot accumulate repeated snapshots.
      if (gap < 0 || gap > maxGapUs) reset();
    }
    _frames.add(frame);
    // Keep one boundary sample immediately before the one-second window.
    while (_frames.length > 2 &&
        frame.timestampUs - _frames.elementAt(1).timestampUs >=
            requiredWindowUs) {
      _frames.removeFirst();
    }
    while (_frames.length > 96) {
      _frames.removeFirst();
    }
    final centre = <double>[], spreads = <double>[];
    for (var i = 0; i < 3; i++) {
      final sorted = _frames.map((f) => f.formants![i]).toList()..sort();
      final middle = sorted.length ~/ 2;
      centre.add(
        sorted.length.isOdd
            ? sorted[middle]
            : (sorted[middle - 1] + sorted[middle]) / 2,
      );
      spreads.add(sorted.last - sorted.first);
    }
    medians = List.unmodifiable(centre);
    ranges = List.unmodifiable(spreads);
    // Diagnostic bounds only: not corpus-validated eligibility or confidence.
    final variable = List.generate(
      3,
      (i) => spreads[i] > max(30, centre[i] * .05),
    ).any((v) => v);
    state = variable
        ? FormantWindowState.variable
        : spanMs >= requiredWindowUs ~/ 1000 && snapshots >= requiredSnapshots
        ? FormantWindowState.steady
        : FormantWindowState.acquiring;
  }

  String get label => switch (state) {
    FormantWindowState.unavailable => 'Unavailable',
    FormantWindowState.acquiring => 'Collecting a one-second window',
    FormantWindowState.variable => 'Estimates vary across this window',
    FormantWindowState.steady => 'Estimates are steady across this window',
  };
}
