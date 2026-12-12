import 'package:material_ui/material_ui.dart';

import '../../app/analysis_widgets.dart';
import '../../app/design_tokens.dart';
import '../../core/models/voice_preferences.dart';
import '../live_analysis/intonation.dart';
import '../live_analysis/pitch_bands.dart';
import '../live_analysis/resonance_meter.dart';
import '../live_analysis/resonance_notice.dart';
import 'session_models.dart';

/// Static, recorded measurements. These cards never infer a voice or gender score.
class PitchResultCard extends StatelessWidget {
  const PitchResultCard({
    super.key,
    required this.session,
    this.onReview,
    this.goal,
    this.direction,
  });
  final PracticeSession session;
  final VoidCallback? onReview;

  /// The personal target range from Settings, if one is set.
  final RangeValues? goal;

  /// The voice direction from Settings, which decides where "too high" or
  /// "too low" begins.
  final VoiceGoal? direction;

  @override
  Widget build(BuildContext context) {
    final summary = session.summary ?? const <String, dynamic>{};
    final colors = Theme.of(context).colorScheme;
    final percentages = _percentages(summary['percentages']);
    final voicedUs = _duration(summary['voiced_us']);
    final excludedUs = _duration(summary['excluded_us']);
    final coverage = voicedUs == null
        ? null
        : session.durationUs == 0
        ? 0.0
        : voicedUs <= session.durationUs
        ? voicedUs / session.durationUs
        : null;
    String hz(String key) {
      final value = summary[key];
      return value is num && value.isFinite && value >= 65 && value <= 600
          ? value.toStringAsFixed(1)
          : '—';
    }

    return LabCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeading(
            title: 'Pitch',
            icon: Icons.graphic_eq_rounded,
            accent: FeatureColors.pitch(context),
          ),
          const SizedBox(height: 6),
          const Text('A snapshot of your voiced sound.'),
          const SizedBox(height: 20),
          ResultMetricGrid(
            children: [
              ResultMetric(label: 'Average', value: hz('mean_hz'), unit: 'Hz'),
              ResultMetric(label: 'Median', value: hz('median_hz'), unit: 'Hz'),
              ResultMetric(
                label: 'Lowest',
                value: hz('minimum_hz'),
                unit: 'Hz',
              ),
              ResultMetric(
                label: 'Highest',
                value: hz('maximum_hz'),
                unit: 'Hz',
              ),
            ],
          ),
          const SizedBox(height: 20),
          TargetRangeShare(session: session, goal: goal, direction: direction),
          const SizedBox(height: 20),
          Text(
            'Pitch range distribution',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 10),
          if (percentages == null)
            const InfoNote(
              text: 'Not enough voiced audio for pitch distribution.',
            )
          else ...[
            Semantics(
              label: 'Pitch distribution in valid voiced time',
              value: List.generate(
                3,
                (i) => '${_categoryNames[i]}: ${percentages[i]} percent',
              ).join(', '),
              child: ExcludeSemantics(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(LabRadius.control),
                  child: SizedBox(
                    height: 12,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < 3; i++)
                          if (percentages[i] > 0)
                            Expanded(
                              flex: percentages[i],
                              child: ColoredBox(
                                color: PitchBand.values[i].tone(colors),
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < 3; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: PitchBand.values[i].tone(colors),
                        shape: BoxShape.circle,
                      ),
                      child: const SizedBox(width: 9, height: 9),
                    ),
                    const SizedBox(width: 9),
                    Expanded(child: Text(_categoryNames[i])),
                    const SizedBox(width: 8),
                    Text(
                      '${percentages[i]}%',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 12),
          const InfoNote(
            text: 'Pitch ranges describe frequency, not your gender.',
          ),
          const SizedBox(height: 16),
          ResultCoverage(label: 'Voice measured', fraction: coverage),
          const SizedBox(height: 8),
          ResultDetails(
            title: 'How pitch is measured',
            children: [
              ResultDetailRow(label: 'Voiced time', value: _seconds(voicedUs)),
              ResultDetailRow(
                label: 'Excluded time',
                value: _seconds(excludedUs),
              ),
              ResultDetailRow(
                label: 'Pitch boundaries',
                value:
                    '${session.categories.lower} / ${session.categories.upper} Hz',
              ),
              const SizedBox(height: 8),
              const Text(
                'Percentages count accepted voiced time only. Silence, clipping and uncertain pitch are excluded. Below the lower boundary is male-associated pitch; between boundaries is androgynous-associated pitch; at or above the upper boundary is female-associated pitch. These editable conventions describe frequency, not identity or how your whole voice sounds.',
              ),
              const SizedBox(height: 8),
              const Text(
                'The recording retains its original boundaries (configuration v1). Average is weighted by voiced time; median uses 0.1 Hz bins. Minimum and maximum include accepted voiced measurements only.',
              ),
            ],
          ),
          if (onReview != null)
            InlineAction(
              onPressed: onReview,
              icon: Icons.play_circle_outline_rounded,
              label: 'Review pitch',
            ),
        ],
      ),
    );
  }
}

const _categoryNames = [
  'Masculine pitch range',
  'Androgynous pitch range',
  'Feminine pitch range',
];

class ResonanceResultCard extends StatelessWidget {
  const ResonanceResultCard({
    super.key,
    required this.session,
    this.onReview,
    this.goal,
    this.showMeter = true,
    this.onResonanceChoice,
  });
  final PracticeSession session;
  final VoidCallback? onReview;
  final VoiceGoal? goal;

  /// The 0–100 reading and bar; off when the meter is hidden in Settings.
  final bool showMeter;

  /// When set, the first-time resonance note is shown above the reading.
  final ValueChanged<bool>? onResonanceChoice;

  @override
  Widget build(BuildContext context) {
    final measuredUs = _duration(session.summary?['experimental_formant_us']);
    final availableUs = measuredUs != null && measuredUs <= session.durationUs
        ? measuredUs
        : null;
    final available = availableUs != null && availableUs > 0;
    final colors = Theme.of(context).colorScheme;
    final rawShift = session.summary?['resonance_shift'];
    final shift = rawShift is num && rawShift.isFinite
        ? rawShift.toDouble()
        : null;
    final measuredBefore =
        session.summary != null &&
        !session.summary!.containsKey('resonance_shift');
    return LabCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeading(
            title: 'Resonance',
            icon: Icons.multiline_chart_rounded,
            accent: colors.secondary,
          ),
          const SizedBox(height: 14),
          if (showMeter) ...[
            if (onResonanceChoice != null) ...[
              ResonanceNotice(onChoice: onResonanceChoice!),
              const SizedBox(height: 12),
            ],
            ResonanceMeter(
              shift: shift,
              goal: goal,
              waiting: measuredBefore
                  ? 'Recorded before the resonance meter existed'
                  : 'Not enough clear vowels for a reading',
            ),
            const SizedBox(height: 16),
          ],
          ResultMetric(
            label: 'Formant estimates available',
            value: available ? (availableUs / 1000000).toStringAsFixed(2) : '—',
            unit: available ? 's' : null,
            accent: colors.secondary,
          ),
          const SizedBox(height: 16),
          Text(
            available
                ? 'Replay to see how your resonance moved over time.'
                : 'No clear vowels were measured in this recording.',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          const Text(
            'The reading is the median over every clear vowel in the session, compared fairly across vowels. It describes how bright or dark the sound was, not your gender.',
          ),
          const SizedBox(height: 16),
          ResultCoverage(
            label: 'Formants available',
            fraction: availableUs == null
                ? null
                : session.durationUs == 0
                ? 0
                : availableUs / session.durationUs,
            color: colors.secondary,
          ),
          const SizedBox(height: 8),
          ResultDetails(
            title: 'About formant estimates',
            children: [
              const Text(
                'Each voiced frame is matched to one of 12 vowel patterns and the formants\' shift from it is measured on a log scale, with F1 counting less (and less still at higher pitch) because pitch affects it most. Frames that fit no vowel are left out, and the session reading is the median. Checked on synthetic voices with known formants and on 1,668 recordings of men, women and children. Noise and a different microphone change readings, so compare sessions recorded the same way.',
              ),
              const SizedBox(height: 12),
              ResultDetailRow(label: 'Analysis engine', value: session.engine),
              const ResultDetailRow(label: 'Formant ceiling', value: '5 kHz'),
              const ResultDetailRow(label: 'Window / hop', value: '50 / 20 ms'),
              const SizedBox(height: 8),
              const Text(
                'Formants are measured only on clear, voice-like frames; silence, noise and clipping are excluded. Readings need at least six frames that fit a vowel.',
              ),
            ],
          ),
          if (onReview != null)
            InlineAction(
              onPressed: onReview,
              icon: Icons.play_circle_outline_rounded,
              label: 'Review resonance',
            ),
        ],
      ),
    );
  }
}

class ResultMetricGrid extends StatelessWidget {
  const ResultMetricGrid({
    super.key,
    required this.children,
    this.maxColumns = 2,
  });
  final List<Widget> children;

  /// Columns when there is room (e.g. 3 keeps a three-way split on one row).
  final int maxColumns;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final columns = scale > 1.5 || constraints.maxWidth < 260
          ? 1
          : maxColumns > 2 && constraints.maxWidth >= 300 && scale <= 1.3
          ? maxColumns
          : 2;
      final width = (constraints.maxWidth - (columns - 1) * 10) / columns;
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final child in children) SizedBox(width: width, child: child),
        ],
      );
    },
  );
}

/// How much pitch moved within the session's speech, whatever its level.
class IntonationResultCard extends StatelessWidget {
  const IntonationResultCard({super.key, required this.session, this.onReview});
  final PracticeSession session;
  final VoidCallback? onReview;

  @override
  Widget build(BuildContext context) {
    final summary = session.summary;
    final stats = IntonationStats.fromJson(summary?['intonation']);
    final measuredBefore =
        summary != null && !summary.containsKey('intonation');
    final accent = FeatureColors.pitch(context);
    final theme = Theme.of(context);
    return LabCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeading(
            title: 'Intonation',
            icon: Icons.show_chart_rounded,
            accent: accent,
          ),
          const SizedBox(height: 6),
          const Text('How much your pitch moved, wherever it sat.'),
          const SizedBox(height: 20),
          if (stats == null)
            InfoNote(
              text: measuredBefore
                  ? 'Recorded before intonation was measured.'
                  : 'Not enough speech for a reading: it needs a few seconds of voice.',
            )
          else ...[
            ResultMetricGrid(
              children: [
                ResultMetric(
                  label: 'Pitch range',
                  value: stats.rangeSemitones.toStringAsFixed(1),
                  unit: 'semitones',
                  accent: accent,
                ),
                ResultMetric(
                  label: 'Movement',
                  value: stats.movement.toStringAsFixed(1),
                  unit: 'semitones/s',
                  accent: accent,
                ),
              ],
            ),
            if (stats.endings > 0) ...[
              const SizedBox(height: 16),
              Text('Phrase endings', style: theme.textTheme.titleSmall),
              const SizedBox(height: 6),
              Text(
                '${stats.rises} rising • ${stats.level} level • ${stats.falls} falling',
              ),
            ],
            const SizedBox(height: 16),
            Text(
              'Measured over ${stats.phrases} ${stats.phrases == 1 ? 'phrase' : 'phrases'} '
              '(${stats.voicedSeconds.toStringAsFixed(0)} s of voice).',
              style: theme.textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: 8),
          const ResultDetails(
            title: 'About intonation',
            children: [
              Text(
                'Range is the spread between your 10th and 90th percentile pitch, in semitones from your own median, so the same melody scores the same at any pitch. Movement is how many semitones your pitch travels per second of speech, on a 100 ms contour, so syllable-scale melody counts and tiny wobbles don\'t. A phrase ends at a pause longer than a quarter of a second; its ending is the pitch change over its last 0.3 s (a semitone or more is rising or falling).',
              ),
              SizedBox(height: 8),
              Text(
                'What you say changes the melody (questions rise, lists fall), so compare sessions that read the same text, such as the built-in passage. More or less movement isn\'t better or worse, and it says nothing about gender.',
              ),
            ],
          ),
          if (onReview != null)
            InlineAction(
              onPressed: onReview,
              icon: Icons.play_circle_outline_rounded,
              label: 'Review pitch',
            ),
        ],
      ),
    );
  }
}

class ResultMetric extends StatelessWidget {
  const ResultMetric({
    super.key,
    required this.label,
    required this.value,
    this.unit,
    this.accent,
  });
  final String label, value;
  final String? unit;
  final Color? accent;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      label:
          '$label, ${value == '—' ? 'Unavailable' : '$value${unit == null ? '' : ' $unit'}'}',
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainer,
            border: Border.all(color: theme.colorScheme.outlineVariant),
            borderRadius: BorderRadius.circular(LabRadius.control),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: theme.textTheme.bodySmall),
                const SizedBox(height: 5),
                Text.rich(
                  TextSpan(
                    text: value,
                    children: [
                      if (unit != null)
                        TextSpan(
                          text: ' $unit',
                          style: theme.textTheme.bodyMedium,
                        ),
                    ],
                  ),
                  style: theme.textTheme.headlineSmall!.copyWith(
                    color: accent ?? theme.colorScheme.onSurface,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ResultCoverage extends StatelessWidget {
  const ResultCoverage({
    super.key,
    required this.label,
    required this.fraction,
    this.color,
  });
  final String label;
  final double? fraction;
  final Color? color;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(label, style: Theme.of(context).textTheme.bodySmall),
          ),
          Text(
            fraction == null
                ? 'Unavailable'
                : '${(fraction! * 100).toStringAsFixed(1)}%',
            style: Theme.of(context).textTheme.labelLarge,
          ),
        ],
      ),
      const SizedBox(height: 7),
      if (fraction != null)
        Semantics(
          label: label,
          value:
              '${(fraction! * 100).toStringAsFixed(1)} percent of the recording',
          child: ExcludeSemantics(
            child: LinearProgressIndicator(
              value: fraction,
              color: color,
              minHeight: 5,
              borderRadius: BorderRadius.circular(5),
            ),
          ),
        ),
    ],
  );
}

class ResultDetails extends StatelessWidget {
  const ResultDetails({super.key, required this.title, required this.children});
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => ExpansionTile(
    key: PageStorageKey('result-details-$title'),
    tilePadding: EdgeInsets.zero,
    childrenPadding: const EdgeInsets.only(bottom: 16),
    title: Text(title, style: Theme.of(context).textTheme.bodyMedium),
    children: [
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ],
  );
}

class ResultDetailRow extends StatelessWidget {
  const ResultDetailRow({super.key, required this.label, required this.value});
  final String label, value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 12,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        Text(value, style: Theme.of(context).textTheme.bodyMedium),
      ],
    ),
  );
}

num? _duration(Object? value) =>
    value is num && value.isFinite && value >= 0 ? value : null;

String _seconds(num? value) =>
    value == null ? 'Unavailable' : '${(value / 1000000).toStringAsFixed(2)} s';

List<int>? _percentages(Object? value) {
  if (value is! List ||
      value.length != 3 ||
      value.any((v) => v is! int || v < 0 || v > 100)) {
    return null;
  }
  final values = value.cast<int>();
  return values.fold(0, (a, b) => a + b) == 100 ? values : null;
}

/// How much voiced time sat below, inside and above the personal target
/// range. When feminizing, "too high" starts above the feminine band
/// (280 Hz) and the time between the range and it gets its own tile; when
/// masculinizing, the same holds for "too low" below the masculine band
/// (85 Hz). Describes frequency only.
class TargetRangeShare extends StatelessWidget {
  const TargetRangeShare({
    super.key,
    required this.session,
    this.goal,
    this.direction,
  });
  final PracticeSession session;
  final RangeValues? goal;
  final VoiceGoal? direction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    final g = goal;
    final feminine = direction == VoiceGoal.feminize,
        masculine = direction == VoiceGoal.masculinize;
    final shares = g == null
        ? null
        : rangeBandShares(
            session.summary,
            g.start,
            g.end,
            lowCut: masculine ? PitchBand.masculine.lower : null,
            highCut: feminine ? PitchBand.feminine.upper : null,
          );
    final heading = Text(
      g == null
          ? 'Time in your range'
          : 'Time in your range (${g.start.toStringAsFixed(0)}–${g.end.toStringAsFixed(0)} Hz)',
      style: theme.textTheme.titleSmall,
    );
    if (g == null || shares == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          heading,
          const SizedBox(height: 8),
          InfoNote(
            text: g == null
                ? 'Set your pitch range in Settings to see how much of the time you were too high or too low.'
                : session.summary?['hz_histogram_1'] == null
                ? 'Available for recordings made after this update.'
                : 'Not enough voiced audio to compare with your range.',
          ),
        ],
      );
    }
    // Low to high, matching [rangeBandShares].
    const names = [
      'Too low',
      'Below range',
      'In range',
      'Above range',
      'Too high',
    ];
    // In range is the target's green, as on the pitch graphs, so it never
    // looks like the masculine blue or feminine pink beside it.
    final tones = [
      colors.onSurfaceVariant,
      PitchBand.masculine.tone(colors),
      PitchBands.target(colors),
      PitchBand.feminine.tone(colors),
      colors.error,
    ];
    ResultMetric tile(int i) => ResultMetric(
      key: ValueKey('target-share-$i'),
      label: names[i],
      value: '${shares[i]}',
      unit: '%',
      accent: i == 0 ? null : tones[i],
    );
    // In range (with the band beside it) on top; too low and too high below.
    final top = [if (masculine) 1, 2, if (feminine) 3];
    final shown = [...top, 0, 4];
    return Semantics(
      container: true,
      label: 'Time compared with your pitch range',
      value: [
        for (final i in shown) '${names[i]}: ${shares[i]} percent',
      ].join(', '),
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heading,
            const SizedBox(height: 10),
            if (top.length == 1)
              tile(top.single)
            else
              ResultMetricGrid(children: [for (final i in top) tile(i)]),
            const SizedBox(height: 10),
            ResultMetricGrid(children: [tile(0), tile(4)]),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(LabRadius.control),
              child: SizedBox(
                height: 8,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < 5; i++)
                      if (shares[i] > 0)
                        Expanded(
                          flex: shares[i],
                          child: ColoredBox(
                            color: tones[i].withValues(alpha: i == 0 ? .45 : 1),
                          ),
                        ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              [
                'Share of voiced time, to the nearest hertz.',
                if (feminine)
                  'Too high starts above the feminine band, at ${PitchBand.feminine.upper.toStringAsFixed(0)} Hz.',
                if (masculine)
                  'Too low starts below the masculine band, at ${PitchBand.masculine.lower.toStringAsFixed(0)} Hz.',
                'Silence and uncertain pitch are excluded.',
              ].join(' '),
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
