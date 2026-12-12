import 'package:material_ui/material_ui.dart';

import '../../app/paced_readout.dart';
import '../../app/stable_analysis_text.dart';
import 'analysis_view_source.dart';
import 'intonation.dart';

/// Live or replayed melody: how much pitch moved over the last [windowUs],
/// in semitones, whatever its level. Paced like the other readouts.
class IntonationReadout extends StatelessWidget {
  const IntonationReadout({
    super.key,
    required this.source,
    this.windowUs = 8000000,
  });
  final AnalysisViewSource source;
  final int windowUs;

  static IntonationStats? measureWindow(
    AnalysisViewSource source,
    int windowUs,
  ) {
    final points = source.pitchTrace;
    if (points.isEmpty) return null;
    final now = source.timelineUs ?? points.last.timestampUs;
    return Intonation.measure(
      points.where(
        (p) => p.timestampUs <= now && now - p.timestampUs <= windowUs,
      ),
    );
  }

  static String describe(IntonationStats s) =>
      'Melody • range ${s.rangeSemitones.toStringAsFixed(1)} semitones • '
      'movement ${s.movement.toStringAsFixed(1)} semitones/s';

  static const waitingActive = 'Melody • keep speaking for a few seconds';
  static const waitingIdle = 'Melody • shows after a few seconds of speech';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: source,
    builder: (context, _) => Semantics(
      label: 'Intonation',
      child: PacedReadout<IntonationStats>(
        value: measureWindow(source, windowUs),
        resetKey: source,
        builder: (context, stats) => StableAnalysisText(
          stats != null
              ? describe(stats)
              : source.active
              ? waitingActive
              : waitingIdle,
          sizingTexts: const [
            'Melody • range 24.0 semitones • movement 24.0 semitones/s',
            waitingActive,
            waitingIdle,
          ],
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    ),
  );
}
