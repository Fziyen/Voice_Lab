import 'package:flutter/material.dart';
import '../live_analysis/live_scroll_clock.dart';
import '../../app/lab_select.dart';
import '../../app/analysis_widgets.dart';
import '../../app/stable_analysis_text.dart';
import '../../app/paced_readout.dart';
import '../../app/page_widgets.dart';
import '../../app/measurement_summary.dart';
import '../../core/models/voice_preferences.dart';
import '../live_analysis/analysis_view_source.dart';
import '../live_analysis/analysis_charts.dart';
import '../live_analysis/formant_history_chart.dart';
import '../guided_vowels/guided_vowel_panel.dart';
import 'session_models.dart';

class SessionGraphs extends StatelessWidget {
  const SessionGraphs({
    super.key,
    required this.source,
    required this.mask,
    this.preferences = const VoicePreferences(),
    this.categories,
  });
  final AnalysisViewSource source;
  final int mask;
  final VoicePreferences preferences;
  final PitchCategories? categories;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: source,
    builder: (context, _) {
      final f = source.current;
      final retainMissing =
          f != null &&
          !f.clipped &&
          (source.active || source.timelineUs != null);
      final pitch = LabCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const PanelHeading(
              title: 'Pitch',
              icon: Icons.multiline_chart_rounded,
            ),
            PacedReadout<double>(
              value: f?.silent == true || f?.clipped == true ? null : f?.f0,
              retainMissing: retainMissing,
              expireMissing: f?.silent == true || f?.f0 == null,
              resetKey: source,
              builder: (context, value) => StableAnalysisText(
                value == null ? '— Hz' : '${value.toStringAsFixed(1)} Hz',
                sizingTexts: const ['600.0 Hz'],
                style: Theme.of(context).textTheme.headlineSmall!.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            StableAnalysisText(
              f?.signalLabel ??
                  (source.active
                      ? 'Listening • waiting for voiced sound'
                      : 'Unavailable • microphone off'),
              sizingTexts: pitchSignalStates,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            AnalysisChart(
              controller: source,
              height: ChartStyle.compactHeight,
              gridStep: ChartStyle.compactGridStep,
              showPitchBands: preferences.showPitchBands,
              pitchPartition: categories == null
                  ? null
                  : RangeValues(categories!.lower, categories!.upper),
              goal:
                  VoicePreferences.validRange(
                    preferences.lower,
                    preferences.upper,
                  )
                  ? RangeValues(preferences.lower!, preferences.upper!)
                  : null,
            ),
          ],
        ),
      );
      final resonance = LabCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const PanelHeading(
              title: 'Resonance • experimental',
              icon: Icons.waves_rounded,
            ),
            FormantValues(
              formants: f?.formants,
              retainMissing: retainMissing,
              expireMissing: f?.silent == true || f?.f0 == null,
            ),
            const SizedBox(height: 8),
            StableAnalysisText(
              f?.formants == null
                  ? source.active
                        ? 'Unavailable • insufficient supported signal'
                        : 'Unavailable • microphone off'
                  : 'Estimated • confidence has not been validated',
              sizingTexts: formantSignalStates,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const Text(
              'Estimated formants vary with vowels. Free speech has no validated resonance score or baseline comparison.',
            ),
            FormantHistoryChart(
              controller: source,
              height: ChartStyle.compactHeight,
            ),
          ],
        ),
      );
      final spectrum = LabCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const PanelHeading(
              title: 'Spectrogram',
              icon: Icons.graphic_eq_rounded,
            ),
            const Text('0–5 kHz • −90 to −15 dBFS • Hann STFT'),
            AnalysisChart(
              controller: source,
              spectrogram: true,
              showFormants: preferences.showFormants,
              height: ChartStyle.spectrogramHeight,
            ),
          ],
        ),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (mask != 0)
            Align(
              alignment: Alignment.centerLeft,
              child: MeasurementSummaryButton(source: source),
            ),
          if (mask & 3 == 3)
            AdaptivePanels(first: pitch, second: resonance)
          else ...[
            if (mask & 1 != 0) pitch,
            if (mask & 2 != 0) resonance,
          ],
          if (mask & 4 != 0) ...[const SizedBox(height: 16), spectrum],
          if (mask == 0)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Graphs hidden. Recording and analysis continue.'),
            ),
        ],
      );
    },
  );
}

int graphMask(SessionDisplay mode, int custom) => switch (mode) {
  SessionDisplay.pitch => 1,
  SessionDisplay.resonance => 2,
  SessionDisplay.spectrogram => 4,
  SessionDisplay.all => 7,
  SessionDisplay.reading => 0,
  SessionDisplay.custom => custom,
};
String sessionTime(int us) {
  final seconds = us ~/ 1000000, minutes = seconds ~/ 60;
  return '${minutes.toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
}

class DisplaySelector extends StatelessWidget {
  const DisplaySelector({
    super.key,
    required this.mode,
    required this.onChanged,
    this.reading = true,
  });
  final SessionDisplay mode;
  final ValueChanged<SessionDisplay> onChanged;
  final bool reading;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 220,
    child: LabSelect<SessionDisplay>(
      dense: true,
      icon: Icons.tune_rounded,
      semanticLabel: reading
          ? 'Practice display mode'
          : 'Recorded graph display mode',
      value: mode,
      options: [
        for (final value in SessionDisplay.values)
          if (reading || value != SessionDisplay.reading)
            (value, _displayLabel(value)),
      ],
      onChanged: onChanged,
    ),
  );
}

String _displayLabel(SessionDisplay value) => switch (value) {
  SessionDisplay.all => 'All graphs',
  SessionDisplay.custom => 'Custom',
  _ => value.name[0].toUpperCase() + value.name.substring(1),
};

class GraphToggles extends StatelessWidget {
  const GraphToggles({super.key, required this.mask, required this.onChanged});
  final int mask;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    children: [
      for (final (label, bit) in [
        ('Pitch', 1),
        ('Resonance', 2),
        ('Spectrogram', 4),
      ])
        FilterChip(
          label: Text(label),
          selected: mask & bit != 0,
          onSelected: (v) => onChanged(v ? mask | bit : mask & ~bit),
        ),
    ],
  );
}

/// Pitch graph that fills all the space it is given, like the expanded Live
/// graph: a one-line readout on top, then the chart using every remaining
/// pixel. Used while recording a practice session.
class PitchFullView extends StatelessWidget {
  const PitchFullView({
    super.key,
    required this.source,
    this.preferences = const VoicePreferences(),
    this.categories,
  });
  final AnalysisViewSource source;
  final VoicePreferences preferences;
  final PitchCategories? categories;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final goal =
        VoicePreferences.validRange(preferences.lower, preferences.upper)
        ? RangeValues(preferences.lower!, preferences.upper!)
        : null;
    return ListenableBuilder(
      listenable: source,
      builder: (context, _) {
        final f = source.current;
        final retainMissing =
            f != null &&
            !f.clipped &&
            (source.active || source.timelineUs != null);
        return Column(
          key: const ValueKey('practice-full-pitch'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.end,
                spacing: 12,
                runSpacing: 2,
                children: [
                  Semantics(
                    label: 'Current pitch',
                    child: PacedReadout<double>(
                      value: f?.silent == true || f?.clipped == true
                          ? null
                          : f?.f0,
                      retainMissing: retainMissing,
                      expireMissing: f?.silent == true || f?.f0 == null,
                      resetKey: source,
                      builder: (context, value) => StableAnalysisText(
                        value == null
                            ? '— Hz'
                            : '${value.toStringAsFixed(1)} Hz',
                        sizingTexts: const ['600.0 Hz'],
                        reserveWidth: true,
                        style: theme.textTheme.headlineMedium!.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: StableAnalysisText(
                      f?.signalLabel ??
                          (source.active
                              ? 'Listening • waiting for voiced sound'
                              : 'Unavailable • microphone off'),
                      sizingTexts: pitchSignalStates,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) => AnalysisChart(
                  controller: source,
                  expanded: true,
                  edgeToEdge: true,
                  gridStep: preferences.pitchGridStep,
                  height: constraints.maxHeight,
                  showPitchBands: preferences.showPitchBands,
                  pitchPartition: categories == null
                      ? null
                      : RangeValues(categories!.lower, categories!.upper),
                  goal: goal,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
