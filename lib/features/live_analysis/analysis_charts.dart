import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'analysis_view_source.dart';
import 'chart_labels.dart';
import 'live_scroll_clock.dart';
import 'pitch_bands.dart';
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
    this.exactHeight = false,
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

  /// [height] is final: a graph sized to fill its space doesn't also grow
  /// with the text size.
  final bool exactHeight;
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
        height: widget.expanded || widget.exactHeight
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
  TextPainter text(String value, {double? width}) => width == null
      ? chartLabel(value, labelStyle, scaler)
      : (TextPainter(
          text: TextSpan(text: value, style: labelStyle),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
        )..layout(maxWidth: width));
  void label(Canvas canvas, String value, Offset position) =>
      text(value).paint(canvas, position);

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    if (area.width <= 0 || area.height <= 0) return;
    final plot = RRect.fromRectAndRadius(
      area,
      Radius.circular(edgeToEdge ? 0 : 6),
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
    // The empty-state caption is laid out first and its space kept, so axis
    // and band labels give way to it instead of printing over it.
    final empty = frames.isEmpty ? _placeholder(area) : null;
    final (now, spanUs) = controller.viewWindow(viewNow.value);
    double x(int time) => area.right - (now - time) / spanUs * area.width;
    double y(double hz) =>
        area.bottom -
        (spectrogram ? (hz / 5000).clamp(0, 1) : (hz - 65) / (maxPitch - 65)) *
            area.height;
    canvas.save();
    canvas.clipRRect(plot);
    if (spectrogram) {
      final paint = Paint();
      // At most one column per 2 px, every Nth frame by timestamp, so columns
      // stay put instead of flickering as it scrolls.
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
      final reserved = [if (empty != null) empty.$3];
      if (showPitchBands) {
        for (final band in PitchBand.values) {
          // The outer bands stop: very low isn't "more masculine" and very high
          // isn't "more feminine".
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
            Paint()..color = band.fill(colors, strong: expanded),
          );
          // Label in the largest part of the band not covered by the target.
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
            final box = (at & caption.size).inflate(3);
            if (!reserved.any(box.overlaps)) {
              caption.paint(canvas, at);
              reserved.add(box);
            }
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
          Paint()..color = PitchBands.targetFill(colors, strong: expanded),
        );
        canvas.drawRect(
          target,
          Paint()
            ..color = PitchBands.target(colors).withValues(alpha: .8)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1,
        );
        if (target.height > text('Your target').height + 6) {
          final caption = text('Your target');
          final at = Offset(area.right - caption.width - 8, target.top + 4);
          final box = (at & caption.size).inflate(3);
          if (!reserved.any(box.overlaps)) {
            caption.paint(canvas, at);
            reserved.add(box);
          }
        }
      }
      final grid = Paint()
        ..color = colors.onSurface.withValues(alpha: ChartStyle.pitchGridAlpha)
        ..strokeWidth = 1;
      for (final tick in _pitchTicks) {
        final py = y(tick.toDouble());
        canvas.drawLine(Offset(area.left, py), Offset(area.right, py), grid);
      }
      // Labels go under the trace, so the line always wins.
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
      // Dots on every Nth frame by timestamp, so they don't hop as it scrolls.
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
      _emptyCaptions(canvas, area, empty);
      return;
    }
    final gap = text('5000 Hz').height + 10;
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
    // Over the colours (they'd be hidden underneath), so a little less faint.
    paintInsideLabels(
      canvas,
      area,
      ticks: ticks,
      y: y,
      times: timeMarkers(now, spanUs.toDouble(), controller.timelineUs != null),
      style: labelStyle.copyWith(
        color: colors.onSurface.withValues(
          alpha: ChartStyle.spectrogramLabelAlpha,
        ),
      ),
      scaler: scaler,
      reserved: [if (empty != null) empty.$3],
      unlabelled: const {5000},
    );
    _emptyCaptions(canvas, area, empty);
  }

  List<int> get _pitchTicks {
    final first = (65 / gridStep).ceil() * gridStep;
    return [for (var v = first; v <= maxPitch; v += gridStep) v];
  }

  /// Faint Hz and time labels inside the plot, under the trace, never
  /// overlapping.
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
    TextPainter text(String value) => chartLabel(value, faint, scaler);
    void tag(TextPainter p, Offset at) {
      p.paint(canvas, at);
      taken.add(Rect.fromLTWH(at.dx - 3, at.dy - 1, p.width + 6, p.height + 2));
    }

    final ticks = _pitchTicks;
    final labelHeight = text('450 Hz').height;
    final pxPerStep = gridStep / (maxPitch - 65) * area.height;
    var every = 1;
    while (pxPerStep * every < labelHeight + 6) {
      every *= 2;
    }
    for (final tick in ticks) {
      if ((tick ~/ gridStep) % every != 0) continue;
      final py = y(tick.toDouble());
      final caption = text('$tick Hz');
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
      if (taken.any((r) => r.overlaps(box))) continue;
      tag(caption, at);
    }
    final times = timeMarkers(now, spanUs, controller.timelineUs != null);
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

  /// The caption of an empty graph, where it goes and the space it keeps.
  (TextPainter, Offset, Rect) _placeholder(Rect area) {
    final caption = text(
      controller.active
          ? 'Waiting for sound'
          // A recording under review, before Play: there's nothing to start.
          : controller.timelineUs != null
          ? 'Play to see the recording'
          : 'Start to see your voice',
      width: math.max(0, area.width - 12),
    );
    final at = area.center - Offset(caption.width / 2, caption.height / 2);
    return (caption, at, (at & caption.size).inflate(4));
  }

  void _emptyCaptions(
    Canvas canvas,
    Rect area,
    (TextPainter, Offset, Rect)? empty,
  ) {
    if (empty != null) {
      empty.$1.paint(canvas, empty.$2);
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
