import 'package:flutter/material.dart';

import '../../app/analysis_widgets.dart';
import '../../app/design_tokens.dart';
import '../../app/lab_select.dart';
import '../../app/measurement_summary.dart';
import '../../app/paced_readout.dart';
import '../../app/page_widgets.dart';
import '../../app/stable_analysis_text.dart';
import '../../core/models/voice_preferences.dart';
import '../guided_vowels/guided_vowel_panel.dart';
import '../live_analysis/analysis_charts.dart';
import '../live_analysis/analysis_view_source.dart';
import '../live_analysis/formant_history_chart.dart';
import '../live_analysis/intonation_readout.dart';
import '../live_analysis/live_scroll_clock.dart';
import '../live_analysis/resonance_meter.dart';
import '../live_analysis/resonance_notice.dart';
import 'session_models.dart';

class SessionGraphs extends StatelessWidget {
  const SessionGraphs({
    super.key,
    required this.source,
    required this.mask,
    this.preferences = const VoicePreferences(),
    this.categories,
    this.onResonanceChoice,
  });
  final AnalysisViewSource source;
  final int mask;
  final VoicePreferences preferences;

  /// Shows the first-time resonance note until it is answered.
  final ValueChanged<bool>? onResonanceChoice;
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
            PanelHeading(
              title: 'Pitch',
              icon: Icons.multiline_chart_rounded,
              accent: FeatureColors.pitch(context),
              trailing: ExpandGraphButton(
                tooltip: 'Expand pitch graph',
                onPressed: () => openFullScreenPitch(
                  context,
                  source,
                  preferences,
                  categories,
                ),
              ),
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
            const SizedBox(height: 8),
            IntonationReadout(source: source),
          ],
        ),
      );
      final resonance = LabCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PanelHeading(
              title: 'Resonance',
              icon: Icons.waves_rounded,
              accent: FeatureColors.resonance(context),
              trailing: ExpandGraphButton(
                tooltip: 'Expand resonance graph',
                onPressed: () => openFullScreenGraph(
                  context,
                  title: 'Resonance',
                  chart: (height) => FormantHistoryChart(
                    controller: source,
                    expanded: true,
                    height: height,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            if (preferences.showResonanceMeter) ...[
              if (!preferences.resonanceNoticeSeen &&
                  onResonanceChoice != null) ...[
                ResonanceNotice(onChoice: onResonanceChoice!),
                const SizedBox(height: 12),
              ],
              LiveResonanceMeter(source: source, goal: preferences.goal),
              const SizedBox(height: 14),
            ],
            FormantValues(
              formants: f?.formants,
              retainMissing: retainMissing,
              expireMissing: f?.silent == true || f?.f0 == null,
            ),
            const SizedBox(height: 8),
            StableAnalysisText(
              f?.formants == null
                  ? f?.noisy == true
                        ? 'Too noisy for resonance • try a quieter spot'
                        : source.active
                        ? 'Unavailable • insufficient supported signal'
                        : 'Unavailable • microphone off'
                  : 'Measured • from the last voiced moment',
              sizingTexts: formantSignalStates,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const Text(
              'F1–F3 change with every vowel; the meter above compares fairly across vowels.',
            ),
            FormantHistoryChart(controller: source),
          ],
        ),
      );
      final spectrum = LabCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PanelHeading(
              title: 'Spectrogram',
              icon: Icons.graphic_eq_rounded,
              accent: FeatureColors.spectrum(context),
              trailing: ExpandGraphButton(
                tooltip: 'Expand spectrogram',
                onPressed: () => openFullScreenGraph(
                  context,
                  title: 'Spectrogram',
                  chart: (height) => AnalysisChart(
                    controller: source,
                    spectrogram: true,
                    expanded: true,
                    showFormants: preferences.showFormants,
                    height: height,
                  ),
                ),
              ),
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

class ExpandGraphButton extends StatelessWidget {
  const ExpandGraphButton({
    super.key,
    required this.tooltip,
    required this.onPressed,
  });
  final String tooltip;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    icon: const Icon(Icons.open_in_full_rounded, size: 20),
  );
}

/// Shows one graph full screen. It's a view on the same source, so recording
/// or playback carries on underneath.
Future<void> openFullScreenGraph(
  BuildContext context, {
  required String title,
  required Widget Function(double height) chart,
  Widget? readout,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) =>
        FullScreenGraphPage(title: title, chart: chart, readout: readout),
  ),
);

Future<void> openFullScreenPitch(
  BuildContext context,
  AnalysisViewSource source,
  VoicePreferences preferences,
  PitchCategories? categories,
) => openFullScreenGraph(
  context,
  title: 'Pitch',
  readout: _LivePitchReadout(source: source),
  chart: (height) => AnalysisChart(
    controller: source,
    expanded: true,
    edgeToEdge: true,
    height: height,
    gridStep: preferences.pitchGridStep,
    showPitchBands: preferences.showPitchBands,
    pitchPartition: categories == null
        ? null
        : RangeValues(categories.lower, categories.upper),
    goal: VoicePreferences.validRange(preferences.lower, preferences.upper)
        ? RangeValues(preferences.lower!, preferences.upper!)
        : null,
  ),
);

class FullScreenGraphPage extends StatelessWidget {
  const FullScreenGraphPage({
    super.key,
    required this.title,
    required this.chart,
    this.readout,
  });
  final String title;
  final Widget Function(double height) chart;
  final Widget? readout;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Exit full screen',
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.fullscreen_exit_rounded),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                ?readout,
              ],
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) => chart(constraints.maxHeight),
            ),
          ),
        ],
      ),
    ),
  );
}

class _LivePitchReadout extends StatelessWidget {
  const _LivePitchReadout({required this.source});
  final AnalysisViewSource source;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: source,
    builder: (context, _) {
      final f = source.current;
      return PacedReadout<double>(
        value: f?.silent == true || f?.clipped == true ? null : f?.f0,
        retainMissing:
            f != null &&
            !f.clipped &&
            (source.active || source.timelineUs != null),
        expireMissing: f?.silent == true || f?.f0 == null,
        resetKey: source,
        builder: (context, value) => StableAnalysisText(
          value == null ? '— Hz' : '${value.toStringAsFixed(1)} Hz',
          sizingTexts: const ['600.0 Hz'],
          reserveWidth: true,
          style: Theme.of(context).textTheme.titleLarge!.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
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
  SessionDisplay.split => 1,
  SessionDisplay.custom => custom,
};
String sessionTime(int us) {
  final seconds = us ~/ 1000000, minutes = seconds ~/ 60;
  return '${minutes.toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
}

/// When a session was recorded, e.g. "Nov 29, 2026 · 18:30".
String sessionDate(DateTime date) {
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final local = date.toLocal();
  return '${months[local.month - 1]} ${local.day}, ${local.year} · '
      '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
}

class DisplaySelector extends StatelessWidget {
  const DisplaySelector({
    super.key,
    required this.mode,
    required this.onChanged,
    this.reading = true,
    this.width = 220,
  });
  final SessionDisplay mode;
  final ValueChanged<SessionDisplay> onChanged;
  final bool reading;

  /// Null fills the width it's given (the label then shortens with an
  /// ellipsis).
  final double? width;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: LabSelect<SessionDisplay>(
      dense: true,
      icon: Icons.tune_rounded,
      semanticLabel: reading
          ? 'Practice display mode'
          : 'Recorded graph display mode',
      value: mode,
      options: [
        for (final value in SessionDisplay.values)
          if (reading || !value.showsPassage) (value, _displayLabel(value)),
      ],
      onChanged: onChanged,
    ),
  );
}

String _displayLabel(SessionDisplay value) => switch (value) {
  SessionDisplay.all => 'All graphs',
  SessionDisplay.split => 'Reading + pitch',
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
    runSpacing: 8,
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

/// Pitch graph filling all the space it's given: a one-line readout, then the
/// chart. Used while recording.
class PitchFullView extends StatelessWidget {
  const PitchFullView({
    super.key,
    required this.source,
    this.preferences = const VoicePreferences(),
    this.categories,
    this.compact = false,
  });
  final AnalysisViewSource source;
  final VoicePreferences preferences;
  final PitchCategories? categories;

  /// One-line readout that never wraps, for the split view, where the
  /// chart needs every pixel of its half.
  final bool compact;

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
        final pitch = Semantics(
          label: 'Current pitch',
          child: PacedReadout<double>(
            value: f?.silent == true || f?.clipped == true ? null : f?.f0,
            retainMissing: retainMissing,
            expireMissing: f?.silent == true || f?.f0 == null,
            resetKey: source,
            builder: (context, value) => StableAnalysisText(
              value == null ? '— Hz' : '${value.toStringAsFixed(1)} Hz',
              sizingTexts: const ['600.0 Hz'],
              reserveWidth: true,
              style:
                  (compact
                          ? theme.textTheme.headlineSmall
                          : theme.textTheme.headlineMedium)!
                      .copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
            ),
          ),
        );
        final signal =
            f?.signalLabel ??
            (source.active
                ? 'Listening • waiting for voiced sound'
                : 'Unavailable • microphone off');
        final expand = ExpandGraphButton(
          tooltip: 'Expand pitch graph',
          onPressed: () =>
              openFullScreenPitch(context, source, preferences, categories),
        );
        return Column(
          key: const ValueKey('practice-full-pitch'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 12, right: 4),
              child: compact
                  ? LayoutBuilder(
                      builder: (context, box) => Row(
                        children: [
                          // Shrinks only when even the number alone can't
                          // fit (narrow phones at very large text).
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: box.maxWidth * .6,
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: pitch,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              signal,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                          expand,
                        ],
                      ),
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Wrap(
                            crossAxisAlignment: WrapCrossAlignment.end,
                            spacing: 12,
                            runSpacing: 2,
                            children: [
                              pitch,
                              Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: StableAnalysisText(
                                  signal,
                                  sizingTexts: pitchSignalStates,
                                  reserveWidth: true,
                                  style: theme.textTheme.bodySmall,
                                ),
                              ),
                            ],
                          ),
                        ),
                        expand,
                      ],
                    ),
            ),
            SizedBox(height: compact ? 2 : 6),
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
