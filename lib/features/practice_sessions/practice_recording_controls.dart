import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../live_analysis/pitch_bands.dart';
import 'practice_session_controller.dart';
import 'session_graphs.dart';
import 'session_models.dart';

/// Recording transport. One line under the input level: status, time, Pause
/// and Start/Stop. Its height never changes while recording, so the passage
/// and graphs keep their space.
class PracticeRecordingControls extends StatelessWidget {
  const PracticeRecordingControls({
    super.key,
    required this.controller,
    required this.categories,
    this.goalUs = 0,
    this.compact = false,
  });

  final PracticeSessionController controller;
  final PitchCategories categories;

  /// Optional session goal; 0 disables it. Reaching it never stops capture.
  final int goalUs;

  /// One row for the top bar of short landscape windows: the status shows
  /// as its icon (named in its tooltip and to screen readers) beside the
  /// time, then Pause and Start/Stop. The input level is a separate
  /// [PracticeLevelMeter] there.
  final bool compact;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final c = controller;
      final theme = Theme.of(context), scheme = theme.colorScheme;
      final recording = c.state == PracticeState.recording;
      final paused = c.state == PracticeState.paused;
      final canStart =
          c.state == PracticeState.ready ||
          (c.state == PracticeState.error && c.session == null);
      final canStop = [
        PracticeState.recording,
        PracticeState.paused,
        PracticeState.starting,
        PracticeState.error,
      ].contains(c.state);
      final goalReached = goalUs > 0 && c.durationUs >= goalUs;
      // Spoken in full; the bar shows the short form.
      final status = switch (c.state) {
        PracticeState.recording when goalReached =>
          'Goal reached • keep going or stop',
        PracticeState.recording => 'Recording',
        PracticeState.starting => 'Opening microphone…',
        PracticeState.paused => 'Paused',
        PracticeState.ready => 'Ready to record',
        PracticeState.finalizing => 'Preparing review…',
        PracticeState.error =>
          c.session == null
              ? 'Microphone unavailable'
              : 'Recording needs attention',
        _ => 'Microphone off',
      };
      final short = switch (c.state) {
        PracticeState.recording when goalReached => 'Goal met',
        PracticeState.recording => 'Rec',
        PracticeState.starting => 'Opening…',
        PracticeState.paused => 'Paused',
        PracticeState.ready => 'Ready',
        PracticeState.finalizing => 'Preparing…',
        PracticeState.error =>
          c.session == null ? 'Mic unavailable' : 'Needs attention',
        _ => 'Mic off',
      };
      final icon = Icon(
        recording && goalReached
            ? Icons.check_circle_rounded
            : recording
            ? Icons.fiber_manual_record
            : paused
            ? Icons.pause_circle_outline
            : Icons.mic_none_rounded,
        size: 16,
        color: c.state == PracticeState.error ? scheme.error : scheme.primary,
      );
      final timeText = goalUs > 0
          ? '${sessionTime(c.durationUs)} / ${sessionTime(goalUs)}'
          : sessionTime(c.durationUs);
      final timeStyle = theme.textTheme.titleMedium!.copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
      );
      final time = Semantics(
        label: 'Recorded duration',
        child: Text(timeText, style: timeStyle),
      );
      final dense = FilledButton.styleFrom(
        visualDensity: compact ? VisualDensity.compact : null,
        padding: const EdgeInsets.symmetric(horizontal: 14),
      );
      final pause = IconButton.outlined(
        tooltip: paused ? 'Resume recording' : 'Pause recording',
        visualDensity: compact ? VisualDensity.compact : null,
        onPressed: c.busy || (paused && !c.consent)
            ? null
            : paused
            ? c.start
            : c.pause,
        icon: Icon(paused ? Icons.play_arrow_rounded : Icons.pause_rounded),
      );
      final (longLabel, shortLabel) = canStart
          ? c.state == PracticeState.error
                ? ('Retry microphone', 'Retry')
                : ('Start recording', 'Start')
          : ('Stop recording', 'Stop');
      // A label shortens rather than wrap or push past the edge; the short
      // one is still read out in full.
      Text label(bool full) => full
          ? Text(longLabel, maxLines: 1, overflow: TextOverflow.ellipsis)
          : Text(
              shortLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              semanticsLabel: longLabel,
            );
      Widget? main(bool full) => canStart
          ? FilledButton.icon(
              style: dense,
              onPressed: c.busy || !c.consent ? null : c.start,
              icon: const Icon(Icons.mic_rounded),
              label: label(full),
            )
          : canStop
          ? FilledButton.icon(
              style: dense,
              onPressed: c.busy && c.state != PracticeState.starting
                  ? null
                  : c.stop,
              icon: const Icon(Icons.stop_rounded),
              label: label(full),
            )
          : null;

      if (compact) {
        return Row(
          key: const ValueKey('practice-recording-controls'),
          mainAxisSize: MainAxisSize.min,
          children: [
            // Only the capture state is announced, never every audio frame
            // or timer tick.
            Semantics(
              liveRegion: true,
              label: status,
              child: Tooltip(message: status, child: icon),
            ),
            const SizedBox(width: 6),
            time,
            const SizedBox(width: 12),
            if (recording || paused) ...[pause, const SizedBox(width: 8)],
            if (main(true) case final button?) Flexible(child: button),
          ],
        );
      }
      final statusStyle = theme.textTheme.labelLarge!;
      final statusText = Semantics(
        liveRegion: true,
        label: status,
        child: ExcludeSemantics(
          child: Text(
            short,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: statusStyle,
          ),
        ),
      );
      return Material(
        key: const ValueKey('practice-recording-controls'),
        color: scheme.surface,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The input level is the bar's top edge, tinted by the pitch
            // band of the current sound.
            PracticeLevelMeter(
              controller: c,
              categories: categories,
              height: 3,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: LayoutBuilder(
                    builder: (context, box) {
                      double width(String text, TextStyle style) {
                        final painter = TextPainter(
                          text: TextSpan(text: text, style: style),
                          textDirection: Directionality.of(context),
                          textScaler: MediaQuery.textScalerOf(context),
                          maxLines: 1,
                        )..layout();
                        final w = painter.width;
                        painter.dispose();
                        return w;
                      }

                      // Room for the widest everyday status, so the time
                      // doesn't move as it changes.
                      final statusWidth = [
                        short,
                        'Ready',
                        'Opening…',
                        'Rec',
                        'Paused',
                        'Goal met',
                      ].map((t) => width(t, statusStyle)).reduce(math.max);
                      final buttonStyle = theme.textTheme.labelLarge!;
                      // Icon, gap and padding around a button label.
                      const chrome = 14 + 18 + 8 + 14.0;
                      double button(String text) =>
                          width(text, buttonStyle) + chrome;
                      // Worked out with Pause and the longest short label,
                      // so the bar keeps one layout from start to finish.
                      final before =
                          16 +
                          6 +
                          statusWidth +
                          12 +
                          width(timeText, timeStyle);
                      final oneLine =
                          before +
                              12 +
                              48 +
                              8 +
                              [
                                'Start',
                                'Stop',
                                'Retry',
                              ].map(button).reduce(math.max) <=
                          box.maxWidth;
                      final withPause = recording || paused;
                      if (oneLine) {
                        final room =
                            box.maxWidth - before - 12 - (withPause ? 56 : 0);
                        final full = button(longLabel) <= room;
                        return Row(
                          children: [
                            ExcludeSemantics(child: icon),
                            const SizedBox(width: 6),
                            SizedBox(width: statusWidth, child: statusText),
                            const SizedBox(width: 12),
                            time,
                            const SizedBox(width: 12),
                            if (withPause) ...[pause, const SizedBox(width: 8)],
                            if (main(full) case final button?)
                              Expanded(child: button),
                          ],
                        );
                      }
                      // Very large text on a narrow phone: two lines.
                      final room = box.maxWidth - (withPause ? 60 : 0);
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              ExcludeSemantics(child: icon),
                              const SizedBox(width: 8),
                              Expanded(child: statusText),
                              const SizedBox(width: 12),
                              time,
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              if (withPause) ...[
                                pause,
                                const SizedBox(width: 12),
                              ],
                              if (main(button(longLabel) <= room)
                                  case final button?)
                                Expanded(child: button),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// The microphone input level as a thin bar, tinted by the pitch category of
/// the current sound.
class PracticeLevelMeter extends StatelessWidget {
  const PracticeLevelMeter({
    super.key,
    required this.controller,
    required this.categories,
    this.height = 4,
    this.rounded = false,
  });
  final PracticeSessionController controller;
  final PitchCategories categories;
  final double height;
  final bool rounded;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final c = controller, scheme = Theme.of(context).colorScheme;
      final frame = c.live.current;
      final bar = LinearProgressIndicator(
        minHeight: height,
        value: !c.live.active || frame == null
            ? 0
            : (math.pow(10, frame.rmsDb / 20) * 7).toDouble().clamp(0, 1),
        backgroundColor: scheme.surfaceContainerHighest,
        color: frame?.f0 == null
            ? scheme.primary
            : PitchBand
                  .values[(c.session?.categories ?? categories).category(
                    frame!.f0!,
                  )]
                  .tone(scheme),
      );
      return Semantics(
        label: 'Recording input level',
        value: !c.live.active || frame == null
            ? 'Unavailable'
            : '${frame.rmsDb.toStringAsFixed(1)} dBFS',
        child: ExcludeSemantics(
          child: rounded
              ? ClipRRect(borderRadius: BorderRadius.circular(4), child: bar)
              : bar,
        ),
      );
    },
  );
}
