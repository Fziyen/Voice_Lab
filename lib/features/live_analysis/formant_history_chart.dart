import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../../core/models/analysis_frame.dart';
import 'analysis_view_source.dart';
import 'chart_labels.dart';
import 'live_scroll_clock.dart';

/// F1–F3 history. Gaps are never interpolated.
class FormantHistoryChart extends StatefulWidget {
  const FormantHistoryChart({
    super.key,
    required this.controller,
    this.height = ChartStyle.compactHeight,
    this.expanded = false,
    this.fill = false,
  });
  final AnalysisViewSource controller;
  final double height;
  final bool expanded;

  /// Takes all the height it is given, like [expanded], but keeps the card
  /// style.
  final bool fill;
  @override
  State<FormantHistoryChart> createState() => _FormantHistoryChartState();
}

class _FormantHistoryChartState extends State<FormantHistoryChart>
    with SingleTickerProviderStateMixin, LiveScrollClock {
  AnalysisViewSource get controller => widget.controller;
  double get height => widget.height;
  bool get expanded => widget.expanded;
  bool get fills => widget.expanded || widget.fill;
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
          height: fills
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
        if (fills) Expanded(child: graph) else graph,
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
  TextPainter text(String value) => chartLabel(value, labelStyle, scaler);
  @override
  void paint(Canvas canvas, Size size) {
    // Labels go inside the plot, under the tracks.
    final area = Offset.zero & size;
    if (area.width <= 0 || area.height <= 0) return;
    double y(double hz) => area.bottom - hz / 5000 * area.height;
    final frames = controller.history;
    final (now, spanUs) = controller.viewWindow(viewNow.value);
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
    final ticks = ChartStyle.ticks(
      0,
      5000,
      area.height,
      text('5000 Hz').height + 10,
      [1000, 2500, 5000],
    );
    for (final tick in ticks) {
      canvas.drawLine(
        Offset(area.left, y(tick.toDouble())),
        Offset(area.right, y(tick.toDouble())),
        Paint()
          ..color = colors.onSurface.withValues(alpha: ChartStyle.gridAlpha),
      );
    }
    bool usable(AnalysisFrame frame) {
      final formants = frame.formants;
      return formants != null &&
          !frame.silent &&
          !frame.clipped &&
          formants.length == 3 &&
          !formants.any((f) => !f.isFinite || f <= 0 || f > 5000);
    }

    // Laid out first, so the axis labels give way to it.
    final message = frames.any(usable)
        ? null
        : (TextPainter(
            text: TextSpan(
              text: 'Formants unavailable',
              style: labelStyle.copyWith(fontSize: 12),
            ),
            textDirection: TextDirection.ltr,
            textScaler: scaler,
          )..layout(maxWidth: math.max(0, area.width - 12)));
    final messageAt = message == null
        ? null
        : area.center - Offset(message.width / 2, message.height / 2);
    paintInsideLabels(
      canvas,
      area,
      ticks: ticks,
      y: y,
      times: timeMarkers(now, spanUs.toDouble(), controller.timelineUs != null),
      style: labelStyle.copyWith(
        color: colors.onSurface.withValues(alpha: ChartStyle.faintLabelAlpha),
      ),
      scaler: scaler,
      reserved: [if (message != null) (messageAt! & message.size).inflate(4)],
      unlabelled: const {5000},
    );
    canvas.save();
    canvas.clipRect(area);
    for (var track = 0; track < 3; track++) {
      Offset? previous;
      int? previousTime;
      final paint = Paint()
        ..color = [colors.secondary, colors.tertiary, colors.primary][track]
        ..strokeWidth = 2;
      for (final frame in frames) {
        if (!usable(frame)) {
          previous = null;
          previousTime = null;
          continue;
        }
        final formants = frame.formants!;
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
    message?.paint(canvas, messageAt!);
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
