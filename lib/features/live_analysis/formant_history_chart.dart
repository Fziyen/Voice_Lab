import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'analysis_view_source.dart';
import 'live_scroll_clock.dart';

/// Native formant history only. Gaps/unavailable estimates never interpolate.
/// Three labelled tracks with distinct dash patterns; no resonance score.
class FormantHistoryChart extends StatefulWidget {
  const FormantHistoryChart({
    super.key,
    required this.controller,
    this.height = ChartStyle.compactHeight,
    this.expanded = false,
  });
  final AnalysisViewSource controller;
  final double height;
  final bool expanded;
  @override
  State<FormantHistoryChart> createState() => _FormantHistoryChartState();
}

class _FormantHistoryChartState extends State<FormantHistoryChart>
    with SingleTickerProviderStateMixin, LiveScrollClock {
  AnalysisViewSource get controller => widget.controller;
  double get height => widget.height;
  bool get expanded => widget.expanded;
  @override
  AnalysisViewSource get clockSource => widget.controller;

  @override
  void didUpdateWidget(covariant FormantHistoryChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    swapClockSource(oldWidget.controller);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final graph = Semantics(
      label:
          'F1, F2 and F3 formant frequency history, last eight seconds. Missing measurements leave gaps. Numerical values above.',
      child: RepaintBoundary(
        child: SizedBox(
          height: expanded
              ? null
              : height * math.min(MediaQuery.textScalerOf(context).scale(1), 2),
          width: double.infinity,
          child: CustomPaint(
            painter: _FormantPainter(
              controller,
              viewClock,
              colors,
              MediaQuery.textScalerOf(context),
              Theme.of(context).textTheme.labelSmall!.copyWith(
                fontSize: expanded
                    ? ChartStyle.expandedLabelSize
                    : ChartStyle.labelSize,
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 16,
          runSpacing: 4,
          children: [
            for (var i = 0; i < 3; i++)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'F${i + 1}',
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                  const SizedBox(width: 6),
                  SizedBox(
                    width: 24,
                    height: 12,
                    child: CustomPaint(
                      painter: _LegendStroke(
                        i,
                        [colors.secondary, colors.tertiary, colors.primary][i],
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (expanded) Expanded(child: graph) else graph,
      ],
    );
  }
}

class _FormantPainter extends CustomPainter {
  _FormantPainter(
    this.controller,
    this.viewNow,
    this.colors,
    this.scaler,
    this.labelStyle,
  ) : super(repaint: Listenable.merge([controller, viewNow]));
  final AnalysisViewSource controller;
  final ValueNotifier<double?> viewNow;
  final ColorScheme colors;
  final TextScaler scaler;
  final TextStyle labelStyle;
  TextPainter text(String value) => TextPainter(
    text: TextSpan(text: value, style: labelStyle),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
  )..layout();
  @override
  void paint(Canvas canvas, Size size) {
    final width = text('5000').width + 10;
    final area = Rect.fromLTRB(
      width,
      text('Hz').height + 12,
      size.width - 4,
      size.height - text('−8 s').height - 10,
    );
    if (area.width <= 0 || area.height <= 0) return;
    double y(double hz) => area.bottom - hz / 5000 * area.height;
    final frames = controller.history;
    final now =
        controller.timelineUs ??
        viewNow.value?.round() ??
        (frames.isEmpty ? 0 : frames.last.timestampUs);
    final spanUs = controller.timelineUs == null
        ? 8000000.0
        : math.min(controller.historySeconds * 1000000, math.max(1000000, now));
    double x(int timestamp) =>
        area.right - (now - timestamp) / spanUs * area.width;
    canvas.drawRRect(
      RRect.fromRectAndRadius(area, const Radius.circular(6)),
      Paint()
        // No wash on AMOLED black, so OLED pixels stay off.
        ..color = colors.surface.toARGB32() == 0xff000000
            ? Colors.transparent
            : colors.onSurface.withValues(alpha: ChartStyle.plotAlpha),
    );
    text('Hz').paint(canvas, Offset.zero);
    final ticks = ChartStyle.ticks(
      0,
      5000,
      area.height,
      text('5000').height + 10,
      [1000, 2500, 5000],
    );
    for (final tick in ticks) {
      final label = text('$tick');
      label.paint(canvas, Offset(0, y(tick.toDouble()) - label.height / 2));
      canvas.drawLine(
        Offset(area.left, y(tick.toDouble())),
        Offset(area.right, y(tick.toDouble())),
        Paint()
          ..color = colors.onSurface.withValues(alpha: ChartStyle.gridAlpha),
      );
    }
    text(
      controller.timelineUs == null
          ? '−8 s'
          : '${((now - controller.historySeconds * 1000000).clamp(0, now) / 1000000).toStringAsFixed(1)} s',
    ).paint(canvas, Offset(area.left, area.bottom + 7));
    text(
      controller.timelineUs == null
          ? '−4 s'
          : '${((now - spanUs / 2).clamp(0, now) / 1000000).toStringAsFixed(1)} s',
    ).paint(
      canvas,
      Offset(area.center.dx - text('−4 s').width / 2, area.bottom + 7),
    );
    text(
      controller.timelineUs == null
          ? 'now'
          : '${(now / 1000000).toStringAsFixed(1)} s',
    ).paint(canvas, Offset(area.right - text('now').width, area.bottom + 7));
    canvas.save();
    canvas.clipRect(area);
    var available = false;
    for (var track = 0; track < 3; track++) {
      Offset? previous;
      int? previousTime;
      final paint = Paint()
        ..color = [colors.secondary, colors.tertiary, colors.primary][track]
        ..strokeWidth = 2;
      for (final frame in frames) {
        final formants = frame.formants;
        if (formants == null ||
            frame.silent ||
            frame.clipped ||
            formants.length != 3 ||
            formants.any((f) => !f.isFinite || f <= 0 || f > 5000)) {
          previous = null;
          previousTime = null;
          continue;
        }
        available = true;
        final point = Offset(x(frame.timestampUs), y(formants[track]));
        if (previous != null &&
            frame.timestampUs - previousTime! > 0 &&
            frame.timestampUs - previousTime <= 150000) {
          final delta = point - previous;
          final length = delta.distance;
          final dash = track == 0
              ? length
              : track == 1
              ? 7.0
              : 2.0;
          if (length > 0) {
            for (
              var start = 0.0;
              start < length;
              start += dash + (track == 0 ? 0 : 4)
            ) {
              canvas.drawLine(
                previous + delta * (start / length),
                previous + delta * (math.min(start + dash, length) / length),
                paint,
              );
            }
          }
        }
        canvas.drawCircle(point, 2, paint);
        previous = point;
        previousTime = frame.timestampUs;
      }
    }
    if (!available) {
      final message = TextPainter(
        text: TextSpan(
          text: 'Formants unavailable',
          style: labelStyle.copyWith(fontSize: 12),
        ),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout(maxWidth: math.max(0, area.width - 12));
      message.paint(
        canvas,
        area.center - Offset(message.width / 2, message.height / 2),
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
  }

  @override
  bool shouldRepaint(covariant _FormantPainter old) =>
      old.controller != controller ||
      old.viewNow != viewNow ||
      old.colors != colors ||
      old.scaler != scaler ||
      old.labelStyle != labelStyle;
}

class _LegendStroke extends CustomPainter {
  const _LegendStroke(this.track, this.color);
  final int track;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2;
    if (track == 0) {
      canvas.drawLine(
        Offset(0, size.height / 2),
        Offset(size.width, size.height / 2),
        paint,
      );
      return;
    }
    for (var x = 0.0; x < size.width; x += track == 1 ? 11 : 6) {
      canvas.drawLine(
        Offset(x, size.height / 2),
        Offset(math.min(x + (track == 1 ? 7 : 2), size.width), size.height / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LegendStroke old) =>
      old.track != track || old.color != color;
}
