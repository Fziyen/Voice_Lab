import 'package:flutter/material.dart';

import '../../app/stable_analysis_text.dart';
import 'live_analysis_controller.dart';
import 'pitch_bands.dart';

class MicrophoneControl extends StatelessWidget {
  const MicrophoneControl({
    super.key,
    required this.controller,
    required this.showPitchBands,
  });
  final LiveAnalysisController controller;
  final bool showPitchBands;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final colors = Theme.of(context).colorScheme;
      final busy =
          controller.state == CaptureState.starting ||
          controller.state == CaptureState.stopping;
      final level = controller.current?.rmsDb;
      final compact =
          MediaQuery.sizeOf(context).height < 500 ||
          MediaQuery.textScalerOf(context).scale(1) > 1.3;
      final status = switch (controller.state) {
        CaptureState.active =>
          controller.current == null
              ? compact
                    ? 'Acquiring analysis'
                    : 'Listening • acquiring analysis'
              : controller.current!.silent
              ? 'No voice detected'
              : controller.current!.f0 == null
              ? compact
                    ? 'Pitch unavailable'
                    : 'Listening • pitch unavailable'
              : 'Microphone active',
        CaptureState.starting => 'Awaiting permission',
        CaptureState.stopping => 'Stopping microphone',
        CaptureState.denied => 'Permission denied',
        CaptureState.error => 'Input unavailable',
        CaptureState.stopped => 'Microphone off',
      };
      final starting = controller.state == CaptureState.starting;
      final running = controller.active || starting;
      final meter = Semantics(
        label: 'Microphone input level',
        value: level == null
            ? 'Unavailable'
            : '${level.toStringAsFixed(1)} dBFS',
        child: ExcludeSemantics(
          child: LinearProgressIndicator(
            value: level == null ? 0 : ((level + 60) / 60).clamp(0, 1),
            minHeight: 4,
            borderRadius: BorderRadius.circular(4),
            color: PitchBands.forPitch(
              controller.current?.f0,
              colors,
              enabled: showPitchBands,
            ),
            backgroundColor: colors.surfaceContainerHighest,
          ),
        ),
      );
      // The dot sits on the first line, even when the status reserves room
      // for a longer message.
      final statusText = Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Container(
              width: 8,
              height: 8,
              margin: const EdgeInsets.only(top: 6),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: controller.active
                    ? colors.primary
                    : controller.state == CaptureState.error ||
                          controller.state == CaptureState.denied
                    ? colors.error
                    : colors.outline,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Semantics(
              liveRegion: true,
              child: StableAnalysisText(
                status,
                reserveWidth: true,
                sizingTexts: compact
                    ? const [
                        'Acquiring analysis',
                        'No voice detected',
                        'Pitch unavailable',
                        'Microphone active',
                        'Awaiting permission',
                        'Stopping microphone',
                        'Permission denied',
                        'Input unavailable',
                        'Microphone off',
                      ]
                    : const [
                        'Listening • acquiring analysis',
                        'No voice detected',
                        'Listening • pitch unavailable',
                        'Microphone active',
                        'Awaiting permission',
                        'Stopping microphone',
                        'Permission denied',
                        'Input unavailable',
                        'Microphone off',
                      ],
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
          ),
        ],
      );
      Widget stopButton() => FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: colors.onSurface,
          foregroundColor: colors.surface,
        ),
        onPressed: busy && !starting ? null : controller.stop,
        icon: const Icon(Icons.stop_rounded, size: 20),
        label: const Text('Stop'),
      );
      Widget startButton() => FilledButton.icon(
        onPressed: busy ? null : controller.start,
        icon: const Icon(Icons.mic_rounded, size: 20),
        label: const Text('Start'),
      );
      // Start and Stop take the same room, so the status text never re-wraps.
      final plainButton = running ? stopButton() : startButton();
      final button = StableBox(
        alignment: Alignment.center,
        sizing: [startButton(), stopButton()],
        child: plainButton,
      );
      return DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).scaffoldBackgroundColor,
          border: Border(top: BorderSide(color: colors.outlineVariant)),
        ),
        child: SafeArea(
          top: false,
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 740),
                child: compact
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          statusText,
                          const SizedBox(height: 8),
                          meter,
                          const SizedBox(height: 10),
                          plainButton,
                        ],
                      )
                    : Row(
                        children: [
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                statusText,
                                const SizedBox(height: 8),
                                meter,
                                const SizedBox(height: 4),
                                StableAnalysisText(
                                  level == null
                                      ? 'Input level: unavailable'
                                      : 'Input ${level.toStringAsFixed(1)} dBFS',
                                  sizingTexts: const [
                                    'Input level: unavailable',
                                    'Input -120.0 dBFS',
                                  ],
                                  reserveWidth: true,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 16),
                          ConstrainedBox(
                            constraints: const BoxConstraints(minWidth: 132),
                            child: button,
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
