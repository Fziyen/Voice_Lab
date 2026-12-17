import 'package:material_ui/material_ui.dart';

import '../../app/stable_analysis_text.dart' show StableBox;
import 'live_analysis_controller.dart';
import 'pitch_bands.dart';

class MicrophoneControl extends StatelessWidget {
  const MicrophoneControl({
    super.key,
    required this.controller,
    required this.showPitchBands,
    this.maxWidth = 740,
  });
  final LiveAnalysisController controller;
  final bool showPitchBands;

  /// Width of the centred status-and-button row.
  final double maxWidth;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final colors = Theme.of(context).colorScheme;
      final busy =
          controller.state == CaptureState.starting ||
          controller.state == CaptureState.stopping;
      final level = controller.current?.rmsDb;
      // A quiet microphone's boost stays visible while it applies.
      final boost = controller.inputBoostDb;
      (String, String) boosted((String, String) s) => boost == null
          ? s
          : ('${s.$1} • boosted', '${s.$2} • boosted ${boost.round()} dB');
      // One line: the short status shows; screen readers hear it in full.
      final (status, spoken) = switch (controller.state) {
        CaptureState.active => boosted(
          controller.current == null
              ? ('Listening…', 'Listening • acquiring analysis')
              : controller.current!.silent
              ? ('No voice', 'No voice detected')
              : controller.current!.f0 == null
              ? ('No pitch', 'Listening • pitch unavailable')
              : ('Mic on', 'Microphone active'),
        ),
        CaptureState.starting => ('Starting…', 'Awaiting permission'),
        CaptureState.stopping => ('Stopping…', 'Stopping microphone'),
        CaptureState.denied => ('Permission denied', 'Permission denied'),
        CaptureState.error => ('Input unavailable', 'Input unavailable'),
        CaptureState.stopped => ('Mic off', 'Microphone off'),
      };
      final starting = controller.state == CaptureState.starting;
      final running = controller.active || starting;
      // The input level is the bar's top edge, tinted by the pitch band.
      final meter = Semantics(
        label: 'Microphone input level',
        value: level == null
            ? 'Unavailable'
            : '${level.toStringAsFixed(1)} dBFS',
        child: ExcludeSemantics(
          child: LinearProgressIndicator(
            value: level == null ? 0 : ((level + 60) / 60).clamp(0, 1),
            minHeight: 3,
            color: PitchBands.forPitch(
              controller.current?.f0,
              colors,
              enabled: showPitchBands,
            ),
            backgroundColor: colors.surfaceContainerHighest,
          ),
        ),
      );
      final statusText = Row(
        children: [
          ExcludeSemantics(
            child: Container(
              width: 8,
              height: 8,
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
          Expanded(
            child: Semantics(
              liveRegion: true,
              label: spoken,
              child: ExcludeSemantics(
                child: Text(
                  status,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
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
      // Start and Stop take the same room, so nothing shifts between them.
      final button = StableBox(
        alignment: Alignment.center,
        sizing: [startButton(), stopButton()],
        child: running ? stopButton() : startButton(),
      );
      return ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            meter,
            SafeArea(
              top: false,
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxWidth),
                    child: Row(
                      children: [
                        Expanded(child: statusText),
                        const SizedBox(width: 16),
                        ConstrainedBox(
                          constraints: const BoxConstraints(minWidth: 112),
                          child: button,
                        ),
                      ],
                    ),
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
