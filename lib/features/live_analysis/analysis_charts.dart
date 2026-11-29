import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'analysis_view_source.dart';
import 'pitch_bands.dart';
import 'live_scroll_clock.dart';
import 'pitch_trace_path.dart';

class AnalysisChart extends StatefulWidget {
  const AnalysisChart({
    super.key,
    required this.controller,
    this.spectrogram = false,
    this.goal,
    this.showFormants = true,
    this.height = 160,
    this.showPitchBands = true,
    this.expanded = false,
    double? maxPitch,
    this.pitchPartition,
    this.gridStep = ChartStyle.defaultGridStep,
    this.edgeToEdge = false,
  }) : maxPitch = maxPitch ?? ChartStyle.maxPitch;
  final AnalysisViewSource controller;
  final bool spectrogram, showFormants;
  final RangeValues? goal;
  final double height;
  final bool showPitchBands, expanded;
  final double maxPitch;
  final RangeValues? pitchPartition;

  /// Hz between horizontal pitch grid lines.
  final int gridStep;

  /// Square corners, for graphs that run to the screen edges.
  final bool edgeToEdge;
  @override
  State<AnalysisChart> createState() => _AnalysisChartState();
}

class _AnalysisChartState extends State<AnalysisChart>
    with SingleTickerProviderStateMixin, LiveScrollClock {
  AnalysisViewSource get controller => widget.controller;
  @override
  AnalysisViewSource get clockSource => widget.controller;
  @override
  bool get clockWanted => !widget.spectrogram;

  @override
  void didUpdateWidget(covariant AnalysisChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    swapClockSource(oldWidget.controller);
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: controller.timelineUs != null
        ? 'Recorded acoustic graph. Cursor is the current audio playback timestamp. Pitch line breaks at pauses.'
        : widget.spectrogram
        ? 'Live widget.spectrogram, frequency in Hz, last eight seconds'
        : 'Smoothed pitch history in Hz, last eight seconds, up to ${widget.maxPitch.toStringAsFixed(0)} Hz. Pitch line breaks at pauses. Numeric pitch updates every half-second and retains the last detected value for up to 1.5 seconds during pauses.',
    child: RepaintBoundary(
      child: SizedBox(
        height: widget.expanded
            ? widget.height
            : widget.height *
                  math.min(MediaQuery.textScalerOf(context).scale(1), 2),
        width: double.infinity,
        child: CustomPaint(
          painter: _ChartPainter(
            controller,
            viewClock,
            widget.spectrogram,
            widget.goal,
            widget.showFormants,
            Theme.of(context).colorScheme,
            MediaQuery.textScalerOf(context),
            Theme.of(context).textTheme.labelSmall!.copyWith(
              fontSize: widget.expanded
                  ? ChartStyle.expandedLabelSize
                  : ChartStyle.labelSize,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            widget.showPitchBands,
            widget.expanded,
            widget.maxPitch,
            widget.pitchPartition,
            widget.gridStep,
            widget.edgeToEdge,
          ),
        ),
      ),
    ),
  );
}

class _ChartPainter extends CustomPainter {
  _ChartPainter(
    this.controller,
    this.viewNow,
    this.spectrogram,
    this.goal,
    this.showFormants,
    this.colors,
    this.scaler,
    this.labelStyle,
    this.showPitchBands,
    this.expanded,
    this.maxPitch,
    this.pitchPartition,
    this.gridStep,
    this.edgeToEdge,
  ) : super(repaint: Listenable.merge([controller, viewNow]));
  final AnalysisViewSource controller;
  final ValueNotifier<double?> viewNow;
  final bool spectrogram, showFormants;
  final RangeValues? goal;
  final ColorScheme colors;
  final TextScaler scaler;
  final TextStyle labelStyle;
  final bool showPitchBands, expanded;
  final double maxPitch;
  final RangeValues? pitchPartition;
  final int gridStep;
  final bool edgeToEdge;
  TextPainter text(String value, {double width = double.infinity}) =>
      TextPainter(
        text: TextSpan(text: value, style: labelStyle),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout(maxWidth: width);
  void label(Canvas canvas, String value, Offset position) =>
      text(value).paint(canvas, position);

  @override
  void paint(Canvas canvas, Size size) {
    // Pitch graphs use every pixel: labels are drawn inside the plot.
    // Spectrograms keep their outside axis.
    final Rect area;
    if (spectrogram) {
      final axis = text('5000').width + 9;
      final bottom = text('now').height + 10;
      final top = text('Hz').height + text('5000').height / 2 + 8;
      area = Rect.fromLTRB(axis, top, size.width - 4, size.height - bottom);
    } else {
      area = Offset.zero & size;
    }
    if (area.width <= 0 || area.height <= 0) return;
    final plot = RRect.fromRectAndRadius(
      area,
      Radius.circular(edgeToEdge && !spectrogram ? 0 : 6),
    );
    canvas.drawRRect(
      plot,
      Paint()
        // No wash on AMOLED black, so OLED pixels stay off.
        ..color = colors.surface.toARGB32() == 0xff000000
            ? Colors.transparent
            : colors.onSurface.withValues(alpha: ChartStyle.plotAlpha),
    );
    final frames = controller.history;
    final now =
        controller.timelineUs ??
        viewNow.value?.round() ??
        (frames.isEmpty ? 0 : frames.last.timestampUs);
    final spanUs = controller.timelineUs == null
        ? 8000000.0
        : math.min(controller.historySeconds * 1000000, math.max(1000000, now));
    double x(int time) => area.right - (now - time) / spanUs * area.width;
    double y(double hz) =>
        area.bottom -
        (spectrogram ? (hz / 5000).clamp(0, 1) : (hz - 65) / (maxPitch - 65)) *
            area.height;
    canvas.save();
    canvas.clipRRect(plot);
    if (spectrogram) {
      final paint = Paint();
      // At ~50 frames/s, draw at most one column per 2 px: every Nth frame
      // chosen by timestamp, so the same columns (and formant dots) stay
      // put as the spectrogram scrolls rather than flickering.
      const hopUs = frameHopUs;
      final every = frameStride(hopUs / spanUs * area.width, 2);
      final drawn = <int>[
        for (var i = 0; i < frames.length; i++)
          if (isStrideFrame(frames[i].timestampUs, every)) i,
      ];
      for (var k = 0; k < drawn.length; k++) {
        final frame = frames[drawn[k]];
        final next = k + 1 < drawn.length ? frames[drawn[k + 1]] : null;
        final left = x(frame.timestampUs),
            right = x(
              next != null &&
                      next.timestampUs - frame.timestampUs <=
                          math.max(150000, every * hopUs * 2)
                  ? next.timestampUs
                  : frame.timestampUs + math.max(50000, every * hopUs),
            );
        for (var row = 0; row < 140; row++) {
          final low = row * 5000 / 140, high = (row + 1) * 5000 / 140;
          final start = (low * frame.fftSize / frame.analysisRate)
              .floor()
              .clamp(0, 512);
          final end = (high * frame.fftSize / frame.analysisRate).ceil().clamp(
            1,
            513,
          );
          var db = -100.0;
          for (var bin = start; bin < end; bin++) {
            db = math.max(db, frame.spectrumDb[bin]);
          }
          final intensity = ((db + 90) / 75).clamp(0.0, 1.0);
          paint.color = Color.lerp(
            colors.surface,
            colors.secondary,
            intensity,
          )!;
          canvas.drawRect(
            Rect.fromLTRB(left, y(high), right, y(low) + .5),
            paint,
          );
        }
        if (showFormants && frame.formants != null) {
          final dot = Paint()..color = colors.tertiary;
          for (final f in frame.formants!) {
            canvas.drawCircle(Offset(left, y(f)), 2, dot);
          }
        }
      }
    } else {
      // Band names and the target caption, kept clear of the Hz and time
      // labels.
      final reserved = <Rect>[];
      if (showPitchBands) {
        for (final band in PitchBand.values) {
          // Practice categories move the inner boundaries, but the outer
          // bands still stop: very low isn't "more masculine" and very high
          // isn't "more feminine", it's just outside the usual ranges.
          final p = pitchPartition;
          final bandLow = p == null
              ? band.lower
              : [
                  math.min(PitchBand.masculine.lower, p.start),
                  p.start,
                  p.end,
                ][band.index];
          final bandHigh = p == null
              ? band.upper
              : [
                  p.start,
                  p.end,
                  math.max(PitchBand.feminine.upper, p.end),
                ][band.index];
          canvas.drawRect(
            Rect.fromLTRB(area.left, y(bandHigh), area.right, y(bandLow)),
            Paint()
              ..color = band
                  .tone(colors)
                  .withValues(alpha: expanded ? .25 : .12),
          );
          // Put the label in the largest uncovered part of the guide, so the
          // personal target remains distinct instead of hiding another label.
          var low = bandLow, high = math.min(bandHigh, maxPitch);
          if (low >= high) continue;
          if (goal != null && goal!.start < high && goal!.end > low) {
            final below = (goal!.start - low).clamp(0.0, high - low);
            final above = (high - goal!.end).clamp(0.0, high - low);
            if (above > below) {
              low = goal!.end;
            } else {
              high = goal!.start;
            }
          }
          if (y(low) - y(high) > text(band.label).height + 6) {
            final caption = text(band.label);
            final at = Offset(
              area.right - caption.width - 8,
              (y(high) + y(low) - caption.height) / 2,
            );
            caption.paint(canvas, at);
            reserved.add((at & caption.size).inflate(3));
          }
        }
      }
      if (goal != null) {
        final target = Rect.fromLTRB(
          area.left,
          y(goal!.end),
          area.right,
          y(goal!.start),
        );
        canvas.drawRect(
          target,
          Paint()
            ..color = Color.alphaBlend(
              colors.primary.withValues(alpha: expanded ? .28 : .15),
              colors.surface,
            ),
        );
        canvas.drawRect(
          target,
          Paint()
            ..color = colors.primary.withValues(alpha: .6)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1,
        );
        if (target.height > text('Your target').height + 6) {
          final caption = text('Your target');
          final at = Offset(area.right - caption.width - 8, target.top + 4);
          caption.paint(canvas, at);
          reserved.add((at & caption.size).inflate(3));
        }
      }
      // Grid behind the voice: a line every [gridStep] Hz.
      final grid = Paint()
        ..color = colors.onSurface.withValues(alpha: ChartStyle.pitchGridAlpha)
        ..strokeWidth = 1;
      for (final tick in _pitchTicks) {
        final py = y(tick.toDouble());
        canvas.drawLine(Offset(area.left, py), Offset(area.right, py), grid);
      }
      // Faint labels go under the voice, so the line and dots always win.
      _pitchOverlay(canvas, area, now, spanUs.toDouble(), y, reserved);
      final trace = controller.pitchTrace;
      final path = pitchTracePath(trace, x, y);
      canvas.drawPath(
        path,
        Paint()
          ..color = colors.primary.withValues(alpha: .7)
          ..style = PaintingStyle.stroke
          ..strokeWidth = expanded
              ? ChartStyle.connectorWidth + .5
              : ChartStyle.connectorWidth
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..isAntiAlias = true,
      );
      // A dot for each detected pitch, joined by the line. When frames are
      // closer than a dot apart only every Nth frame gets one, chosen by
      // its timestamp (not its position on screen), so each moment keeps
      // its dot as the graph scrolls instead of dots hopping around.
      final r = expanded ? ChartStyle.dotRadius + .8 : ChartStyle.dotRadius;
      final dot = Paint()..color = colors.primary;
      for (final point in pitchDotPoints(
        trace,
        pxPerHop: frameHopUs / spanUs * area.width,
        minGapPx: r * 2 + 1.5,
      )) {
        final px = x(point.timestampUs);
        if (px < area.left - r || px > area.right + r) continue;
        canvas.drawCircle(Offset(px, y(point.hz!)), r, dot);
      }
      if (trace.isNotEmpty && trace.last.hz != null) {
        final head = Offset(
          math.min(x(trace.last.timestampUs), area.right - 4),
          y(trace.last.hz!),
        );
        canvas.drawCircle(
          head,
          7,
          Paint()..color = colors.primary.withValues(alpha: .25),
        );
        canvas.drawCircle(head, 4, Paint()..color = colors.primary);
      }
      if (controller.timelineUs != null) {
        // Replay cursor.
        canvas.drawLine(
          Offset(area.right - 1, area.top),
          Offset(area.right - 1, area.bottom),
          Paint()
            ..color = colors.tertiary
            ..strokeWidth = 2,
        );
      }
    }
    if (!spectrogram) {
      canvas.restore();
      _emptyCaptions(canvas, area, frames.isEmpty);
      return;
    }
    // Evenly spaced ticks on the spectrogram, as dense as the height allows.
    final gap = text('100').height + 10;
    final ticks = ChartStyle.ticks(0, 5000, area.height, gap, [
      1000,
      2500,
      5000,
    ]);
    for (final tick in ticks) {
      final py = y(tick.toDouble());
      canvas.drawLine(
        Offset(area.left, py),
        Offset(area.right, py),
        Paint()
          ..color = colors.onSurface.withValues(alpha: ChartStyle.gridAlpha),
      );
    }
    if (controller.timelineUs != null) {
      canvas.drawLine(
        Offset(area.right - 1, area.top),
        Offset(area.right - 1, area.bottom),
        Paint()
          ..color = colors.tertiary
          ..strokeWidth = 2,
      );
    }
    canvas.restore();
    for (final tick in ticks) {
      label(
        canvas,
        '$tick',
        Offset(0, y(tick.toDouble()) - text('$tick').height / 2),
      );
    }
    label(canvas, 'Hz', Offset.zero);
    label(
      canvas,
      controller.timelineUs == null
          ? '−8 s'
          : '${((now - spanUs.round()) / 1000000).toStringAsFixed(1)} s',
      Offset(area.left, area.bottom + 7),
    );
    label(
      canvas,
      controller.timelineUs == null
          ? '−4 s'
          : '${((now - spanUs / 2).clamp(0, now) / 1000000).toStringAsFixed(1)} s',
      Offset(area.center.dx - text('−4 s').width / 2, area.bottom + 7),
    );
    label(
      canvas,
      controller.timelineUs == null
          ? 'now'
          : '${(now / 1000000).toStringAsFixed(1)} s',
      Offset(
        area.right -
            text(
              controller.timelineUs == null
                  ? 'now'
                  : '${(now / 1000000).toStringAsFixed(1)} s',
            ).width,
        area.bottom + 7,
      ),
    );
    _emptyCaptions(canvas, area, frames.isEmpty);
  }

  /// Grid lines every [gridStep] Hz across the pitch axis.
  List<int> get _pitchTicks {
    final first = (65 / gridStep).ceil() * gridStep;
    return [for (var v = first; v <= maxPitch; v += gridStep) v];
  }

  /// Hz labels on the grid lines and the time markers: plain, barely
  /// visible text inside the plot, drawn beneath the pitch line and never on
  /// top of the band names or each other.
  void _pitchOverlay(
    Canvas canvas,
    Rect area,
    int now,
    double spanUs,
    double Function(double) y,
    List<Rect> reserved,
  ) {
    final taken = [...reserved];
    final faint = labelStyle.copyWith(
      color: colors.onSurface.withValues(alpha: ChartStyle.faintLabelAlpha),
    );
    TextPainter text(String value) => TextPainter(
      text: TextSpan(text: value, style: faint),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();
    void tag(TextPainter p, Offset at) {
      p.paint(canvas, at);
      taken.add(Rect.fromLTWH(at.dx - 3, at.dy - 1, p.width + 6, p.height + 2));
    }

    final ticks = _pitchTicks;
    final labelHeight = text('450 Hz').height;
    final pxPerStep = gridStep / (maxPitch - 65) * area.height;
    // Label every line if there's room, otherwise every 2nd, 4th…
    var every = 1;
    while (pxPerStep * every < labelHeight + 6) {
      every *= 2;
    }
    for (final tick in ticks) {
      if ((tick ~/ gridStep) % every != 0) continue;
      final py = y(tick.toDouble());
      final caption = text('$tick Hz');
      // Just above its line, or just below when the line hugs the top.
      var top = py - caption.height - 2;
      if (top < area.top + 2) top = py + 2;
      if (top + caption.height > area.bottom - 2) continue;
      final at = Offset(area.left + 6, top);
      final box = Rect.fromLTWH(
        at.dx - 3,
        at.dy - 1,
        caption.width + 6,
        caption.height + 2,
      );
      // Never stack one label on another.
      if (taken.any((r) => r.overlaps(box))) continue;
      tag(caption, at);
    }
    final replay = controller.timelineUs != null;
    final times = [
      (
        replay
            ? '${((now - spanUs.round()) / 1000000).clamp(0, double.infinity).toStringAsFixed(1)} s'
            : '−8 s',
        0.0,
      ),
      (
        replay
            ? '${((now - spanUs / 2).clamp(0, now) / 1000000).toStringAsFixed(1)} s'
            : '−4 s',
        .5,
      ),
      (replay ? '${(now / 1000000).toStringAsFixed(1)} s' : 'now', 1.0),
    ];
    for (final (value, at) in times) {
      final caption = text(value);
      final left = (area.left + area.width * at - caption.width * at).clamp(
        area.left + 6,
        area.right - caption.width - 6,
      );
      final pos = Offset(left, area.bottom - caption.height - 4);
      final box = Rect.fromLTWH(
        pos.dx - 3,
        pos.dy - 1,
        caption.width + 6,
        caption.height + 2,
      );
      if (taken.any((r) => r.overlaps(box))) continue;
      tag(caption, pos);
    }
  }

  void _emptyCaptions(Canvas canvas, Rect area, bool empty) {
    if (empty) {
      final placeholder = text(
        controller.active ? 'Waiting for sound' : 'Start to see your voice',
        width: area.width - 12,
      );
      placeholder.paint(
        canvas,
        area.center - Offset(placeholder.width / 2, placeholder.height / 2),
      );
    } else if (!spectrogram &&
        controller.current?.f0 != null &&
        controller.current!.f0! > maxPitch) {
      final caption = text(
        'Pitch above ${maxPitch.toStringAsFixed(0)} Hz view',
        width: area.width - 12,
      );
      caption.paint(canvas, Offset(area.left + 6, area.top + 4));
    }
  }

  @override
  bool shouldRepaint(covariant _ChartPainter old) =>
      old.controller != controller ||
      old.viewNow != viewNow ||
      old.spectrogram != spectrogram ||
      old.goal != goal ||
      old.showFormants != showFormants ||
      old.showPitchBands != showPitchBands ||
      old.expanded != expanded ||
      old.maxPitch != maxPitch ||
      old.pitchPartition != pitchPartition ||
      old.colors != colors ||
      old.scaler != scaler ||
      old.labelStyle != labelStyle;
}
