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
  }) : maxPitch = maxPitch ?? ChartStyle.maxPitch;
  final AnalysisViewSource controller;
  final bool spectrogram, showFormants;
  final RangeValues? goal;
  final double height;
  final bool showPitchBands, expanded;
  final double maxPitch;
  final RangeValues? pitchPartition;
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
    final axis = text('5000').width + 9;
    final bottom = text('now').height + 10;
    final top = text('Hz').height + text('5000').height / 2 + 8;
    final area = Rect.fromLTRB(axis, top, size.width - 4, size.height - bottom);
    if (area.width <= 0 || area.height <= 0) return;
    final plot = RRect.fromRectAndRadius(area, const Radius.circular(6));
    canvas.drawRRect(
      plot,
      Paint()..color = colors.onSurface.withValues(alpha: ChartStyle.plotAlpha),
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
      // At ~50 frames/s, draw at most one column per 2 px.
      final drawn = <int>[];
      for (var i = 0; i < frames.length; i++) {
        if (drawn.isEmpty ||
            x(frames[i].timestampUs) - x(frames[drawn.last].timestampUs) >= 2) {
          drawn.add(i);
        }
      }
      for (var k = 0; k < drawn.length; k++) {
        final frame = frames[drawn[k]];
        final next = k + 1 < drawn.length ? frames[drawn[k + 1]] : null;
        final left = x(frame.timestampUs),
            right = x(
              next != null && next.timestampUs - frame.timestampUs <= 150000
                  ? next.timestampUs
                  : frame.timestampUs + 50000,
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
      if (showPitchBands) {
        for (final band in PitchBand.values) {
          final bandLow = pitchPartition == null
              ? band.lower
              : [65.0, pitchPartition!.start, pitchPartition!.end][band.index];
          final bandHigh = pitchPartition == null
              ? band.upper
              : [pitchPartition!.start, pitchPartition!.end, 600.0][band.index];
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
            caption.paint(
              canvas,
              Offset(
                area.right - caption.width - 8,
                (y(high) + y(low) - caption.height) / 2,
              ),
            );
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
          caption.paint(
            canvas,
            Offset(area.right - caption.width - 8, target.top + 4),
          );
        }
      }
      final trace = controller.pitchTrace;
      final path = pitchTracePath(trace, x, y);
      canvas.drawPath(
        path,
        Paint()
          ..color = colors.primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = expanded
              ? ChartStyle.lineWidth + .5
              : ChartStyle.lineWidth
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..isAntiAlias = true,
      );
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
    }
    // Evenly spaced ticks on every graph, as dense as the height allows.
    final gap = text('100').height + 10;
    final ticks = spectrogram
        ? ChartStyle.ticks(0, 5000, area.height, gap, [1000, 2500, 5000])
        : ChartStyle.ticks(100, maxPitch, area.height, gap, [50, 100, 200]);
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
    if (frames.isEmpty) {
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
