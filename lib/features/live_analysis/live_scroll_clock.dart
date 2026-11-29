import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'analysis_view_source.dart';

/// Shared sizes and styling so every graph in the app reads the same way.
abstract final class ChartStyle {
  /// Pitch axis top (Hz) for every pitch graph, small or expanded.
  static const maxPitch = 450.0;

  /// Card graph heights: phones / wider layouts. Spectrograms are shorter.
  static const compactHeight = 240.0, wideHeight = 280.0;
  static const spectrogramHeight = 200.0;
  static double height(double width) =>
      width >= 520 ? wideHeight : compactHeight;

  static const labelSize = 11.0, expandedLabelSize = 12.0;
  static const gridAlpha = .07, plotAlpha = .025;
  static const lineWidth = 3.0;

  /// Pitch graphs: a dot per detected pitch joined by a thinner line, over
  /// horizontal lines every [defaultGridStep] Hz (adjustable in Settings).
  static const dotRadius = 2.4, connectorWidth = 2.0;
  static const pitchGridAlpha = .13;

  /// Hz and time labels inside pitch graphs: there if you look, never in
  /// the way.
  static const faintLabelAlpha = .32;

  /// Spectrogram labels sit on top of the colours, so slightly stronger.
  static const spectrogramLabelAlpha = .5;

  /// Small (card) pitch graphs always use this spacing.
  static const compactGridStep = 100;
  static const defaultGridStep = 50;

  /// Evenly spaced ticks from [start] to [end] that leave at least
  /// [minGapPx] between labels on an axis [extentPx] tall.
  static List<int> ticks(
    double start,
    double end,
    double extentPx,
    double minGapPx,
    List<int> steps,
  ) {
    final range = end - start;
    var step = steps.last;
    for (final s in steps) {
      if (range <= 0 || extentPx <= 0) break;
      if (s / range * extentPx >= minGapPx) {
        step = s;
        break;
      }
    }
    final first = (start / step).ceil() * step;
    return [for (var v = first; v <= end; v += step) v];
  }
}

/// Smooth live scrolling shared by the pitch and formant graphs: the view
/// clock advances every display frame and is eased toward the newest analysed
/// frame (shown ~70 ms behind so the line head is drawn), instead of jumping
/// whenever a ~50 ms batch arrives. Replay, idle and reduced-motion views use
/// the newest frame time (`viewClock.value == null`).
mixin LiveScrollClock<T extends StatefulWidget>
    on State<T>, SingleTickerProviderStateMixin<T> {
  AnalysisViewSource get clockSource;

  /// Whether this graph wants smooth scrolling at all (e.g. not spectrograms).
  bool get clockWanted => true;

  late final Ticker _clockTicker = createTicker(_tick);
  final viewClock = ValueNotifier<double?>(null);
  int? _lastTs;
  Duration _lastArrival = Duration.zero;
  Duration? _previous;
  double? _viewNow;
  static const _lagUs = 70000, _idleUs = 400000;

  bool get _wantsTicker =>
      clockWanted &&
      clockSource.timelineUs == null &&
      clockSource.active &&
      clockSource.history.isNotEmpty &&
      !MediaQuery.disableAnimationsOf(context);

  @override
  void initState() {
    super.initState();
    clockSource.addListener(syncClock);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    syncClock();
  }

  /// Call from didUpdateWidget when the source may have changed.
  void swapClockSource(AnalysisViewSource old) {
    if (old != clockSource) {
      old.removeListener(syncClock);
      clockSource.addListener(syncClock);
      _resetClock();
    }
    syncClock();
  }

  void _resetClock() {
    _lastTs = null;
    _previous = null;
    _viewNow = null;
    viewClock.value = null;
  }

  void syncClock() {
    if (!mounted) return;
    if (_wantsTicker) {
      if (!_clockTicker.isActive) {
        _previous = null;
        _clockTicker.start();
      }
    } else {
      if (_clockTicker.isActive) _clockTicker.stop();
      _resetClock();
    }
  }

  void _tick(Duration elapsed) {
    final frames = clockSource.history;
    if (frames.isEmpty || !clockSource.active) {
      _clockTicker.stop();
      _resetClock();
      return;
    }
    final ts = frames.last.timestampUs;
    if (ts != _lastTs) {
      _lastTs = ts;
      _lastArrival = elapsed;
    }
    final sinceUs = (elapsed - _lastArrival).inMicroseconds;
    if (sinceUs > _idleUs) {
      // No new audio: hold still and let the frame scheduler go idle.
      _clockTicker.stop();
      return;
    }
    final target = ts + sinceUs - _lagUs.toDouble();
    final dt = _previous == null ? 0 : (elapsed - _previous!).inMicroseconds;
    _previous = elapsed;
    final view = _viewNow;
    _viewNow = view == null || (target - view).abs() > 300000
        ? target
        : view + dt + (target - view - dt) * .12;
    viewClock.value = _viewNow;
  }

  @override
  void dispose() {
    clockSource.removeListener(syncClock);
    _clockTicker.dispose();
    viewClock.dispose();
    super.dispose();
  }
}
