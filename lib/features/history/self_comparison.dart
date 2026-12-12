import 'package:material_ui/material_ui.dart';

import '../../app/analysis_widgets.dart';
import '../../app/design_tokens.dart';
import '../../core/models/resonance.dart';
import '../live_analysis/intonation.dart';
import '../practice_sessions/session_models.dart';
import '../practice_sessions/session_repository.dart';
import '../practice_sessions/session_setup.dart';
import 'progress_chart.dart' show ProgressPoint;

/// The values a comparison shows for one session, or the typical (median)
/// values of a few sessions. Any of them can be missing.
class VoiceValues {
  const VoiceValues({
    this.median,
    this.range,
    this.movement,
    this.resonance,
    this.inRange,
  });

  /// Median voiced pitch in Hz.
  final double? median;

  /// Intonation: pitch range in semitones and movement in semitones/s.
  final double? range, movement;

  /// Resonance on the 0–100 darker → brighter scale (current meter only).
  final double? resonance;

  /// Percent of voiced time inside the target range.
  final double? inRange;

  factory VoiceValues.of(PracticeSession s, {RangeValues? goal}) {
    final summary = s.summary;
    final median = summary?['median_hz'];
    final intonation = IntonationStats.fromJson(summary?['intonation']);
    final shift = ProgressPoint.resonanceOf(summary);
    final shares = goal == null
        ? null
        : targetRangeShares(summary, goal.start, goal.end);
    return VoiceValues(
      median: median is num && median.isFinite ? median.toDouble() : null,
      range: intonation?.rangeSemitones,
      movement: intonation?.movement,
      resonance: shift == null ? null : Resonance.score(shift),
      inRange: shares?[1].toDouble(),
    );
  }

  /// Each value's median across [all], ignoring sessions without it.
  factory VoiceValues.typical(List<VoiceValues> all) {
    double? mid(Iterable<double?> values) {
      final v = [for (final x in values) ?x]..sort();
      if (v.isEmpty) return null;
      final n = v.length;
      return n.isOdd ? v[n ~/ 2] : (v[n ~/ 2 - 1] + v[n ~/ 2]) / 2;
    }

    return VoiceValues(
      median: mid(all.map((v) => v.median)),
      range: mid(all.map((v) => v.range)),
      movement: mid(all.map((v) => v.movement)),
      resonance: mid(all.map((v) => v.resonance)),
      inRange: mid(all.map((v) => v.inRange)),
    );
  }
}

/// One line of a comparison: what it is, then, now and the change.
class ComparisonRow {
  const ComparisonRow(this.label, this.then, this.now, this.change);
  final String label, then, now, change;
}

/// Then → now for every value both sides have something for. Changes are
/// described (higher, brighter…), never judged.
List<ComparisonRow> comparisonRows(
  VoiceValues then,
  VoiceValues now, {
  bool resonance = true,
  bool target = false,
}) {
  ComparisonRow row(
    String label,
    double? a,
    double? b,
    String Function(double) show,
    String unit,
    int decimals,
    (String, String)? words,
  ) {
    String change() {
      if (a == null || b == null) return '—';
      final d = b - a;
      final rounded = double.parse(d.abs().toStringAsFixed(decimals));
      if (rounded == 0) return 'About the same';
      final sign = d > 0 ? '+' : '−';
      final word = words == null ? '' : ' (${d > 0 ? words.$1 : words.$2})';
      return '$sign${rounded.toStringAsFixed(decimals)}$unit$word';
    }

    return ComparisonRow(
      label,
      a == null ? '—' : show(a),
      b == null ? '—' : show(b),
      change(),
    );
  }

  return [
    row(
      'Median pitch',
      then.median,
      now.median,
      (v) => '${v.toStringAsFixed(0)} Hz',
      ' Hz',
      0,
      ('higher', 'lower'),
    ),
    if (target)
      row(
        'Time in your range',
        then.inRange,
        now.inRange,
        (v) => '${v.toStringAsFixed(0)}%',
        ' points',
        0,
        null,
      ),
    row(
      'Pitch range',
      then.range,
      now.range,
      (v) => '${v.toStringAsFixed(1)} st',
      ' st',
      1,
      ('wider', 'narrower'),
    ),
    row(
      'Pitch movement',
      then.movement,
      now.movement,
      (v) => '${v.toStringAsFixed(1)} st/s',
      ' st/s',
      1,
      ('more', 'less'),
    ),
    if (resonance)
      row(
        'Resonance',
        then.resonance,
        now.resonance,
        (v) => '${v.toStringAsFixed(0)} / 100',
        '',
        0,
        ('brighter', 'darker'),
      ),
  ];
}

/// Saved, analysed sessions recorded in the app (imported files may be old
/// recordings, so their dates say nothing about progress), oldest first.
List<SessionEntry> comparableSessions(List<SessionEntry> entries) => [
  for (final e in entries)
    if (e.saved && e.session?.summary != null && !e.session!.imported) e,
]..sort((a, b) => a.session!.created.compareTo(b.session!.created));

/// Your start compared with now: the first week against the last seven days
/// once two weeks of sessions exist, otherwise the first session against
/// the latest.
class StartComparison {
  StartComparison._(this.first, this.last, this.thenLabel, this.nowLabel);
  final List<SessionEntry> first, last;
  final String thenLabel, nowLabel;
  static const week = Duration(days: 7);

  /// Null with fewer than two comparable sessions.
  static StartComparison? of(List<SessionEntry> entries) {
    final list = comparableSessions(entries);
    if (list.length < 2) return null;
    final start = list.first.session!.created, end = list.last.session!.created;
    if (end.difference(start) < week * 2) {
      return StartComparison._(
        [list.first],
        [list.last],
        'First session',
        'Latest session',
      );
    }
    final first = [
      for (final e in list)
        if (e.session!.created.difference(start) < week) e,
    ];
    final last = [
      for (final e in list)
        if (end.difference(e.session!.created) < week) e,
    ];
    return StartComparison._(
      first,
      last,
      _count('First week', first.length),
      _count('Last 7 days', last.length),
    );
  }

  static String _count(String label, int n) =>
      '$label (${n == 1 ? '1 session' : '$n sessions'})';

  VoiceValues values(List<SessionEntry> part, RangeValues? goal) =>
      VoiceValues.typical([
        for (final e in part) VoiceValues.of(e.session!, goal: goal),
      ]);
}

/// History's "compared with your start" card.
class StartComparisonCard extends StatelessWidget {
  const StartComparisonCard({
    super.key,
    required this.comparison,
    this.goal,
    this.showResonance = true,
    this.onListen,
  });
  final StartComparison comparison;
  final RangeValues? goal;
  final bool showResonance;
  final VoidCallback? onListen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rows = comparisonRows(
      comparison.values(comparison.first, goal),
      comparison.values(comparison.last, goal),
      resonance: showResonance,
      target: goal != null,
    );
    return LabCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeading(
            title: 'Compared with your start',
            icon: Icons.compare_arrows_rounded,
            accent: FeatureColors.growth(context),
          ),
          const SizedBox(height: LabSpace.sm),
          Text(
            'Then: ${comparison.thenLabel.toLowerCase()} • Now: ${comparison.nowLabel.toLowerCase()}',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: LabSpace.md),
          SetupNote(
            then: [for (final e in comparison.first) e.session!],
            now: [for (final e in comparison.last) e.session!],
          ),
          ComparisonTable(rows: rows),
          const SizedBox(height: LabSpace.md),
          Text(
            'This describes how your voice has changed, not whether it is right. Sessions recorded the same way, reading the same text, compare best.',
            style: theme.textTheme.bodySmall,
          ),
          if (onListen != null) ...[
            const SizedBox(height: LabSpace.md),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: onListen,
                icon: const Icon(Icons.headphones_rounded),
                label: const Text('Listen side by side'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Points out sessions that were recorded differently, which can explain
/// part of a change. Shows nothing when there's nothing to say.
class SetupNote extends StatelessWidget {
  const SetupNote({
    super.key,
    required this.then,
    required this.now,
    this.explainUnknown = false,
  });
  final List<PracticeSession> then, now;

  /// Also say when older sessions can't be checked.
  final bool explainUnknown;

  @override
  Widget build(BuildContext context) {
    final a = [for (final s in then) s.setup],
        b = [for (final s in now) s.setup];
    final notes = setupDifferences(a, b);
    final text = notes.isNotEmpty
        ? 'Recorded differently. ${notes.join(' ')} Part of the difference may come from that rather than from your voice.'
        : explainUnknown && setupUnknown([...a, ...b])
        ? 'Sessions from before version 1.2.5 don’t record which microphone or text was used, so this can’t be checked for them.'
        : null;
    if (text == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: LabSpace.md),
      child: InfoNote(
        text: text,
        icon: notes.isNotEmpty
            ? Icons.warning_amber_rounded
            : Icons.info_outline_rounded,
        color: notes.isNotEmpty
            ? Theme.of(context).colorScheme.onSurface
            : null,
      ),
    );
  }
}

/// Each value then and now, with the change beside its name; two lines
/// per row, so it reads the same at any width or text size.
class ComparisonTable extends StatelessWidget {
  const ComparisonTable({super.key, required this.rows});
  final List<ComparisonRow> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final figures = theme.textTheme.bodySmall!.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const Divider(height: LabSpace.lg),
          Semantics(
            label:
                '${rows[i].label}: ${rows[i].then} then, ${rows[i].now} now, ${rows[i].change}',
            excludeSemantics: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: LabSpace.md,
                  children: [
                    Text(rows[i].label, style: theme.textTheme.bodyMedium),
                    Text(
                      rows[i].change,
                      style: theme.textTheme.bodyMedium!.copyWith(
                        color: rows[i].change == '—'
                            ? scheme.onSurfaceVariant
                            : scheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: rows[i].then),
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Icon(
                            Icons.arrow_forward_rounded,
                            size: 14,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      TextSpan(text: rows[i].now),
                    ],
                  ),
                  style: figures,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
