import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../../app/analysis_widgets.dart';
import '../../app/design_tokens.dart';
import '../../app/page_widgets.dart';
import '../../core/models/resonance.dart';
import '../live_analysis/intonation.dart';
import '../live_analysis/pitch_bands.dart';
import '../practice_sessions/session_graphs.dart' show sessionTime;
import '../practice_sessions/session_repository.dart';

/// One saved, analysed session reduced to the values the trend needs.
class ProgressPoint {
  const ProgressPoint({
    required this.created,
    required this.median,
    this.minimum,
    this.maximum,
    required this.durationUs,
    required this.name,
    this.intonation,
    this.resonance,
  });
  final DateTime created;
  final double median;
  final double? minimum, maximum;
  final int durationUs;
  final String name;

  /// Null for sessions analysed before intonation was measured, or with too
  /// little speech.
  final IntonationStats? intonation;

  /// The session's resonance reading (vowel-normalised shift) from the
  /// current meter; null without one, or until an older session's reading
  /// has been worked out again.
  final double? resonance;

  static double? _hz(Object? v) {
    if (v is! num) return null;
    final d = v.toDouble();
    return d.isFinite && d >= 30 && d <= 1200 ? d : null;
  }

  /// Saved sessions with a valid median, oldest first. Drafts and damaged or
  /// unanalysed sessions are excluded rather than estimated.
  static List<ProgressPoint> from(List<SessionEntry> entries) {
    final points = <ProgressPoint>[];
    for (final e in entries) {
      final s = e.session, summary = s?.summary;
      // Imported files may be old recordings: their import date isn't progress.
      if (!e.saved || s == null || summary == null || s.imported) continue;
      final median = _hz(summary['median_hz']) ?? _hz(summary['mean_hz']);
      if (median == null) continue;
      points.add(
        ProgressPoint(
          created: s.created,
          median: median,
          minimum: _hz(summary['minimum_hz']),
          maximum: _hz(summary['maximum_hz']),
          durationUs: s.durationUs,
          name: s.name,
          intonation: IntonationStats.fromJson(summary['intonation']),
          resonance: resonanceOf(summary),
        ),
      );
    }
    points.sort((a, b) => a.created.compareTo(b.created));
    return points;
  }

  /// A summary's resonance reading, only when the current meter made it.
  static double? resonanceOf(Map<String, dynamic>? summary) {
    final v = summary?['resonance_shift'];
    if (summary?['resonance_meter'] != Resonance.version ||
        v is! num ||
        !v.isFinite) {
      return null;
    }
    return v.toDouble();
  }
}

String _date(DateTime d) {
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final l = d.toLocal();
  return '${months[l.month - 1]} ${l.day}';
}

class ProgressOverview extends StatefulWidget {
  const ProgressOverview({
    super.key,
    required this.points,
    this.goal,
    this.showResonance = true,
  });
  final List<ProgressPoint> points;
  final RangeValues? goal;

  /// The Resonance trend; off when hidden in Settings.
  final bool showResonance;
  @override
  State<ProgressOverview> createState() => _ProgressOverviewState();
}

enum _Metric { pitch, intonation, resonance }

class _ProgressOverviewState extends State<ProgressOverview> {
  int? selected;
  _Metric metric = _Metric.pitch;
  static const maxPoints = 30;

  @override
  void didUpdateWidget(covariant ProgressOverview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.points.length != widget.points.length) selected = null;
    if (!widget.showResonance && metric == _Metric.resonance) {
      metric = _Metric.pitch;
      selected = null;
    }
  }

  @override
  Widget build(BuildContext context) => switch (metric) {
    _Metric.pitch => _pitch(context),
    _Metric.intonation => _intonation(context),
    _Metric.resonance => _resonance(context),
  };

  Widget _switcher() => Align(
    alignment: Alignment.centerLeft,
    child: SegmentedButton<_Metric>(
      // Large text shrinks a label rather than breaking it mid-word.
      segments: [
        const ButtonSegment(value: _Metric.pitch, label: _OneLine('Pitch')),
        const ButtonSegment(
          value: _Metric.intonation,
          label: _OneLine('Intonation'),
        ),
        if (widget.showResonance)
          const ButtonSegment(
            value: _Metric.resonance,
            label: _OneLine('Resonance'),
          ),
      ],
      selected: {metric},
      showSelectedIcon: false,
      onSelectionChanged: (v) => setState(() {
        metric = v.single;
        selected = null;
      }),
    ),
  );

  Widget _intonation(BuildContext context) {
    final all = [
      for (final p in widget.points)
        if (p.intonation != null) p,
    ];
    final latest = all.isEmpty ? null : all.last.intonation!;
    final change = all.length >= 2
        ? latest!.rangeSemitones - all.first.intonation!.rangeSemitones
        : null;
    String st(double v) => v.toStringAsFixed(1);
    return _valueTrend(
      context,
      all: all,
      value: (p) => p.intonation!.rangeSemitones,
      stats: [
        _Stat(
          label: 'Latest range',
          value: latest == null ? '—' : '${st(latest.rangeSemitones)} st',
        ),
        _Stat(
          label: 'Latest movement',
          value: latest == null ? '—' : '${st(latest.movement)} st/s',
        ),
        _Stat(
          label: 'Range since first',
          value: change == null
              ? '—'
              : '${change >= 0 ? '+' : '−'}${st(change.abs())} st',
        ),
      ],
      title: 'Pitch range per session',
      caption:
          'Spread of your pitch in semitones (st), whatever its level. Compare sessions reading the same text.',
      emptyNone:
          'Save a session with a few seconds of speech to start your intonation trend.',
      emptyOne: 'Save one more session with speech to see a trend.',
      semantics: (shown) =>
          'Pitch range trend, ${shown.length} sessions, from ${st(shown.first.intonation!.rangeSemitones)} to ${st(shown.last.intonation!.rangeSemitones)} semitones',
      detail: (p) =>
          '${p.name} • ${_date(p.created)} • range ${st(p.intonation!.rangeSemitones)} st'
          ' • movement ${st(p.intonation!.movement)} st/s • ${sessionTime(p.durationUs)}',
      axis: (v) => '${v.toStringAsFixed(0)} st',
    );
  }

  Widget _resonance(BuildContext context) {
    final all = [
      for (final p in widget.points)
        if (p.resonance != null) p,
    ];
    int score(ProgressPoint p) => Resonance.score(p.resonance!).round();
    final change = all.length >= 2 ? score(all.last) - score(all.first) : null;
    return _valueTrend(
      context,
      all: all,
      value: (p) => Resonance.score(p.resonance!),
      stats: [
        _Stat(
          label: 'Latest reading',
          value: all.isEmpty ? '—' : '${score(all.last)} / 100',
        ),
        _Stat(
          label: 'Latest sound',
          value: all.isEmpty ? '—' : Resonance.word(all.last.resonance!),
        ),
        _Stat(
          label: 'Since first reading',
          value: change == null
              ? '—'
              : '${change >= 0 ? '+' : '−'}${change.abs()}',
        ),
      ],
      title: 'Resonance per session',
      caption:
          '0 = darker, 100 = brighter. An estimate: compare sessions recorded the same way, ideally reading the same text.',
      emptyNone:
          'Save a session with some clear vowels to start your resonance trend.',
      emptyOne: 'Save one more session with clear vowels to see a trend.',
      semantics: (shown) =>
          'Resonance trend, ${shown.length} sessions, from ${score(shown.first)} to ${score(shown.last)} out of 100',
      detail: (p) =>
          '${p.name} • ${_date(p.created)} • ${score(p)} / 100, ${Resonance.word(p.resonance!).toLowerCase()}'
          ' • ${sessionTime(p.durationUs)}',
      axis: (v) => v.toStringAsFixed(0),
      top: 100,
      step: 25,
      marks: [
        (Resonance.score(Resonance.typicalMasculine), 'Typical masculine'),
        (Resonance.score(Resonance.typicalFeminine), 'Typical feminine'),
      ],
    );
  }

  /// One value per session: stats, a trend line and the tapped session.
  Widget _valueTrend(
    BuildContext context, {
    required List<ProgressPoint> all,
    required double Function(ProgressPoint) value,
    required List<Widget> stats,
    required String title,
    required String caption,
    required String emptyNone,
    required String emptyOne,
    required String Function(List<ProgressPoint> shown) semantics,
    required String Function(ProgressPoint) detail,
    required String Function(double) axis,
    double? top,
    double? step,
    List<(double, String)> marks = const [],
  }) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final shown = all.length > maxPoints
        ? all.sublist(all.length - maxPoints)
        : all;
    final pick = selected == null || selected! >= shown.length
        ? null
        : shown[selected!];
    return LabCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeading(
            title: 'Progress',
            icon: Icons.insights_rounded,
            accent: FeatureColors.growth(context),
          ),
          const SizedBox(height: LabSpace.md),
          _switcher(),
          const SizedBox(height: LabSpace.lg),
          TileGrid(minTileWidth: 100, children: stats),
          const SizedBox(height: LabSpace.xl),
          Text(title, style: theme.textTheme.titleSmall),
          Text(caption, style: theme.textTheme.bodySmall),
          const SizedBox(height: LabSpace.md),
          if (shown.length < 2)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: LabSpace.xl),
              child: Text(
                shown.isEmpty ? emptyNone : emptyOne,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
            )
          else
            Semantics(
              label: semantics(shown),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final size = Size(constraints.maxWidth, 200);
                  final painter = _ValueTrendPainter(
                    dates: [for (final p in shown) p.created],
                    values: [for (final p in shown) value(p)],
                    selected: selected,
                    line: scheme.primary,
                    grid: scheme.outlineVariant,
                    label: scheme.onSurfaceVariant,
                    surface: scheme.surface,
                    textStyle: theme.textTheme.labelSmall!,
                    axis: axis,
                    fixedTop: top,
                    fixedStep: step,
                    marks: marks,
                  );
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) => setState(() {
                      final i = painter.indexAt(d.localPosition.dx, size);
                      selected = i == selected ? null : i;
                    }),
                    child: CustomPaint(size: size, painter: painter),
                  );
                },
              ),
            ),
          if (pick != null) ...[
            const SizedBox(height: LabSpace.sm),
            DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(LabRadius.control),
              ),
              child: Padding(
                padding: const EdgeInsets.all(LabSpace.md),
                child: Text(
                  detail(pick),
                  style: theme.textTheme.bodySmall!.copyWith(
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ),
          ],
          if (all.length > maxPoints) ...[
            const SizedBox(height: LabSpace.sm),
            Text(
              'Showing the latest $maxPoints sessions.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }

  Widget _pitch(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final all = widget.points;
    final shown = all.length > maxPoints
        ? all.sublist(all.length - maxPoints)
        : all;
    final totalUs = all.fold<int>(0, (s, p) => s + p.durationUs);
    final change = all.length >= 2 ? all.last.median - all.first.median : null;
    final pick = selected == null ? null : shown[selected!];
    return LabCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeading(
            title: 'Progress',
            icon: Icons.insights_rounded,
            accent: FeatureColors.growth(context),
          ),
          const SizedBox(height: LabSpace.md),
          _switcher(),
          const SizedBox(height: LabSpace.lg),
          TileGrid(
            minTileWidth: 100,
            children: [
              _Stat(label: 'Saved sessions', value: '${all.length}'),
              _Stat(label: 'Practice time', value: sessionTime(totalUs)),
              _Stat(
                label: 'Latest median',
                value: all.isEmpty
                    ? '—'
                    : '${all.last.median.toStringAsFixed(0)} Hz',
              ),
              _Stat(
                label: 'Since first session',
                value: change == null
                    ? '—'
                    : '${change >= 0 ? '+' : '−'}${change.abs().toStringAsFixed(0)} Hz',
              ),
            ],
          ),
          const SizedBox(height: LabSpace.xl),
          Text('Median pitch per session', style: theme.textTheme.titleSmall),
          Text(
            'Dot = median voiced pitch • bar = lowest–highest${widget.goal == null ? '' : ' • band = your target'}',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: LabSpace.md),
          if (shown.length < 2)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: LabSpace.xl),
              child: Text(
                shown.isEmpty
                    ? 'Save an analysed practice session to start your trend.'
                    : 'Save one more analysed session to see a trend.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
            )
          else
            Semantics(
              label:
                  'Median pitch trend, ${shown.length} sessions, from ${shown.first.median.toStringAsFixed(0)} to ${shown.last.median.toStringAsFixed(0)} hertz',
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final size = Size(constraints.maxWidth, 200);
                  final painter = _TrendPainter(
                    points: shown,
                    goal: widget.goal,
                    selected: selected,
                    line: scheme.primary,
                    range: scheme.primary.withValues(alpha: .28),
                    band: PitchBands.targetGreen.withValues(alpha: .28),
                    grid: scheme.outlineVariant,
                    label: scheme.onSurfaceVariant,
                    surface: scheme.surface,
                    textStyle: theme.textTheme.labelSmall!,
                  );
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) => setState(() {
                      final i = painter.indexAt(d.localPosition.dx, size);
                      selected = i == selected ? null : i;
                    }),
                    child: CustomPaint(size: size, painter: painter),
                  );
                },
              ),
            ),
          if (pick != null) ...[
            const SizedBox(height: LabSpace.sm),
            DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(LabRadius.control),
              ),
              child: Padding(
                padding: const EdgeInsets.all(LabSpace.md),
                child: Text(
                  '${pick.name} • ${_date(pick.created)} • median ${pick.median.toStringAsFixed(1)} Hz'
                  '${pick.minimum != null && pick.maximum != null ? ' • ${pick.minimum!.toStringAsFixed(0)}–${pick.maximum!.toStringAsFixed(0)} Hz' : ''}'
                  ' • ${sessionTime(pick.durationUs)}',
                  style: theme.textTheme.bodySmall!.copyWith(
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ),
          ],
          if (all.length > maxPoints) ...[
            const SizedBox(height: LabSpace.sm),
            Text(
              'Showing the latest $maxPoints sessions.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});
  final String label, value;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // The value sits at the bottom, so values line up across a row even when
    // one label wraps.
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(LabRadius.control),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          LabSpace.md,
          LabSpace.sm + 2,
          LabSpace.md,
          LabSpace.sm + 2,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: theme.textTheme.bodySmall),
            const SizedBox(height: 2),
            Text(
              value,
              style: theme.textTheme.titleLarge!.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrendPainter extends CustomPainter {
  _TrendPainter({
    required this.points,
    required this.goal,
    required this.selected,
    required this.line,
    required this.range,
    required this.band,
    required this.grid,
    required this.label,
    required this.surface,
    required this.textStyle,
  });
  final TextStyle textStyle;
  final List<ProgressPoint> points;
  final RangeValues? goal;
  final int? selected;
  final Color line, range, band, grid, label, surface;
  static const left = 40.0, bottom = 22.0, top = 8.0, right = 8.0;

  (double, double) get _domain {
    var lo = double.infinity, hi = -double.infinity;
    for (final p in points) {
      lo = math.min(lo, p.minimum ?? p.median);
      hi = math.max(hi, p.maximum ?? p.median);
    }
    if (goal != null) {
      lo = math.min(lo, goal!.start);
      hi = math.max(hi, goal!.end);
    }
    lo = (lo / 50).floor() * 50.0;
    hi = (hi / 50).ceil() * 50.0;
    if (hi - lo < 100) hi = lo + 100;
    return (lo, hi);
  }

  double _x(int i, Size size) {
    final w = size.width - left - right;
    return left + (points.length == 1 ? w / 2 : w * i / (points.length - 1));
  }

  int indexAt(double dx, Size size) {
    var best = 0;
    for (var i = 1; i < points.length; i++) {
      if ((_x(i, size) - dx).abs() < (_x(best, size) - dx).abs()) best = i;
    }
    return best;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final (lo, hi) = _domain;
    final h = size.height - top - bottom;
    double y(double hz) => top + h * (1 - (hz - lo) / (hi - lo));
    TextPainter text(String s) => TextPainter(
      text: TextSpan(
        text: s,
        style: textStyle.copyWith(color: label, fontSize: 10),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final step = hi - lo > 300 ? 100.0 : 50.0;
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var v = lo; v <= hi + .1; v += step) {
      canvas.drawLine(
        Offset(left, y(v)),
        Offset(size.width - right, y(v)),
        gridPaint,
      );
      final t = text(v.toStringAsFixed(0));
      t.paint(canvas, Offset(left - t.width - 6, y(v) - t.height / 2));
    }
    if (goal != null) {
      canvas.drawRect(
        Rect.fromLTRB(left, y(goal!.end), size.width - right, y(goal!.start)),
        Paint()..color = band,
      );
    }
    final rangePaint = Paint()
      ..color = range
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      if (p.minimum == null || p.maximum == null) continue;
      canvas.drawLine(
        Offset(_x(i, size), y(p.minimum!)),
        Offset(_x(i, size), y(p.maximum!)),
        rangePaint,
      );
    }
    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final o = Offset(_x(i, size), y(points[i].median));
      i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );
    for (var i = 0; i < points.length; i++) {
      final o = Offset(_x(i, size), y(points[i].median));
      final r = i == selected ? 6.0 : 4.0;
      canvas.drawCircle(o, r + 2, Paint()..color = surface);
      canvas.drawCircle(o, r, Paint()..color = line);
    }
    if (selected != null) {
      final x = _x(selected!, size);
      canvas.drawLine(
        Offset(x, top),
        Offset(x, top + h),
        Paint()
          ..color = label.withValues(alpha: .5)
          ..strokeWidth = 1,
      );
    }
    final first = text(_date(points.first.created));
    first.paint(canvas, Offset(left, size.height - first.height));
    final last = text(_date(points.last.created));
    last.paint(
      canvas,
      Offset(size.width - right - last.width, size.height - last.height),
    );
  }

  @override
  bool shouldRepaint(covariant _TrendPainter old) =>
      old.points != points ||
      old.goal != goal ||
      old.selected != selected ||
      old.line != line;
}

/// One value per session, with dates along the bottom. The scale starts at
/// zero and either fits the values ([fixedTop] null: whole 2-unit steps
/// with headroom) or is fixed; [marks] are dashed reference lines.
class _ValueTrendPainter extends CustomPainter {
  _ValueTrendPainter({
    required this.dates,
    required this.values,
    required this.selected,
    required this.line,
    required this.grid,
    required this.label,
    required this.surface,
    required this.textStyle,
    required this.axis,
    this.fixedTop,
    this.fixedStep,
    this.marks = const [],
  });
  final List<DateTime> dates;
  final List<double> values;
  final int? selected;
  final Color line, grid, label, surface;
  final TextStyle textStyle;
  final String Function(double) axis;
  final double? fixedTop, fixedStep;
  final List<(double, String)> marks;
  static const left = 40.0, bottom = 22.0, top = 8.0, right = 8.0;

  double _x(int i, Size size) {
    final w = size.width - left - right;
    return left + (values.length == 1 ? w / 2 : w * i / (values.length - 1));
  }

  int indexAt(double dx, Size size) {
    var best = 0;
    for (var i = 1; i < values.length; i++) {
      if ((_x(i, size) - dx).abs() < (_x(best, size) - dx).abs()) best = i;
    }
    return best;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final top0 = values.reduce(math.max);
    // Headroom above the highest dot, in whole 2-unit steps.
    final hi = fixedTop ?? math.max(4.0, (top0 * 1.12 / 2).ceil() * 2.0);
    final step = fixedStep ?? (hi > 12 ? 4.0 : 2.0);
    final h = size.height - top - bottom;
    double y(double v) => top + h * (1 - v / hi);
    TextPainter text(String s) => TextPainter(
      text: TextSpan(
        text: s,
        style: textStyle.copyWith(color: label, fontSize: 10),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var v = 0.0; v <= hi + .01; v += step) {
      canvas.drawLine(
        Offset(left, y(v)),
        Offset(size.width - right, y(v)),
        gridPaint,
      );
      final t = text(axis(v));
      t.paint(canvas, Offset(left - t.width - 6, y(v) - t.height / 2));
    }
    final markPaint = Paint()
      ..color = label.withValues(alpha: .55)
      ..strokeWidth = 1;
    for (final (value, name) in marks) {
      final my = y(value);
      for (var x = left; x < size.width - right; x += 8) {
        canvas.drawLine(
          Offset(x, my),
          Offset(math.min(x + 4, size.width - right), my),
          markPaint,
        );
      }
      final t = text(name);
      t.paint(
        canvas,
        Offset(size.width - right - t.width - 2, my - t.height - 1),
      );
    }
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final o = Offset(_x(i, size), y(values[i]));
      i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );
    for (var i = 0; i < values.length; i++) {
      final o = Offset(_x(i, size), y(values[i]));
      final r = i == selected ? 6.0 : 4.0;
      canvas.drawCircle(o, r + 2, Paint()..color = surface);
      canvas.drawCircle(o, r, Paint()..color = line);
    }
    if (selected != null && selected! < values.length) {
      final x = _x(selected!, size);
      canvas.drawLine(
        Offset(x, top),
        Offset(x, top + h),
        Paint()
          ..color = label.withValues(alpha: .5)
          ..strokeWidth = 1,
      );
    }
    final first = text(_date(dates.first));
    first.paint(canvas, Offset(left, size.height - first.height));
    final last = text(_date(dates.last));
    last.paint(
      canvas,
      Offset(size.width - right - last.width, size.height - last.height),
    );
  }

  @override
  bool shouldRepaint(covariant _ValueTrendPainter old) =>
      old.values != values ||
      old.selected != selected ||
      old.line != line ||
      old.fixedTop != fixedTop;
}

/// A segment label kept on one line: it shrinks to fit instead of wrapping.
class _OneLine extends StatelessWidget {
  const _OneLine(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(text, maxLines: 1, softWrap: false),
  );
}
