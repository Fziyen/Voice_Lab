import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../live_analysis/pitch_bands.dart';
import 'practice_session_controller.dart';
import 'session_graphs.dart';
import 'session_models.dart';

/// Recording transport only. Changing signal estimates never adds or removes
/// rows; the passage and graphs retain their space while the microphone runs.
class PracticeRecordingControls extends StatelessWidget {
  const PracticeRecordingControls({
    super.key,
    required this.controller,
    required this.categories,
    this.goalUs = 0,
  });

  final PracticeSessionController controller;
  final PitchCategories categories;

  /// Optional session goal; 0 disables it. Reaching it never stops capture.
  final int goalUs;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final c = controller;
      final scheme = Theme.of(context).colorScheme;
      final frame = c.live.current;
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
                        ExcludeSemantics(
                          child: Icon(
                            recording && goalReached
                                ? Icons.check_circle_rounded
                                : recording
                                ? Icons.fiber_manual_record
                                : paused
                                ? Icons.pause_circle_outline
                                : Icons.mic_none_rounded,
                            size: 16,
                            color: c.state == PracticeState.error
                                ? scheme.error
                                : scheme.primary,
                          ),
                        ),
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
                              style: Theme.of(context).textTheme.labelLarge,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Semantics(
                          label: 'Recorded duration',
                          child: Text(
                            goalUs > 0
                                ? '${sessionTime(c.durationUs)} / ${sessionTime(goalUs)}'
                                : sessionTime(c.durationUs),
                            style: Theme.of(context).textTheme.titleMedium!
                                .copyWith(
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        if (recording || paused) ...[
                          IconButton.outlined(
                            tooltip: paused
                                ? 'Resume recording'
                                : 'Pause recording',
                            onPressed: c.busy || (paused && !c.consent)
                                ? null
                                : paused
                                ? c.start
                                : c.pause,
                            icon: Icon(
                              paused
                                  ? Icons.play_arrow_rounded
                                  : Icons.pause_rounded,
                            ),
                          ),
                          const SizedBox(width: 12),
                        ],
                        if (canStart)
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: c.busy || !c.consent ? null : c.start,
                              icon: const Icon(Icons.mic_rounded),
                              label: Text(
                                c.state == PracticeState.error
                                    ? 'Retry microphone'
                                    : 'Start recording',
                              ),
                            ),
                          )
                        else if (canStop)
                          Expanded(
                            child: FilledButton.icon(
                              onPressed:
                                  c.busy && c.state != PracticeState.starting
                                  ? null
                                  : () => c.stop(),
                              icon: const Icon(Icons.stop_rounded),
                              label: const Text('Stop recording'),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Semantics(
                      label: 'Recording input level',
                      value: !c.live.active || frame == null
                          ? 'Unavailable'
                          : '${frame.rmsDb.toStringAsFixed(1)} dBFS',
                      child: ExcludeSemantics(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            minHeight: 4,
                            value: !c.live.active || frame == null
                                ? 0
                                : (math.pow(10, frame.rmsDb / 20) * 7)
                                      .toDouble()
                                      .clamp(0, 1),
                            backgroundColor: scheme.surfaceContainerHighest,
                            color: frame?.f0 == null
                                ? scheme.primary
                                : PitchBand
                                      .values[(c.session?.categories ??
                                              categories)
                                          .category(frame!.f0!)]
                                      .tone(scheme),
                          ),
                        ),
                      ),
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
