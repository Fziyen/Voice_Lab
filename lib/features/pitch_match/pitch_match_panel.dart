import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import '../../app/analysis_widgets.dart';
import '../../app/stable_analysis_text.dart';
import '../../app/design_tokens.dart';
import '../live_analysis/live_analysis_controller.dart';
import 'pitch_match_logic.dart';
import 'tone_player.dart';

/// Reference tone + live matching. Feedback is descriptive (cents from the
/// chosen note); it is not a voice score. Frames captured while the tone is
/// audible are ignored so the speaker cannot "match" itself.
class PitchMatchPanel extends StatefulWidget {
  const PitchMatchPanel({
    super.key,
    required this.controller,
    this.goal,
    this.tonePlayer,
  });
  final LiveAnalysisController controller;
  final RangeValues? goal;
  final TonePlayer? tonePlayer;
  @override
  State<PitchMatchPanel> createState() => _PitchMatchPanelState();
}

class _PitchMatchPanelState extends State<PitchMatchPanel> {
  late final TonePlayer player = widget.tonePlayer ?? AudioplayersTonePlayer();
  late int note;
  double tolerance = 50;
  late PitchMatchTracker tracker = PitchMatchTracker(toleranceCents: tolerance);
  bool toneActive = false;
  String? toneError;
  DateTime? _ignoreUntil;
  StreamSubscription<void>? _done;
  Timer? _toneTimer;
  int _nowUs = 0;

  double get targetHz => PitchNotes.hz(note);

  @override
  void initState() {
    super.initState();
    final goal = widget.goal;
    note = PitchNotes.nearest(goal == null ? 196 : (goal.start + goal.end) / 2);
    widget.controller.addListener(_frame);
  }

  @override
  void didUpdateWidget(covariant PitchMatchPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_frame);
      widget.controller.addListener(_frame);
    }
  }

  void _frame() {
    final c = widget.controller, frame = c.current;
    if (!c.active || frame == null) {
      if (tracker.lastCents != null || tracker.heldUs(_nowUs) > 0) {
        setState(tracker.reset);
      }
      return;
    }
    final ignore =
        toneActive ||
        (_ignoreUntil != null && DateTime.now().isBefore(_ignoreUntil!));
    if (ignore) return;
    _nowUs = frame.timestampUs;
    final f0 = frame.silent || frame.clipped ? null : frame.f0;
    final matched = tracker.add(frame.timestampUs, f0, targetHz);
    if (mounted) setState(() {});
    if (matched && mounted) {
      SemanticsService.sendAnnouncement(
        View.of(context),
        'Matched ${PitchNotes.name(note)}. ${tracker.matches} total.',
        Directionality.of(context),
      );
    }
  }

  Future<void> playTone() async {
    _toneTimer?.cancel();
    setState(() {
      toneActive = true;
      toneError = null;
      tracker.reset();
    });
    void finished() {
      if (!mounted) return;
      _ignoreUntil = DateTime.now().add(const Duration(milliseconds: 350));
      setState(() => toneActive = false);
    }

    try {
      await _done?.cancel();
      _done = player.completed.listen((_) => finished());
      await player.play(targetHz);
      // Fallback in case a platform never reports completion.
      _toneTimer = Timer(const Duration(milliseconds: 1900), finished);
    } catch (_) {
      if (mounted) {
        setState(() {
          toneActive = false;
          toneError = 'The reference tone could not play on this device.';
        });
      }
    }
  }

  void step(int delta) {
    final notes = PitchNotes.supported;
    final next = (note + delta).clamp(notes.first, notes.last);
    if (next == note) return;
    setState(() {
      note = next;
      tracker.reset();
    });
  }

  void setNote(double hz) => setState(() {
    note = PitchNotes.nearest(hz);
    tracker.reset();
  });

  @override
  void dispose() {
    widget.controller.removeListener(_frame);
    _toneTimer?.cancel();
    _done?.cancel();
    unawaited(player.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final active = widget.controller.active;
    final cents = tracker.lastCents;
    final inTune = cents != null && cents.abs() <= tolerance;
    final status = !active
        ? 'Press Start below, then sing or hum the note.'
        : toneActive
        ? 'Listen to the tone…'
        : cents == null
        ? 'Listening • sing or hum the note'
        : inTune
        ? 'On target • hold it'
        : cents > 0
        ? '${cents.abs().round()} cents above • go a little lower'
        : '${cents.abs().round()} cents below • go a little higher';
    final goal = widget.goal;
    return LabCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeading(
            title: 'Pitch match',
            icon: Icons.music_note_rounded,
            accent: FeatureColors.match(context),
          ),
          const SizedBox(height: LabSpace.sm),
          Text(
            'Play a reference tone, then match it with your voice. Hold within the band for one second to count a match.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: LabSpace.xl),
          Row(
            children: [
              IconButton.outlined(
                tooltip: 'Lower target by a semitone',
                onPressed: () => step(-1),
                icon: const Icon(Icons.remove_rounded),
              ),
              Expanded(
                child: Semantics(
                  label: 'Target note',
                  value:
                      '${PitchNotes.name(note)}, ${targetHz.toStringAsFixed(1)} hertz',
                  child: ExcludeSemantics(
                    child: Column(
                      children: [
                        Text(
                          PitchNotes.name(note),
                          style: theme.textTheme.headlineLarge!.copyWith(
                            fontSize: 44,
                            color: scheme.primary,
                          ),
                        ),
                        Text(
                          '${targetHz.toStringAsFixed(1)} Hz',
                          style: theme.textTheme.titleMedium!.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              IconButton.outlined(
                tooltip: 'Raise target by a semitone',
                onPressed: () => step(1),
                icon: const Icon(Icons.add_rounded),
              ),
            ],
          ),
          if (goal != null) ...[
            const SizedBox(height: LabSpace.md),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: LabSpace.sm,
              runSpacing: LabSpace.sm,
              children: [
                for (final (label, hz) in [
                  ('Range low', goal.start),
                  ('Range middle', (goal.start + goal.end) / 2),
                  ('Range high', goal.end),
                ])
                  ActionChip(label: Text(label), onPressed: () => setNote(hz)),
              ],
            ),
          ],
          const SizedBox(height: LabSpace.lg),
          FilledButton.tonalIcon(
            style: FilledButton.styleFrom(
              backgroundColor: scheme.primaryContainer,
              foregroundColor: scheme.onPrimaryContainer,
            ),
            onPressed: toneActive ? null : playTone,
            icon: Icon(
              toneActive ? Icons.graphic_eq_rounded : Icons.volume_up_rounded,
            ),
            label: Text(toneActive ? 'Playing tone…' : 'Play reference tone'),
          ),
          if (toneError != null) ...[
            const SizedBox(height: LabSpace.sm),
            Text(toneError!, style: TextStyle(color: scheme.error)),
          ],
          const SizedBox(height: LabSpace.xl),
          _CentsMeter(cents: cents, tolerance: tolerance),
          const SizedBox(height: LabSpace.sm),
          Semantics(
            liveRegion: true,
            // Fixed space for the longest message, so the guidance
            // changing many times a second doesn't move the page.
            child: StableAnalysisText(
              status,
              sizingTexts: const [
                'Press Start below, then sing or hum the note.',
                'Listen to the tone…',
                'Listening • sing or hum the note',
                'On target • hold it',
                '2400 cents above • go a little lower',
                '2400 cents below • go a little higher',
              ],
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium!.copyWith(
                color: inTune ? scheme.primary : scheme.onSurface,
              ),
            ),
          ),
          const SizedBox(height: LabSpace.lg),
          // The pill keeps room for a three-digit count, so the bar never
          // shrinks as matches add up; on a narrow screen it sits below.
          LayoutBuilder(
            builder: (context, box) {
              final bar = ClipRRect(
                borderRadius: BorderRadius.circular(LabRadius.pill),
                child: LinearProgressIndicator(
                  minHeight: 8,
                  value: tracker.progress(_nowUs),
                  semanticsLabel: 'Hold progress',
                ),
              );
              StatusPill pill(String label) => StatusPill(
                icon: Icons.check_circle_outline_rounded,
                label: label,
                color: scheme.primary,
              );
              final count = StableBox(
                sizing: [pill('999 matches')],
                child: pill(
                  '${tracker.matches} ${tracker.matches == 1 ? 'match' : 'matches'}',
                ),
              );
              final narrow =
                  box.maxWidth <
                  260 * MediaQuery.textScalerOf(context).scale(1);
              return narrow
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        bar,
                        const SizedBox(height: LabSpace.md),
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: count,
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(child: bar),
                        const SizedBox(width: LabSpace.md),
                        count,
                      ],
                    );
            },
          ),
          const SizedBox(height: LabSpace.lg),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: LabSpace.md,
            runSpacing: LabSpace.sm,
            children: [
              Text('Tolerance', style: theme.textTheme.labelLarge),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 0),
                child: SegmentedButton<double>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 25, label: Text('±25¢')),
                    ButtonSegment(value: 50, label: Text('±50¢')),
                    ButtonSegment(value: 100, label: Text('±100¢')),
                  ],
                  selected: {tolerance},
                  onSelectionChanged: (v) => setState(() {
                    tolerance = v.first;
                    final matches = tracker.matches;
                    tracker = PitchMatchTracker(toleranceCents: tolerance)
                      ..matches = matches;
                  }),
                ),
              ),
            ],
          ),
          const SizedBox(height: LabSpace.md),
          const InfoNote(
            text:
                'Use headphones or a moderate volume. Readings during the tone are ignored. 100 cents = one semitone.',
          ),
        ],
      ),
    );
  }
}

class _CentsMeter extends StatelessWidget {
  const _CentsMeter({required this.cents, required this.tolerance});
  final double? cents;
  final double tolerance;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Pitch deviation',
      value: cents == null ? 'Unavailable' : '${cents!.round()} cents',
      child: ExcludeSemantics(
        child: SizedBox(
          height: 56,
          child: CustomPaint(
            painter: _CentsPainter(
              cents: cents,
              tolerance: tolerance,
              track: scheme.surfaceContainerHighest,
              band: scheme.primary.withValues(alpha: .22),
              needle: cents != null && cents!.abs() <= tolerance
                  ? scheme.primary
                  : scheme.tertiary,
              label: scheme.onSurfaceVariant,
              textStyle: Theme.of(context).textTheme.labelSmall!,
            ),
          ),
        ),
      ),
    );
  }
}

class _CentsPainter extends CustomPainter {
  _CentsPainter({
    required this.cents,
    required this.tolerance,
    required this.track,
    required this.band,
    required this.needle,
    required this.label,
    required this.textStyle,
  });
  final double? cents;
  final double tolerance;
  final Color track, band, needle, label;
  final TextStyle textStyle;
  static const range = 200.0;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height * .45, h = 14.0;
    double x(double c) =>
        (c.clamp(-range, range) + range) / (2 * range) * size.width;
    final r = const Radius.circular(7);
    canvas.drawRRect(
      RRect.fromLTRBR(0, y - h / 2, size.width, y + h / 2, r),
      Paint()..color = track,
    );
    canvas.drawRRect(
      RRect.fromLTRBR(x(-tolerance), y - h / 2, x(tolerance), y + h / 2, r),
      Paint()..color = band,
    );
    final tick = Paint()
      ..color = label
      ..strokeWidth = 1;
    for (final c in [-200.0, -100.0, 0.0, 100.0, 200.0]) {
      canvas.drawLine(
        Offset(x(c), y + h / 2 + 2),
        Offset(x(c), y + h / 2 + 6),
        tick,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: c == 0 ? '0' : (c > 0 ? '+${c.round()}' : '${c.round()}'),
          style: textStyle.copyWith(color: label, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final left = (x(c) - tp.width / 2).clamp(0.0, size.width - tp.width);
      tp.paint(canvas, Offset(left, y + h / 2 + 8));
    }
    if (cents != null) {
      final cx = x(cents!);
      canvas.drawRRect(
        RRect.fromLTRBR(cx - 3, y - h, cx + 3, y + h, const Radius.circular(3)),
        Paint()..color = needle,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CentsPainter old) =>
      old.cents != cents ||
      old.tolerance != tolerance ||
      old.needle != needle ||
      old.track != track;
}
