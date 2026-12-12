import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/analysis_widgets.dart';
import '../../app/design_tokens.dart';
import '../practice_sessions/practice_log.dart';
import '../practice_sessions/session_graphs.dart' show monthLabel;
import '../practice_sessions/session_repository.dart';
import 'self_comparison.dart';

/// One calendar month of practice.
class MonthSummary {
  MonthSummary._(this.month, this.days, this.practiceUs, this.sessions);

  /// The month's first day, in local time.
  final DateTime month;

  /// Days practised: in the practice log (including days you only spoke into
  /// the microphone) or with a saved session.
  final int days;

  /// Practice time: the practice log's (recordings saved or not, and
  /// routines), or the saved sessions' total where that's more, since the
  /// log keeps only the last [PracticeLog.keepDays] days.
  final int practiceUs;

  /// Saved, analysed sessions recorded in the app that month, oldest first.
  final List<SessionEntry> sessions;

  /// The month's typical values (the median of its sessions').
  VoiceValues values(RangeValues? goal) => VoiceValues.typical([
    for (final e in sessions) VoiceValues.of(e.session!, goal: goal),
  ]);

  /// Every month with any practice, newest first.
  static List<MonthSummary> build(
    List<SessionEntry> entries,
    List<PracticeRecord> log,
  ) {
    DateTime monthOf(DateTime t) {
      final l = t.toLocal();
      return DateTime(l.year, l.month);
    }

    final days = <DateTime, Set<String>>{};
    final logUs = <DateTime, int>{}, savedUs = <DateTime, int>{};
    final sessions = <DateTime, List<SessionEntry>>{};
    for (final r in log) {
      final m = monthOf(r.created);
      (days[m] ??= {}).add(PracticeLog.dayKey(r.created));
      logUs[m] = (logUs[m] ?? 0) + r.durationUs;
    }
    for (final e in comparableSessions(entries)) {
      final s = e.session!, m = monthOf(s.created);
      (days[m] ??= {}).add(PracticeLog.dayKey(s.created));
      savedUs[m] = (savedUs[m] ?? 0) + s.durationUs;
      (sessions[m] ??= []).add(e);
    }
    final months = days.keys.toList()..sort((a, b) => b.compareTo(a));
    return [
      for (final m in months)
        MonthSummary._(
          m,
          days[m]!.length,
          math.max(logUs[m] ?? 0, savedUs[m] ?? 0),
          sessions[m] ?? const [],
        ),
    ];
  }
}

/// "45 min", "3 h 10 min"; null for no time at all.
String? practiceLength(int us) {
  if (us <= 0) return null;
  final minutes = (us / 60e6).round();
  if (minutes < 1) return 'under a minute';
  if (minutes < 60) return '$minutes min';
  final h = minutes ~/ 60, m = minutes % 60;
  return m == 0 ? '$h h' : '$h h $m min';
}

String _count(int n, String one) => n == 1 ? '1 $one' : '$n ${one}s';

/// History's "Month by month" card: practice and typical values per month,
/// each comparable with the month before it that has sessions.
class MonthlySummaryCard extends StatefulWidget {
  const MonthlySummaryCard({
    super.key,
    required this.months,
    this.goal,
    this.showResonance = true,
    this.now,
  });

  /// Newest first, as [MonthSummary.build] gives them.
  final List<MonthSummary> months;
  final RangeValues? goal;
  final bool showResonance;

  /// For tests; marks the current month "so far".
  final DateTime? now;

  /// How many months show before Show all months.
  static const first = 3;

  @override
  State<MonthlySummaryCard> createState() => _MonthlySummaryCardState();
}

class _MonthlySummaryCardState extends State<MonthlySummaryCard> {
  bool all = false;

  /// The month whose comparison is open.
  DateTime? open;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final months = widget.months;
    final now = (widget.now ?? DateTime.now()).toLocal();
    final shown = all ? months : months.take(MonthlySummaryCard.first);
    return LabCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeading(
            title: 'Month by month',
            icon: Icons.calendar_month_rounded,
            accent: FeatureColors.growth(context),
          ),
          const SizedBox(height: LabSpace.xs),
          for (final (i, m) in shown.indexed) ...[
            if (i > 0) const Divider(height: 1),
            _month(context, m, now),
          ],
          if (months.length > MonthlySummaryCard.first) ...[
            const SizedBox(height: LabSpace.xs),
            InlineAction(
              onPressed: () => setState(() {
                all = !all;
                if (!all &&
                    !months
                        .take(MonthlySummaryCard.first)
                        .any((m) => m.month == open)) {
                  open = null;
                }
              }),
              icon: all ? Icons.unfold_less_rounded : Icons.unfold_more_rounded,
              label: all
                  ? 'Show fewer months'
                  : 'Show all months (${months.length})',
            ),
          ],
          const SizedBox(height: LabSpace.xs),
          Text(
            'Practice time counts every recording and routine, saved or not. Pitch and resonance come from saved sessions.',
            style: theme.textTheme.bodySmall!.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _month(BuildContext context, MonthSummary m, DateTime now) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final goal = widget.goal;
    final current = m.month.year == now.year && m.month.month == now.month;
    final index = widget.months.indexOf(m);
    final before = widget.months
        .skip(index + 1)
        .where((p) => p.sessions.isNotEmpty)
        .firstOrNull;
    final comparable = m.sessions.isNotEmpty && before != null;
    final expanded = comparable && open == m.month;
    final values = m.sessions.isEmpty ? null : m.values(goal);
    final practice = [
      _count(m.days, 'day'),
      ?practiceLength(m.practiceUs),
      if (m.sessions.isNotEmpty) _count(m.sessions.length, 'session'),
    ].join(' · ');
    final voice = values == null
        ? null
        : [
            if (values.median case final hz?) 'Median ${hz.round()} Hz',
            if (goal != null && values.inRange != null)
              '${values.inRange!.round()}% in your range',
          ].join(' · ');
    final title = '${monthLabel(m.month)}${current ? ' (so far)' : ''}';
    final summary = Padding(
      padding: const EdgeInsets.symmetric(vertical: LabSpace.md),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                const SizedBox(height: 2),
                Text(practice, style: theme.textTheme.bodySmall),
                if (voice != null && voice.isNotEmpty)
                  Text(
                    voice,
                    style: theme.textTheme.bodySmall!.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
              ],
            ),
          ),
          if (comparable)
            Icon(
              expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
              color: scheme.onSurfaceVariant,
            ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (comparable)
          Semantics(
            button: true,
            expanded: expanded,
            hint: expanded ? null : 'Compare with ${monthLabel(before.month)}',
            child: InkWell(
              borderRadius: BorderRadius.circular(LabRadius.control),
              onTap: () => setState(() => open = expanded ? null : m.month),
              child: summary,
            ),
          )
        else
          summary,
        if (expanded) ...[
          Text(
            'Compared with ${monthLabel(before.month)}',
            style: theme.textTheme.labelLarge,
          ),
          const SizedBox(height: LabSpace.sm),
          SetupNote(
            then: [for (final e in before.sessions) e.session!],
            now: [for (final e in m.sessions) e.session!],
          ),
          ComparisonTable(
            rows: comparisonRows(
              before.values(goal),
              values!,
              resonance: widget.showResonance,
              target: goal != null,
            ),
          ),
          const SizedBox(height: LabSpace.md),
        ],
      ],
    );
  }
}
