import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/analysis_widgets.dart';
import '../../app/design_tokens.dart';
import '../../core/models/voice_preferences.dart';
import '../practice_sessions/practice_log.dart';
import '../practice_sessions/session_graphs.dart' show sessionTime;
import '../practice_sessions/session_repository.dart';
import '../routine/daily_routine.dart';
import 'home_tool_tile.dart';
import 'streak.dart';
import 'streak_button.dart';
import 'tool_grid.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.onAnalyse,
    required this.onVowels,
    this.onPitchMatch,
    this.onSession,
    this.onHistory,
    this.repository,
    this.revision = 0,
    this.goals = const [],
    this.onReading,
    this.onRecent,
    this.onSpectrogram,
    this.onReferences,
    this.now,
    this.loadPracticeLog,
    this.onRoutine,
    this.routineLog,
  });

  /// Opens the guided daily routine.
  final VoidCallback? onRoutine;

  /// Days the routine was finished; defaults to [RoutineLog].
  final RoutineLog? routineLog;
  final VoidCallback onAnalyse, onVowels;
  final VoidCallback? onPitchMatch, onSession, onHistory, onReading;
  final VoidCallback? onSpectrogram;

  /// Opens the private vowel reference recordings.
  final VoidCallback? onReferences;
  final SessionRepository? repository;
  final int revision;
  final List<PracticeGoal> goals;
  final ValueChanged<SessionEntry>? onRecent;

  /// Clock override for tests and previews.
  final DateTime Function()? now;

  /// Practice log (saved and unsaved recordings); defaults to [PracticeLog].
  final Future<List<PracticeRecord>> Function()? loadPracticeLog;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

String _relativeDay(DateTime when, DateTime now) {
  final a = DateTime(when.year, when.month, when.day);
  final b = DateTime(now.year, now.month, now.day);
  final days = b.difference(a).inDays;
  if (days <= 0) return 'today';
  if (days == 1) return 'yesterday';
  if (days < 7) return '$days days ago';
  if (days < 14) return 'last week';
  return '${days ~/ 7} weeks ago';
}

class _HomeScreenState extends State<HomeScreen> {
  SessionEntry? recent;

  /// Every known practice recording: saved sessions plus the log, de-duplicated.
  List<PracticeRecord> practiced = const [];
  bool loading = true, failed = false, routineDone = false;
  DateTime get now => (widget.now ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revision != widget.revision) refresh();
  }

  Future<List<PracticeRecord>> _log() async {
    try {
      return await (widget.loadPracticeLog ?? PracticeLog().load)();
    } catch (_) {
      return const [];
    }
  }

  Future<void> refresh() async {
    final logged = await _log();
    final done = await (widget.routineLog ?? RoutineLog()).doneOn(now);
    if (mounted && done != routineDone) setState(() => routineDone = done);
    try {
      final repo = widget.repository ?? await SessionRepository.local();
      final list = await repo.list();
      final byId = {
        for (final e in logged) e.id: e,
        // Imported files aren't practice done in the app: no streak credit.
        for (final e in list)
          if (e.session != null && !e.session!.imported)
            e.id: PracticeRecord(
              e.id,
              e.session!.created,
              e.session!.durationUs,
            ),
      };
      if (mounted) {
        setState(() {
          practiced = byId.values.toList();
          recent = list
              .where((e) => e.saved && e.session?.summary != null)
              .firstOrNull;
          loading = false;
          failed = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          practiced = logged;
          loading = false;
          failed = logged.isEmpty;
        });
      }
    }
  }

  String get greeting {
    final h = now.hour;
    return h < 5
        ? 'Hello, night owl'
        : h < 12
        ? 'Good morning'
        : h < 18
        ? 'Good afternoon'
        : 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    final last = practiced.isEmpty
        ? null
        : practiced
              .map((e) => e.created)
              .reduce((a, b) => a.isAfter(b) ? a : b);
    return SingleChildScrollView(
      key: const PageStorageKey('home'),
      padding: LabSpace.page,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: LabSpace.sm),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            greeting,
                            key: const ValueKey('home-greeting'),
                            style: theme.textTheme.headlineLarge,
                          ),
                        ),
                        const SizedBox(height: LabSpace.xs),
                        Text(
                          last == null
                              ? 'A few minutes a day goes a long way.'
                              : 'Your last session was ${_relativeDay(last.toLocal(), now)}.',
                          style: theme.textTheme.bodyLarge!.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: LabSpace.sm),
                  StreakButton(stats: StreakStats.from(practiced, now)),
                ],
              ),
              const SizedBox(height: LabSpace.xl),
              HomeToolTile(
                title: 'Start a practice session',
                description:
                    'Speak or read with live pitch, then listen back to how it went.',
                icon: Icons.mic_rounded,
                accent: colors.primary,
                onPressed: widget.onSession,
                prominent: true,
              ),
              if (widget.onRoutine != null) ...[
                const SizedBox(height: LabSpace.md),
                HomeToolTile(
                  title: routineDone
                      ? 'Daily routine • done today'
                      : 'Daily routine',
                  description:
                      'About 8 minutes: warm-up, pitch glides, resonance and a recorded reading',
                  icon: routineDone
                      ? Icons.task_alt_rounded
                      : Icons.self_improvement_rounded,
                  accent: FeatureColors.growth(context),
                  onPressed: widget.onRoutine,
                ),
              ],
              const SizedBox(height: LabSpace.lg),
              _WeekCard(
                sessions: practiced,
                now: now,
                loading: loading,
                failed: failed,
                onRetry: refresh,
                onHistory: widget.onHistory,
              ),
              const SizedBox(height: LabSpace.xl),
              const SectionLabel('Tools'),
              ToolGrid(
                tiles: [
                  (
                    'Live analysis',
                    'See your pitch and resonance as you speak',
                    Icons.multiline_chart_rounded,
                    FeatureColors.pitch(context),
                    widget.onAnalyse,
                  ),
                  (
                    'Pitch match',
                    'Hear a note, then sing it back',
                    Icons.music_note_rounded,
                    FeatureColors.match(context),
                    widget.onPitchMatch,
                  ),
                  (
                    'Guided vowels',
                    'Explore resonance on held vowels',
                    Icons.waves_rounded,
                    FeatureColors.resonance(context),
                    widget.onVowels,
                  ),
                  (
                    'Reading practice',
                    'Read a passage aloud and play it back',
                    Icons.menu_book_outlined,
                    FeatureColors.growth(context),
                    widget.onReading,
                  ),
                  (
                    'Spectrogram',
                    'Your sound across frequencies',
                    Icons.graphic_eq_rounded,
                    FeatureColors.spectrum(context),
                    widget.onSpectrogram,
                  ),
                  (
                    'Reference recordings',
                    'Keep private recordings of your vowels',
                    Icons.folder_outlined,
                    FeatureColors.resonance(context),
                    widget.onReferences,
                  ),
                ],
              ),
              const SizedBox(height: LabSpace.xl),
              recentSession(context),
              const SizedBox(height: LabSpace.xl),
              Text(
                'Everything stays on this device. The microphone only turns on when you press Start.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget recentSession(BuildContext context) {
    final theme = Theme.of(context);
    if (loading || failed || recent == null) {
      return const SizedBox.shrink();
    }
    final s = recent!.session!;
    final mean = s.summary!['mean_hz'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel('Last session'),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.name, style: theme.textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(
                  '${_relativeDay(s.created.toLocal(), now)} · ${sessionTime(s.durationUs)}',
                  style: theme.textTheme.bodySmall,
                ),
                if (mean is num) ...[
                  const SizedBox(height: LabSpace.sm),
                  Text(
                    'Mean voiced pitch: ${mean.toStringAsFixed(1)} Hz',
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
                const SizedBox(height: LabSpace.md),
                OutlinedButton.icon(
                  onPressed: widget.onRecent == null
                      ? null
                      : () => widget.onRecent!(recent!),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('Review recent session'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Practice minutes for the last seven days, counting every recording.
class _WeekCard extends StatelessWidget {
  const _WeekCard({
    required this.sessions,
    required this.now,
    required this.loading,
    required this.failed,
    required this.onRetry,
    this.onHistory,
  });
  final List<PracticeRecord> sessions;
  final DateTime now;
  final bool loading, failed;
  final VoidCallback onRetry;
  final VoidCallback? onHistory;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    final today = DateTime(now.year, now.month, now.day);
    final days = [
      for (var i = 6; i >= 0; i--) today.subtract(Duration(days: i)),
    ];
    final minutes = List<double>.filled(7, 0);
    final practiced = <DateTime>{};
    for (final e in sessions) {
      final c = e.created.toLocal();
      final day = DateTime(c.year, c.month, c.day);
      practiced.add(day);
      final index = days.indexOf(day);
      if (index >= 0) minutes[index] += e.durationUs / 6e7;
    }
    final total = minutes.fold<double>(0, (a, b) => a + b);
    final peak = math.max(1.0, minutes.reduce(math.max));
    const letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: LabSpace.sm,
              children: [
                Text('This week', style: theme.textTheme.titleMedium),
                if (onHistory != null)
                  TextButton(
                    onPressed: onHistory,
                    child: const Text('Progress & history'),
                  ),
              ],
            ),
            if (loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: LabSpace.lg),
                child: Text('Checking local session history…'),
              )
            else if (failed) ...[
              const Text('Local history could not be read.'),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: onRetry,
                  child: const Text('Retry'),
                ),
              ),
            ] else ...[
              Text(
                sessions.isEmpty
                    ? 'No practice yet. Every recording (saved or not) and every daily routine counts toward your streak.'
                    : '${total.round()} min practised',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: LabSpace.md),
              Semantics(
                label: 'Practice minutes for the last seven days',
                value: [
                  for (var i = 0; i < 7; i++)
                    '${letters[days[i].weekday - 1]} ${minutes[i].round()} minutes',
                ].join(', '),
                child: ExcludeSemantics(
                  child: SizedBox(
                    height: 64,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (var i = 0; i < 7; i++)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  Container(
                                    height: minutes[i] == 0
                                        ? 4
                                        : 6 + 34 * minutes[i] / peak,
                                    decoration: BoxDecoration(
                                      color: minutes[i] == 0
                                          ? colors.surfaceContainerHighest
                                          : colors.primary.withValues(
                                              alpha: i == 6 ? 1 : .55,
                                            ),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    letters[days[i].weekday - 1],
                                    style: theme.textTheme.labelSmall!.copyWith(
                                      color: i == 6
                                          ? colors.onSurface
                                          : colors.onSurfaceVariant,
                                      fontWeight: i == 6
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
