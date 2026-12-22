import 'package:material_ui/material_ui.dart';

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
                      : source.timelineUs != null
                      ? replayNoPitch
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
                        : source.timelineUs != null
                        ? replayNoFormants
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
          if (mask & 7 == 7)
            // Side by side, the spectrogram goes under pitch, so the
            // columns end close together instead of leaving a gap under
            // pitch. Short windows (a phone on its side) keep it below.
            LayoutBuilder(
              builder: (context, constraints) =>
                  constraints.maxWidth < 780 ||
                      MediaQuery.sizeOf(context).height < 520 ||
                      MediaQuery.textScalerOf(context).scale(1) > 1.5
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AdaptivePanels(first: pitch, second: resonance),
                        const SizedBox(height: 16),
                        spectrum,
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              pitch,
                              const SizedBox(height: LabSpace.lg),
                              spectrum,
                            ],
                          ),
                        ),
                        const SizedBox(width: LabSpace.lg),
                        Expanded(child: resonance),
                      ],
                    ),
            )
          else if (mask & 3 == 3)
            AdaptivePanels(first: pitch, second: resonance)
          else ...[
            if (mask & 1 != 0) pitch,
            if (mask & 2 != 0) resonance,
          ],
          if (mask & 4 != 0 && mask & 7 != 7) ...[
            const SizedBox(height: 16),
            spectrum,
          ],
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

/// Controls that follow the graphs below it into full screen, such as the
/// playback bar while reviewing a recording.
class FullScreenControls extends InheritedWidget {
  const FullScreenControls({
    super.key,
    required this.bar,
    this.keys,
    required super.child,
  });

  /// Shown along the bottom of a full-screen graph.
  final Widget bar;

  /// Wraps the full-screen page, for its keyboard shortcuts.
  final Widget Function(Widget child)? keys;

  static FullScreenControls? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<FullScreenControls>();

  @override
  bool updateShouldNotify(FullScreenControls old) => false;
}

/// Shows one graph full screen. It's a view on the same source, so recording
/// or playback carries on underneath, and any [FullScreenControls] above
/// [context] come along.
Future<void> openFullScreenGraph(
  BuildContext context, {
  required String title,
  required Widget Function(double height) chart,
  Widget? readout,
}) {
  final controls = FullScreenControls.maybeOf(context);
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) {
        final page = FullScreenGraphPage(
          title: title,
          chart: chart,
          readout: readout,
          bar: controls?.bar,
        );
        return controls?.keys?.call(page) ?? page;
      },
    ),
  );
}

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
    this.bar,
  });
  final String title;
  final Widget Function(double height) chart;
  final Widget? readout;

  /// Controls along the bottom, such as the playback bar.
  final Widget? bar;
  @override
  Widget build(BuildContext context) => Scaffold(
    bottomNavigationBar: bar,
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
                // Large text on a narrow phone shrinks the readout rather
                // than pushing it off the edge.
                if (readout != null)
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerEnd,
                      child: readout,
                    ),
                  ),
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

/// The month [date] falls in, e.g. "November 2026".
String monthLabel(DateTime date) {
  const months = [
    'January', 'February', 'March', 'April', 'May', 'June', //
    'July', 'August', 'September', 'October', 'November', 'December',
  ];
  final local = date.toLocal();
  return '${months[local.month - 1]} ${local.year}';
}

class DisplaySelector extends StatelessWidget {
  const DisplaySelector({
    super.key,
    required this.mode,
    required this.onChanged,
    this.reading = true,
    this.width = 220,
    this.split = defaultSplit,
    this.onSplitChanged,
  });
  final SessionDisplay mode;
  final ValueChanged<SessionDisplay> onChanged;
  final bool reading;

  /// Null fills the width it's given (the label then shortens with an
  /// ellipsis).
  final double? width;

  /// The split view's panes. With [onSplitChanged], the menu offers every
  /// pair ("Reading + pitch", "Pitch + resonance"…) in place of one split
  /// entry.
  final SplitPair split;
  final ValueChanged<SplitPair>? onSplitChanged;

  @override
  Widget build(BuildContext context) {
    final current = sortedSplit(split);
    return SizedBox(
      width: width,
      child: LabSelect<(SessionDisplay, SplitPair?)>(
        dense: true,
        icon: _displayIcon(mode),
        optionIcons: (choice) => _DisplayIcons(
          mode: choice.$1,
          // The chosen pair's icons follow its on-screen order, as its label.
          pair: choice.$2 == current ? split : choice.$2,
          pairs: reading && onSplitChanged != null,
        ),
        semanticLabel: reading
            ? 'Practice display mode'
            : 'Recorded graph display mode',
        // Room for every view and pair without scrolling on most phones.
        menuHeight: 520,
        value: (mode, mode == SessionDisplay.split ? current : null),
        // Single views first (graphs, then the passage), then the pairs.
        options: [
          for (final value in const [
            SessionDisplay.pitch,
            SessionDisplay.resonance,
            SessionDisplay.spectrogram,
            SessionDisplay.all,
            SessionDisplay.custom,
            SessionDisplay.reading,
          ])
            if (reading || !value.showsPassage)
              ((value, null), _displayLabel(value)),
          if (reading && onSplitChanged != null)
            for (final pair in splitPairs)
              // The chosen pair reads in its on-screen order.
              (
                (SessionDisplay.split, pair),
                splitLabel(pair == current ? split : pair),
              ),
        ],
        onChanged: (choice) => choice.$2 == null
            ? onChanged(choice.$1)
            : onSplitChanged!(choice.$2!),
      ),
    );
  }
}

IconData _displayIcon(SessionDisplay value) => switch (value) {
  SessionDisplay.all => Icons.grid_view_rounded,
  SessionDisplay.split => Icons.vertical_split_outlined,
  SessionDisplay.custom => Icons.tune_rounded,
  SessionDisplay.pitch => Icons.multiline_chart_rounded,
  SessionDisplay.resonance => Icons.waves_rounded,
  SessionDisplay.spectrogram => Icons.graphic_eq_rounded,
  SessionDisplay.reading => Icons.menu_book_outlined,
};

/// The icons beside a view in the display menu: one for a single view, two
/// for a split pair, in the colours those views have elsewhere.
class _DisplayIcons extends StatelessWidget {
  const _DisplayIcons({required this.mode, this.pair, required this.pairs});
  final SessionDisplay mode;
  final SplitPair? pair;

  /// Whether the menu also offers pairs: single icons then take the same
  /// width, so all the labels line up.
  final bool pairs;

  static const _size = 18.0, _gap = 6.0;

  @override
  Widget build(BuildContext context) {
    Widget icon(SessionDisplay view) => Icon(
      _displayIcon(view),
      size: _size,
      color: switch (view) {
        SessionDisplay.pitch => FeatureColors.pitch(context),
        SessionDisplay.resonance => FeatureColors.resonance(context),
        SessionDisplay.spectrogram => FeatureColors.spectrum(context),
        SessionDisplay.reading => FeatureColors.growth(context),
        _ => Theme.of(context).colorScheme.onSurfaceVariant,
      },
    );
    return SizedBox(
      width: pairs ? 2 * _size + _gap : _size,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: _gap,
        children: [
          if (pair case (final first, final second)) ...[
            icon(first.display),
            icon(second.display),
          ] else
            icon(mode),
        ],
      ),
    );
  }
}

String _displayLabel(SessionDisplay value) => switch (value) {
  SessionDisplay.all => 'All graphs',
  SessionDisplay.split => 'Split screen',
  SessionDisplay.custom => 'Custom',
  _ => value.name[0].toUpperCase() + value.name.substring(1),
};

/// One line over a split-view graph: the reading (shrunk only when even it
/// can't fit, on narrow phones at very large text), what it means, and the
/// full-screen button.
class _PaneHeader extends StatelessWidget {
  const _PaneHeader({
    required this.lead,
    required this.signal,
    required this.expand,
  });
  final Widget lead, expand;
  final String signal;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 12, right: 4),
    child: LayoutBuilder(
      builder: (context, box) => Row(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: box.maxWidth * .6),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: lead,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              signal,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          expand,
        ],
      ),
    ),
  );
}

/// Resonance filling the space it's given, for the split view: F1–F3 on one
/// line, the resonance meter (when it's on and the pane is tall enough),
/// then the formant chart.
class ResonanceFullView extends StatelessWidget {
  const ResonanceFullView({
    super.key,
    required this.source,
    this.preferences = const VoicePreferences(),
  });
  final AnalysisViewSource source;
  final VoicePreferences preferences;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: source,
    builder: (context, _) {
      final theme = Theme.of(context);
      final f = source.current;
      final values = f?.formants;
      final supported =
          values != null &&
          values.length == 3 &&
          values.every((v) => v.isFinite && v > 0 && v <= 5000) &&
          values[0] < values[1] &&
          values[1] < values[2];
      final readout = Semantics(
        label: 'Formants',
        child: PacedReadout<List<double>>(
          value: supported ? values : null,
          retainMissing:
              f != null &&
              !f.clipped &&
              (source.active || source.timelineUs != null) &&
              values == null,
          expireMissing: f?.silent == true || f?.f0 == null,
          resetKey: source,
          builder: (context, shown) => Text(
            shown == null
                ? '— Hz'
                : 'F1 ${shown[0].round()} · F2 ${shown[1].round()} · '
                      'F3 ${shown[2].round()}',
            maxLines: 1,
            style: theme.textTheme.titleMedium!.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      );
      final signal = values == null
          ? f?.noisy == true
                ? 'Too noisy • try a quieter spot'
                : source.active
                ? 'Insufficient signal'
                : source.timelineUs != null
                ? replayNoFormants
                : 'Unavailable • microphone off'
          : 'Hz • last voiced moment';
      return Column(
        key: const ValueKey('practice-full-resonance'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PaneHeader(
            lead: readout,
            signal: signal,
            expand: ExpandGraphButton(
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
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) => Padding(
                padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Large text makes the meter taller, so it needs a
                    // taller pane to leave the chart room.
                    if (preferences.showResonanceMeter &&
                        box.maxHeight >=
                            260 *
                                MediaQuery.textScalerOf(
                                  context,
                                ).scale(1).clamp(1, 2)) ...[
                      LiveResonanceMeter(
                        source: source,
                        goal: preferences.goal,
                        compact: true,
                      ),
                      const SizedBox(height: 10),
                    ],
                    Expanded(
                      child: FormantHistoryChart(
                        controller: source,
                        expanded: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// The spectrogram filling the space it's given, for the split view.
class SpectrogramFullView extends StatelessWidget {
  const SpectrogramFullView({
    super.key,
    required this.source,
    this.preferences = const VoicePreferences(),
  });
  final AnalysisViewSource source;
  final VoicePreferences preferences;

  @override
  Widget build(BuildContext context) => Column(
    key: const ValueKey('practice-full-spectrogram'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _PaneHeader(
        lead: Text(
          'Spectrogram',
          maxLines: 1,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        signal: '0–5 kHz • −90 to −15 dBFS',
        expand: ExpandGraphButton(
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
      const SizedBox(height: 2),
      Expanded(
        child: LayoutBuilder(
          builder: (context, box) => AnalysisChart(
            controller: source,
            spectrogram: true,
            expanded: true,
            edgeToEdge: true,
            showFormants: preferences.showFormants,
            height: box.maxHeight,
          ),
        ),
      ),
    ],
  );
}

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
                : source.timelineUs != null
                ? replayNoPitch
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
            if (compact)
              _PaneHeader(lead: pitch, signal: signal, expand: expand)
            else
              Padding(
                padding: const EdgeInsets.only(left: 12, right: 4),
                child: Row(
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
