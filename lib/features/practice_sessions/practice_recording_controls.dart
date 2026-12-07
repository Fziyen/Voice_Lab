import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../live_analysis/pitch_bands.dart';
import 'practice_session_controller.dart';
import 'session_graphs.dart';
import 'session_models.dart';

/// Recording transport. Rows never appear or disappear while recording, so the
/// passage and graphs keep their space.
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
      final time = Semantics(
        label: 'Recorded duration',
        child: Text(
          goalUs > 0
              ? '${sessionTime(c.durationUs)} / ${sessionTime(goalUs)}'
              : sessionTime(c.durationUs),
          style: theme.textTheme.titleMedium!.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      );
      final dense = compact
          ? FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 14),
            )
          : null;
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
      // In the top bar a label shortens with an ellipsis rather than wrap
      // or push past the edge.
      Text label(String text) => compact
          ? Text(text, maxLines: 1, overflow: TextOverflow.ellipsis)
          : Text(text);
      final Widget? main = canStart
          ? FilledButton.icon(
              style: dense,
              onPressed: c.busy || !c.consent ? null : c.start,
              icon: const Icon(Icons.mic_rounded),
              label: label(
                c.state == PracticeState.error
                    ? 'Retry microphone'
                    : 'Start recording',
              ),
            )
          : canStop
          ? FilledButton.icon(
              style: dense,
              onPressed: c.busy && c.state != PracticeState.starting
                  ? null
                  : c.stop,
              icon: const Icon(Icons.stop_rounded),
              label: label('Stop recording'),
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
            if (main != null) Flexible(child: main),
          ],
        );
      }
      return Material(
        key: const ValueKey('practice-recording-controls'),
        color: scheme.surface,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: scheme.outlineVariant)),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        ExcludeSemantics(child: icon),
                        const SizedBox(width: 8),
                        Expanded(
                          // Only the capture state is announced, never every
                          // audio frame or timer tick.
                          child: Semantics(
                            liveRegion: true,
                            child: Text(
                              status,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelLarge,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        time,
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        if (recording || paused) ...[
                          pause,
                          const SizedBox(width: 12),
                        ],
                        if (main != null) Expanded(child: main),
                      ],
                    ),
                    const SizedBox(height: 10),
                    PracticeLevelMeter(
                      controller: c,
                      categories: categories,
                      rounded: true,
                    ),
                  ],
                ),
              ),
            ),
          ),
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
