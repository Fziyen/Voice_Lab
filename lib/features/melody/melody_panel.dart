import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/analysis_widgets.dart';
import '../../app/design_tokens.dart';
import '../../app/stable_analysis_text.dart';
import '../live_analysis/analysis_view_source.dart';
import '../live_analysis/live_analysis_controller.dart';
import '../live_analysis/live_scroll_clock.dart';
import '../live_analysis/pitch_trace.dart';
import '../pitch_match/pitch_match_logic.dart';
import 'melody_exercises.dart';
import 'melody_player.dart';

enum _Phase { idle, countIn, running, done }

/// Follow the line: a target pitch line scrolls toward a marker and you
/// trace it with your voice. The result is the share of the line's time
/// you were on it. Nothing is saved.
class MelodyPanel extends StatefulWidget {
  const MelodyPanel({
    super.key,
    required this.controller,
    this.goal,
    this.exercises,
    this.player,
    this.graphHeight,
  });
  final LiveAnalysisController controller;
  final RangeValues? goal;

  /// The line's height; by default it follows the width, like Live's graphs.
  final double? graphHeight;

  /// Which exercises to offer; all of them by default.
  final List<MelodyExercise>? exercises;
  final MelodyPlayer? player;
  @override
  State<MelodyPanel> createState() => _MelodyPanelState();
}

class _MelodyPanelState extends State<MelodyPanel> {
  static const countInUs = 3000000;

  late final MelodyPlayer player = widget.player ?? AudioplayersMelodyPlayer();
  late final List<MelodyExercise> exercises =
      widget.exercises ?? MelodyExercises.all;
  late MelodyExercise exercise = exercises.first;
  late int note = MelodyExercises.startNote(exercise, widget.goal?.start);

  /// Whether you moved the start note; otherwise each exercise gets its own.
  bool noteChosen = false;
  double tolerance = 1;
  _Phase phase = _Phase.idle;
  MelodyTake? take;

  /// Where the line's time 0 is on the audio timeline, once audio arrives.
  int? originUs;
  int lastSeenUs = -1;
  String? stopped;
  final best = <String, double>{};

  /// Your pitch for the graph, kept for the whole take.
  final trace = PitchTrace(windowUs: 60000000, maxPoints: 4000);

  bool listening = false;
  String? playError;
  StreamSubscription<void>? _done;
  Timer? _listenTimer;
  DateTime? _ignoreUntil;

  double get startHz => PitchNotes.hz(note);
  bool get busy => phase == _Phase.countIn || phase == _Phase.running;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_frame);
  }

  @override
  void didUpdateWidget(covariant MelodyPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_frame);
      widget.controller.addListener(_frame);
    }
  }

  void _frame() {
    final c = widget.controller;
    if (!c.active) {
      // Starting (the permission prompt) isn't stopping.
      if (c.state == CaptureState.starting) return;
      lastSeenUs = -1;
      if (busy) {
        setState(() {
          phase = _Phase.idle;
          take = null;
          originUs = null;
          stopped = 'The microphone stopped, so the exercise did too.';
        });
      }
      return;
    }
    final frames = c.history;
    if (frames.isEmpty) return;
    if (frames.last.timestampUs < lastSeenUs) {
      // A new recording restarts the timeline.
      lastSeenUs = -1;
      trace.reset();
    }
    var first = frames.length;
    while (first > 0 && frames[first - 1].timestampUs > lastSeenUs) {
      first--;
    }
    if (first == frames.length) return;
    final ignore =
        listening ||
        (_ignoreUntil != null && DateTime.now().isBefore(_ignoreUntil!));
    for (final f in frames.skip(first)) {
      final f0 = f.silent || f.clipped || ignore ? null : f.f0;
      trace.add(f.timestampUs, f0, discontinuity: f.clipped);
      if (phase == _Phase.countIn && originUs == null) {
        originUs = f.timestampUs + countInUs;
        take = MelodyTake(
          exercise: exercise,
          startHz: startHz,
          startUs: originUs!,
          toleranceSemitones: tolerance,
        );
      }
      if (busy) take?.add(f.timestampUs, f0);
      lastSeenUs = f.timestampUs;
    }
    final origin = originUs;
    if (phase == _Phase.countIn && origin != null && lastSeenUs >= origin) {
      phase = _Phase.running;
    }
    if (phase == _Phase.running &&
        origin != null &&
        lastSeenUs >= origin + (exercise.seconds * 1e6).round() + 200000) {
      _finish();
    }
    setState(() {});
  }

  void _finish() {
    final t = take!..finish();
    phase = _Phase.done;
    if (!t.heard) return;
    best[exercise.id] = math.max(best[exercise.id] ?? 0, t.onShare);
    SemanticsService.sendAnnouncement(
      View.of(context),
      '${_resultText(t)}. ${_offsetText(t)}',
      Directionality.of(context),
    );
  }

  Future<void> begin() async {
    if (listening) await _stopListening();
    setState(() {
      phase = _Phase.countIn;
      take = null;
      originUs = null;
      stopped = null;
    });
    final c = widget.controller;
    if (!c.active) await c.start();
    if (mounted && !c.active && phase == _Phase.countIn) {
      setState(() => phase = _Phase.idle);
    }
  }

  void stop() => setState(() {
    phase = _Phase.idle;
    take = null;
    originUs = null;
  });

  void choose(MelodyExercise next) => setState(() {
    exercise = next;
    note = noteChosen
        ? MelodyExercises.fitStart(next, note)
        : MelodyExercises.startNote(next, widget.goal?.start);
    _reset();
  });

  void step(int delta) {
    final next = MelodyExercises.fitStart(exercise, note + delta);
    if (next == note) return;
    setState(() {
      note = next;
      noteChosen = true;
      _reset();
    });
  }

  void _reset() {
    phase = _Phase.idle;
    take = null;
    originUs = null;
    stopped = null;
  }

  Future<void> listen() async {
    _listenTimer?.cancel();
    setState(() {
      listening = true;
      playError = null;
    });
    void finished() {
      if (!mounted || !listening) return;
      _listenTimer?.cancel();
      _ignoreUntil = DateTime.now().add(const Duration(milliseconds: 350));
      setState(() => listening = false);
    }

    try {
      await _done?.cancel();
      _done = player.completed.listen((_) => finished());
      await player.play(exercise, startHz);
      // Fallback in case a platform never reports completion.
      _listenTimer = Timer(
        Duration(milliseconds: (exercise.seconds * 1000).round() + 800),
        finished,
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          listening = false;
          playError = 'The line couldn’t play on this device.';
        });
      }
    }
  }

  Future<void> _stopListening() async {
    _listenTimer?.cancel();
    try {
      await player.stop();
    } catch (_) {}
    _ignoreUntil = DateTime.now().add(const Duration(milliseconds: 350));
    if (mounted) setState(() => listening = false);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_frame);
    _listenTimer?.cancel();
    _done?.cancel();
    unawaited(player.dispose());
    super.dispose();
  }

  static String _resultText(MelodyTake t) =>
      'On the line ${(t.onShare * 100).round()}% of the time';

  static String _offsetText(MelodyTake t) {
    final o = t.typicalOffset ?? 0;
    final n = o.abs().round();
    if (n == 0) return 'Centred on the line overall';
    return 'Mostly about $n ${n == 1 ? 'semitone' : 'semitones'} ${o > 0 ? 'high' : 'low'}';
  }

  String get status {
    final c = widget.controller;
    switch (phase) {
      case _Phase.idle:
        return stopped ?? 'Press Begin, then follow the line with your voice.';
      case _Phase.countIn:
        final origin = originUs;
        if (!c.active || origin == null) return 'Starting the microphone…';
        final left = ((origin - lastSeenUs) / 1e6).ceil().clamp(1, 3);
        return 'Get ready… $left';
      case _Phase.running:
        final t = take!;
        if (exercise.semitonesAt(t.seconds(lastSeenUs)) == null) {
          return 'Breathe • the next phrase is coming';
        }
        final d = t.lastOffset;
        if (d == null) return 'Follow the line';
        if (d.abs() <= tolerance) return 'On the line';
        return d > 0 ? 'A little high • go lower' : 'A little low • go higher';
      case _Phase.done:
        final t = take!;
        return t.heard
            ? _resultText(t)
            : 'No voice heard • press Begin to try again';
    }
  }

  String? get detail {
    final t = take;
    if (phase != _Phase.done || t == null || !t.heard) return null;
    final record = best[exercise.id] ?? 0;
    final pb = record > t.onShare + 1e-9
        ? ' • your best here: ${(record * 100).round()}%'
        : '';
    return '${_offsetText(t)}$pb';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final accent = FeatureColors.match(context);
    final onLine =
        phase == _Phase.running &&
        (take?.lastOffset?.abs() ?? double.infinity) <= tolerance;
    return LabCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeading(
            title: 'Melody',
            icon: Icons.show_chart_rounded,
            accent: accent,
          ),
          const SizedBox(height: LabSpace.sm),
          Text(
            'Follow the line with your voice as it scrolls toward the marker. You’ll see how much of the time you stayed on it.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: LabSpace.lg),
          Wrap(
            spacing: LabSpace.sm,
            runSpacing: LabSpace.sm,
            children: [
              for (final e in exercises)
                ChoiceChip(
                  label: Text(e.title),
                  selected: e == exercise,
                  onSelected: busy ? null : (_) => choose(e),
                ),
            ],
          ),
          const SizedBox(height: LabSpace.md),
          Text(exercise.prompt, style: theme.textTheme.bodyMedium),
          const SizedBox(height: LabSpace.md),
          LayoutBuilder(
            builder: (context, box) => MelodyChart(
              controller: widget.controller,
              exercise: exercise,
              startHz: startHz,
              tolerance: tolerance,
              trace: trace,
              originUs: originUs,
              scrolling: busy,
              accent: accent,
              height:
                  widget.graphHeight ?? ChartStyle.height(box.maxWidth) * .85,
            ),
          ),
          const SizedBox(height: LabSpace.md),
          Semantics(
            liveRegion: true,
            child: StableAnalysisText(
              status,
              sizingTexts: const [
                'Press Begin, then follow the line with your voice.',
                'The microphone stopped, so the exercise did too.',
                'Starting the microphone…',
                'Breathe • the next phrase is coming',
                'A little high • go lower',
                'No voice heard • press Begin to try again',
                'On the line 100% of the time',
              ],
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium!.copyWith(
                color: onLine || phase == _Phase.done
                    ? scheme.primary
                    : scheme.onSurface,
              ),
            ),
          ),
          if (detail case final text?) ...[
            const SizedBox(height: LabSpace.xs),
            Text(
              text,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium!.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: LabSpace.lg),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: LabSpace.md,
            runSpacing: LabSpace.sm,
            children: [
              OutlinedButton.icon(
                onPressed: busy || listening ? null : listen,
                icon: Icon(
                  listening
                      ? Icons.graphic_eq_rounded
                      : Icons.volume_up_rounded,
                ),
                label: Text(listening ? 'Playing the line…' : 'Listen'),
              ),
              FilledButton.icon(
                onPressed: busy ? stop : begin,
                icon: Icon(switch (phase) {
                  _Phase.countIn || _Phase.running => Icons.stop_rounded,
                  _Phase.done => Icons.replay_rounded,
                  _Phase.idle => Icons.play_arrow_rounded,
                }),
                label: Text(switch (phase) {
                  _Phase.countIn || _Phase.running => 'Stop',
                  _Phase.done => 'Again',
                  _Phase.idle => 'Begin',
                }),
              ),
            ],
          ),
          if (playError != null) ...[
            const SizedBox(height: LabSpace.sm),
            Text(
              playError!,
              textAlign: TextAlign.center,
              style: TextStyle(color: scheme.error),
            ),
          ],
          const SizedBox(height: LabSpace.lg),
          Row(
            children: [
              IconButton.outlined(
                tooltip: 'Lower the line by a semitone',
                onPressed: busy ? null : () => step(-1),
                icon: const Icon(Icons.remove_rounded),
              ),
              Expanded(
                child: Semantics(
                  label: 'Start note',
                  value: '${PitchNotes.name(note)}, ${startHz.round()} hertz',
                  child: ExcludeSemantics(
                    child: Column(
                      children: [
                        Text(
                          'Start note',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.labelMedium!.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          '${PitchNotes.name(note)} • ${startHz.round()} Hz',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleMedium!.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              IconButton.outlined(
                tooltip: 'Raise the line by a semitone',
                onPressed: busy ? null : () => step(1),
                icon: const Icon(Icons.add_rounded),
              ),
            ],
          ),
          const SizedBox(height: LabSpace.md),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: LabSpace.md,
            runSpacing: LabSpace.sm,
            children: [
              Text('Line width', style: theme.textTheme.labelLarge),
              SegmentedButton<double>(
                showSelectedIcon: false,
                segments: [
                  // Shrink rather than wrap at large text sizes.
                  for (final (value, label) in [
                    (.5, 'Narrow'),
                    (1.0, 'Medium'),
                    (2.0, 'Wide'),
                  ])
                    ButtonSegment(
                      value: value,
                      label: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(label, maxLines: 1, softWrap: false),
                      ),
                    ),
                ],
                selected: {tolerance},
                onSelectionChanged: busy
                    ? null
                    : (v) => setState(() {
                        tolerance = v.first;
                        _reset();
                      }),
              ),
            ],
          ),
          const SizedBox(height: LabSpace.md),
          const InfoNote(
            text:
                'The line is a guide, not a test. Go only as high or low as feels easy, and move the start note if the line doesn’t suit your voice. For Listen, use headphones or a moderate volume.',
          ),
        ],
      ),
    );
  }
}

/// The target line with your pitch over it. While an exercise runs, the
/// line scrolls toward a marker 30% from the left over eight seconds;
/// otherwise the whole line shows, with your last take on it.
class MelodyChart extends StatefulWidget {
  const MelodyChart({
    super.key,
    required this.controller,
    required this.exercise,
    required this.startHz,
    required this.tolerance,
    required this.trace,
    required this.originUs,
    required this.scrolling,
    required this.accent,
    this.height = 200,
  });
  final AnalysisViewSource controller;
  final MelodyExercise exercise;
  final double startHz, tolerance, height;
  final PitchTrace trace;
  final int? originUs;
  final bool scrolling;
  final Color accent;
  @override
  State<MelodyChart> createState() => _MelodyChartState();
}

class _MelodyChartState extends State<MelodyChart>
    with SingleTickerProviderStateMixin, LiveScrollClock {
  @override
  AnalysisViewSource get clockSource => widget.controller;

  @override
  void didUpdateWidget(covariant MelodyChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    swapClockSource(oldWidget.controller);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final first = PitchNotes.nearest(widget.startHz);
    final top = PitchNotes.name(first + widget.exercise.high.round());
    return Semantics(
      label:
          'Melody line, ${widget.exercise.title}, from ${PitchNotes.name(first)} up to $top. ${widget.scrolling ? 'It scrolls toward a marker; your pitch is drawn over it.' : 'Your last take is drawn over it.'}',
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: SizedBox(
            height:
                widget.height *
                math.min(MediaQuery.textScalerOf(context).scale(1), 1.5),
            width: double.infinity,
            child: CustomPaint(
              painter: _MelodyPainter(
                source: widget.controller,
                viewNow: viewClock,
                exercise: widget.exercise,
                startHz: widget.startHz,
                tolerance: widget.tolerance,
                trace: widget.trace,
                originUs: widget.originUs,
                scrolling: widget.scrolling,
                accent: widget.accent,
                colors: theme.colorScheme,
                labelStyle: theme.textTheme.labelSmall!.copyWith(
                  fontSize: ChartStyle.labelSize,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                scaler: MediaQuery.textScalerOf(context),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MelodyPainter extends CustomPainter {
  _MelodyPainter({
    required this.source,
    required this.viewNow,
    required this.exercise,
    required this.startHz,
    required this.tolerance,
    required this.trace,
    required this.originUs,
    required this.scrolling,
    required this.accent,
    required this.colors,
    required this.labelStyle,
    required this.scaler,
  }) : super(repaint: Listenable.merge([source, viewNow]));
  final AnalysisViewSource source;
  final ValueNotifier<double?> viewNow;
  final MelodyExercise exercise;
  final double startHz, tolerance;
  final PitchTrace trace;
  final int? originUs;
  final bool scrolling;
  final Color accent;
  final ColorScheme colors;
  final TextStyle labelStyle;
  final TextScaler scaler;

  static const spanS = 8.0, playhead = .3;

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    if (area.width <= 0 || area.height <= 0) return;
    final plot = RRect.fromRectAndRadius(area, const Radius.circular(6));
    canvas.drawRRect(
      plot,
      Paint()
        ..color = colors.surface.toARGB32() == 0xff000000
            ? Colors.transparent
            : colors.onSurface.withValues(alpha: ChartStyle.plotAlpha),
    );
    canvas.save();
    canvas.clipRRect(plot);

    // Time: scrolling around the marker, or the whole line.
    final origin = originUs;
    final history = source.history;
    final liveNow =
        viewNow.value?.round() ??
        (history.isEmpty ? null : history.last.timestampUs);
    final double fromS, toS;
    double? nowS;
    if (scrolling) {
      nowS = origin == null || liveNow == null
          ? -_MelodyPanelState.countInUs / 1e6
          : (liveNow - origin) / 1e6;
      fromS = nowS - spanS * playhead;
      toS = fromS + spanS;
    } else {
      fromS = -.4;
      toS = exercise.seconds + .4;
    }
    double x(double t) => (t - fromS) / (toS - fromS) * area.width;

    // Pitch: semitones above the start note, with room around the line.
    final margin = math.max(2.0, tolerance + 1);
    final lowS = exercise.low - margin, highS = exercise.high + margin;
    final perSemitone = area.height / (highS - lowS);
    double y(double s) =>
        area.bottom - (s.clamp(lowS, highS) - lowS) * perSemitone;

    // Faint guides at the start note and the top note.
    final first = PitchNotes.nearest(startHz);
    final guide = Paint()
      ..color = colors.onSurface.withValues(alpha: ChartStyle.pitchGridAlpha)
      ..strokeWidth = 1;
    for (final s in {exercise.low.round(), exercise.high.round()}) {
      final gy = y(s.toDouble());
      canvas.drawLine(Offset(0, gy), Offset(area.width, gy), guide);
      final label = TextPainter(
        text: TextSpan(
          text: PitchNotes.name(first + s),
          style: labelStyle.copyWith(
            color: labelStyle.color!.withValues(
              alpha: ChartStyle.faintLabelAlpha * 2,
            ),
          ),
        ),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      label.paint(canvas, Offset(6, gy - label.height - 2));
    }

    // The line: a band as wide as the tolerance, with its centre.
    final band = Paint()
      ..color = accent.withValues(alpha: .2)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = math.max(4, 2 * tolerance * perSemitone);
    final centre = Paint()
      ..color = accent.withValues(alpha: .75)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 2;
    final starts = exercise.starts;
    for (var i = 0; i < exercise.phrases.length; i++) {
      final begin = starts[i], end = begin + exercise.phrases[i].seconds;
      if (end < fromS || begin > toS) continue;
      final path = Path();
      var moved = false;
      for (
        var t = math.max(begin, fromS - .1);
        t <= math.min(end, toS + .1) + 1e-9;
        t += .02
      ) {
        final s = exercise.semitonesAt(math.min(t, end));
        if (s == null) continue;
        final p = Offset(x(t), y(s));
        moved ? path.lineTo(p.dx, p.dy) : path.moveTo(p.dx, p.dy);
        moved = true;
      }
      canvas.drawPath(path, band);
      canvas.drawPath(path, centre);
    }

    // The marker.
    if (scrolling && nowS != null) {
      final mx = x(nowS);
      canvas.drawLine(
        Offset(mx, 0),
        Offset(mx, area.height),
        Paint()
          ..color = colors.onSurface.withValues(alpha: .35)
          ..strokeWidth = 2,
      );
      final target = exercise.semitonesAt(nowS);
      if (target != null) {
        canvas.drawCircle(Offset(mx, y(target)), 5, Paint()..color = accent);
      }
    }

    // Your pitch: the accent colour on the line, a muted one off it.
    if (origin != null) {
      final take = MelodyTake(
        exercise: exercise,
        startHz: startHz,
        startUs: origin,
        toleranceSemitones: tolerance,
      );
      final on = Paint()
        ..color = colors.primary
        ..strokeWidth = ChartStyle.lineWidth
        ..strokeCap = StrokeCap.round;
      final off = Paint()
        ..color = colors.onSurfaceVariant.withValues(alpha: .8)
        ..strokeWidth = ChartStyle.lineWidth
        ..strokeCap = StrokeCap.round;
      Offset? last;
      double? lastT;
      for (final p in trace.points) {
        final t = (p.timestampUs - origin) / 1e6;
        final hz = p.hz;
        final visible = t >= fromS && t <= toS && (nowS == null || t <= nowS);
        if (hz == null || !visible) {
          last = null;
          continue;
        }
        if (p.breakBefore) last = null;
        final s = 12 * math.log(hz / startHz) / math.ln2;
        final point = Offset(x(t), y(s));
        final d = take.offset(t, s);
        final paint = d != null && d.abs() <= tolerance ? on : off;
        if (last != null && lastT != null && t - lastT < .15) {
          canvas.drawLine(last, point, paint);
        } else {
          canvas.drawCircle(point, ChartStyle.lineWidth / 2, paint);
        }
        last = point;
        lastT = t;
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MelodyPainter old) =>
      old.exercise != exercise ||
      old.startHz != startHz ||
      old.tolerance != tolerance ||
      old.originUs != originUs ||
      old.scrolling != scrolling ||
      old.accent != accent ||
      old.colors != colors;
}
