import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import '../../app/analysis_widgets.dart';
import '../../app/design_tokens.dart';
import '../../core/models/voice_preferences.dart';
import '../../core/platform/app_updates.dart';
import '../history/compare_screen.dart';
import '../history/listen_back.dart';
import '../history/self_comparison.dart' show comparableSessions;
import '../practice_sessions/practice_log.dart';
import '../practice_sessions/session_repository.dart';
import '../routine/daily_routine.dart';
import 'home_tool_tile.dart';
import 'streak.dart';
import 'streak_button.dart';
import 'tool_grid.dart';
import 'update_choice_card.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.onAnalyse,
    required this.onVowels,
    this.onPitchMatch,
    this.onMelody,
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
    this.routineSettings,
    this.listenBackLog,
    this.goal,
    this.showResonance = true,
    this.comparePlayer,
    this.onWebsite,
    this.updates,
  });

  /// Asks whether to look for updates (Mac and Windows); null elsewhere.
  final AppUpdates? updates;

  /// Goes back to the website, in a browser without the side rail.
  final VoidCallback? onWebsite;

  /// The routine's length and steps, and whether to suggest listening back.
  final RoutineSettingsStore? routineSettings;

  /// The week the listen-back suggestion was last answered.
  final ListenBackLog? listenBackLog;

  /// For Listen side by side.
  final RangeValues? goal;
  final bool showResonance;
  final ComparePlayerFactory? comparePlayer;

  /// Opens the guided daily routine.
  final VoidCallback? onRoutine;

  /// Days the routine was finished; defaults to [RoutineLog].
  final RoutineLog? routineLog;
  final VoidCallback onAnalyse, onVowels;
  final VoidCallback? onPitchMatch, onMelody, onSession, onHistory, onReading;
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

/// How long a session lasted, in words ("40 s", "8 min"): next to a day,
/// "07:40" would read as a time of day.
String _length(int us) {
  final seconds = (us / 1000000).round();
  return seconds < 60 ? '$seconds s' : '${(seconds / 60).round()} min';
}

class _HomeScreenState extends State<HomeScreen> {
  SessionEntry? recent;

  /// Every known practice recording: saved sessions plus the log, de-duplicated.
  List<PracticeRecord> practiced = const [];
  bool loading = true, failed = false, routineDone = false;
  RoutineSettings routine = const RoutineSettings();

  /// The routine tile waits for the settings, so it never flashes up when
  /// the routine is off.
  bool routineLoaded = false;

  /// This week's listen-back suggestion, if there is one to make.
  ListenBack? listenBack;
  List<SessionEntry> sessions = const [];
  SessionRepository? repo;
  DateTime get now => (widget.now ?? DateTime.now)();
  ListenBackLog get listenBackLog => widget.listenBackLog ?? ListenBackLog();

  @override
  void initState() {
    super.initState();
    RoutineSettingsStore.saved.addListener(refresh);
    // A day counts as soon as the microphone hears you, in any tool.
    PracticeLog.recorded.addListener(refresh);
    refresh();
  }

  @override
  void dispose() {
    RoutineSettingsStore.saved.removeListener(refresh);
    PracticeLog.recorded.removeListener(refresh);
    super.dispose();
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
    final settings = await (widget.routineSettings ?? RoutineSettingsStore())
        .load();
    if (mounted) {
      setState(() {
        routineDone = done;
        routine = settings;
        routineLoaded = true;
      });
    }
    try {
      final repo = this.repo ??=
          widget.repository ?? await SessionRepository.local();
      final list = await repo.list();
      final suggestion =
          settings.listenBack && !await listenBackLog.answered(now)
          ? ListenBack.find(list, now)
          : null;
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
          sessions = list;
          listenBack = suggestion;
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
              if (widget.onRoutine != null &&
                  routineLoaded &&
                  routine.enabled) ...[
                const SizedBox(height: LabSpace.md),
                // Framed like the tools, so it reads as a button rather than
                // loose text between the cards.
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: HomeToolTile(
                    title: routineDone
                        ? 'Daily routine • done today'
                        : 'Daily routine',
                    description: routine.description,
                    icon: routineDone
                        ? Icons.task_alt_rounded
                        : Icons.self_improvement_rounded,
                    accent: FeatureColors.growth(context),
                    onPressed: widget.onRoutine,
                  ),
                ),
              ],
              if (widget.updates case final updates?)
                ListenableBuilder(
                  listenable: updates,
                  builder: (context, _) => updates.undecided
                      ? Padding(
                          padding: const EdgeInsets.only(top: LabSpace.md),
                          child: UpdateChoiceCard(
                            onChoice: (v) => unawaited(updates.setAutomatic(v)),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              if (listenBack case final pair?) ...[
                const SizedBox(height: LabSpace.md),
                _ListenBackCard(
                  pair: pair,
                  now: now,
                  onListen: () => openListenBack(pair),
                  onLater: answerListenBack,
                ),
              ],
              const SizedBox(height: LabSpace.lg),
              LayoutBuilder(
                builder: (context, constraints) {
                  final week = _WeekCard(
                    sessions: practiced,
                    now: now,
                    loading: loading,
                    failed: failed,
                    onRetry: refresh,
                    onHistory: widget.onHistory,
                  );
                  final last = recentSession(context);
                  // Wide windows pair the week with the last session instead
                  // of leaving both cards half empty.
                  if (last == null || !_wide(context, constraints.maxWidth)) {
                    return week;
                  }
                  return IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          flex: 3,
                          child: _WeekCard(
                            sessions: practiced,
                            now: now,
                            loading: loading,
                            failed: failed,
                            onRetry: refresh,
                            onHistory: widget.onHistory,
                            fill: true,
                          ),
                        ),
                        const SizedBox(width: LabSpace.lg),
                        Expanded(flex: 2, child: last),
                      ],
                    ),
                  );
                },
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
                    'Melody',
                    'Follow a moving pitch line with your voice',
                    Icons.show_chart_rounded,
                    FeatureColors.match(context),
                    widget.onMelody,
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
              LayoutBuilder(
                builder: (context, constraints) {
                  final last = recentSession(context);
                  return last == null || _wide(context, constraints.maxWidth)
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsets.only(top: LabSpace.lg),
                          child: last,
                        );
                },
              ),
              const SizedBox(height: LabSpace.xl),
              Text(
                'Everything stays on this device. The microphone only turns on when you press Start.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
              if (widget.onWebsite case final back?) ...[
                const SizedBox(height: LabSpace.sm),
                Center(
                  child: TextButton.icon(
                    style: inlineActionStyle(),
                    onPressed: back,
                    icon: const Icon(Icons.arrow_back_rounded, size: 18),
                    label: const Text('Back to website'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Hides the suggestion for the rest of the week.
  void answerListenBack() {
    setState(() => listenBack = null);
    unawaited(listenBackLog.markAnswered(now));
  }

  void openListenBack(ListenBack pair) {
    final repo = this.repo;
    if (repo == null) return;
    answerListenBack();
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => CompareScreen(
            sessions: comparableSessions(sessions),
            directoryOf: (e) => repo.directory(e.id, saved: true).path,
            initialFirst: pair.earlier.id,
            initialSecond: pair.recent.id,
            goal: widget.goal,
            showResonance: widget.showResonance,
            playerFactory: widget.comparePlayer,
          ),
        ),
      ),
    );
  }

  /// Room to put the week and the last session side by side.
  static bool _wide(BuildContext context, double width) =>
      width >= 720 && MediaQuery.textScalerOf(context).scale(1) <= 1.3;

  /// The last saved session, or null while there is none to show.
  Widget? recentSession(BuildContext context) {
    final theme = Theme.of(context);
    if (loading || failed || recent == null) return null;
    final s = recent!.session!;
    // The median, like History; sessions analysed before it had a median
    // show their average.
    final median = s.summary!['median_hz'], mean = s.summary!['mean_hz'];
    final pitch = median is num
        ? 'Median pitch: ${median.round()} Hz'
        : mean is num
        ? 'Average pitch: ${mean.round()} Hz'
        : null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    'Last session',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                const SizedBox(height: LabSpace.xs),
                Text(
                  s.name,
                  style: theme.textTheme.bodyMedium!.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  '${_relativeDay(s.created.toLocal(), now)} · ${_length(s.durationUs)}',
                  style: theme.textTheme.bodySmall,
                ),
                if (pitch != null) ...[
                  const SizedBox(height: LabSpace.xs),
                  Text(pitch, style: theme.textTheme.bodyMedium),
                ],
              ],
            ),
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
    );
  }
}

/// Once a week: hear a recent session next to one from a month earlier.
class _ListenBackCard extends StatelessWidget {
  const _ListenBackCard({
    required this.pair,
    required this.now,
    required this.onListen,
    required this.onLater,
  });
  final ListenBack pair;
  final DateTime now;
  final VoidCallback onListen, onLater;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final recent = pair.recent.session!, earlier = pair.earlier.session!;
    final weeks = pair.weeksApart;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.hearing_rounded,
                  color: FeatureColors.growth(context),
                ),
                const SizedBox(width: LabSpace.md),
                Expanded(
                  child: Text(
                    'Listen back',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: LabSpace.sm),
            Text(
              'Hear “${recent.name}” from ${_relativeDay(recent.created.toLocal(), now)} next to “${earlier.name}”, about $weeks ${weeks == 1 ? 'week' : 'weeks'} earlier. A change can be easier to hear than to read.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: LabSpace.md),
            Wrap(
              spacing: LabSpace.sm,
              runSpacing: LabSpace.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.tonalIcon(
                  onPressed: onListen,
                  icon: const Icon(Icons.headphones_rounded),
                  label: const Text('Listen side by side'),
                ),
                TextButton(onPressed: onLater, child: const Text('Not now')),
              ],
            ),
            const SizedBox(height: LabSpace.xs),
            Text(
              'Suggested once a week. Turn it off in Settings › Practice › Weekly listen-back.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

/// Practice minutes this week, Monday to Sunday like the streak calendar,
/// counting every recording.
class _WeekCard extends StatelessWidget {
  const _WeekCard({
    required this.sessions,
    required this.now,
    required this.loading,
    required this.failed,
    required this.onRetry,
    this.onHistory,
    this.fill = false,
  });
  final List<PracticeRecord> sessions;
  final DateTime now;
  final bool loading, failed;
  final VoidCallback onRetry;
  final VoidCallback? onHistory;

  /// Next to the last-session card on wide windows the card is as tall as
  /// that one, and the bars grow into the extra height.
  final bool fill;

  static const _letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
  static const _names = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    final todayIndex = now.weekday - 1;
    // Calendar days, not 24-hour steps, so a clock change can't shift them.
    final days = [
      for (var i = 0; i < 7; i++)
        DateTime(now.year, now.month, now.day - todayIndex + i),
    ];
    final minutes = List<double>.filled(7, 0);
    for (final e in sessions) {
      final c = e.created.toLocal();
      final index = days.indexOf(DateTime(c.year, c.month, c.day));
      if (index >= 0 && index <= todayIndex) {
        minutes[index] += e.durationUs / 6e7;
      }
    }
    final total = minutes.fold<double>(0, (a, b) => a + b);
    final summary = loading || failed || sessions.isEmpty
        ? null
        : total == 0
        ? 'Nothing yet this week'
        : total < .5
        ? 'Under a minute practised'
        : '${total.round()} min practised';
    final valueStyle = theme.textTheme.labelSmall!.copyWith(
      color: colors.onSurfaceVariant,
      fontWeight: FontWeight.w600,
    );
    final scaler = MediaQuery.textScalerOf(context);
    // Room for the minute counts above the bars, at any text size.
    final valueHeight = (TextPainter(
      text: TextSpan(text: '0', style: valueStyle),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout()).height;
    final chart = CustomPaint(
      painter: _WeekBarsPainter(
        minutes: minutes,
        todayIndex: todayIndex,
        bar: colors.primary.withValues(alpha: .55),
        today: colors.primary,
        baseline: colors.outlineVariant,
        valueStyle: valueStyle,
        todayValueStyle: valueStyle.copyWith(
          color: colors.onSurface,
          fontWeight: FontWeight.w700,
        ),
        textScaler: scaler,
        textDirection: Directionality.of(context),
      ),
    );
    final chartHeight = valueHeight + 4 + 52;
    final bars = Semantics(
      container: true,
      label: 'Practice minutes this week',
      value: [
        for (var i = 0; i <= todayIndex; i++)
          '${_names[i]} ${minutes[i].round()} minutes',
      ].join(', '),
      // Bars and day letters are separate rows, so large text
      // grows the card instead of overflowing the bars.
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.only(right: LabSpace.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (fill)
                Expanded(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: chartHeight),
                    child: chart,
                  ),
                )
              else
                SizedBox(height: chartHeight, child: chart),
              const SizedBox(height: 6),
              Row(
                children: [
                  for (var i = 0; i < 7; i++)
                    Expanded(
                      child: Text(
                        _letters[i],
                        textAlign: TextAlign.center,
                        style: theme.textTheme.labelSmall!.copyWith(
                          // Days still to come are faint.
                          color: i == todayIndex
                              ? colors.onSurface
                              : i > todayIndex
                              ? colors.onSurfaceVariant.withValues(alpha: .45)
                              : colors.onSurfaceVariant,
                          fontWeight: i == todayIndex
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Title and total on the left, the link on the right: one header
            // instead of three loose rows. Large text wraps the link below.
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: LabSpace.sm,
              children: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('This week', style: theme.textTheme.titleMedium),
                    if (summary != null)
                      Text(summary, style: theme.textTheme.bodySmall),
                  ],
                ),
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
              if (sessions.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: LabSpace.sm),
                  child: Text(
                    'No practice yet. Turn on the microphone and speak, in any tool, and the day counts toward your streak.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              const SizedBox(height: LabSpace.md),
              if (fill) Expanded(child: bars) else bars,
            ],
          ],
        ),
      ),
    );
  }
}

/// The week's bars, standing on one baseline, with each day's minutes
/// above its bar. Days with no practice and days still to come stay empty.
class _WeekBarsPainter extends CustomPainter {
  _WeekBarsPainter({
    required this.minutes,
    required this.todayIndex,
    required this.bar,
    required this.today,
    required this.baseline,
    required this.valueStyle,
    required this.todayValueStyle,
    required this.textScaler,
    required this.textDirection,
  });
  final List<double> minutes;
  final int todayIndex;
  final Color bar, today, baseline;
  final TextStyle valueStyle, todayValueStyle;
  final TextScaler textScaler;
  final TextDirection textDirection;

  TextPainter _value(int i) => TextPainter(
    text: TextSpan(
      text: minutes[i] < .5 ? '<1' : '${minutes[i].round()}',
      style: i == todayIndex ? todayValueStyle : valueStyle,
    ),
    textDirection: textDirection,
    textScaler: textScaler,
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final column = size.width / 7;
    final width = math.min(22.0, column * .55);
    final bottom = size.height - 1;
    final values = {
      for (var i = 0; i < 7; i++)
        if (i <= todayIndex && minutes[i] > 0) i: _value(i),
    };
    final reserve = values.isEmpty
        ? 0.0
        : values.values.map((t) => t.height).reduce(math.max) + 4;
    final tallest = math.max(4.0, bottom - reserve);
    final peak = minutes.reduce(math.max);
    canvas.drawLine(
      Offset(0, size.height - .5),
      Offset(size.width, size.height - .5),
      Paint()
        ..color = baseline
        ..strokeWidth = 1,
    );
    values.forEach((i, text) {
      final centre = column * (i + .5);
      final height = math.max(4.0, tallest * minutes[i] / peak);
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(
            centre - width / 2,
            bottom - height,
            centre + width / 2,
            bottom,
          ),
          topLeft: Radius.circular(math.min(6, width / 2)),
          topRight: Radius.circular(math.min(6, width / 2)),
        ),
        Paint()..color = i == todayIndex ? today : bar,
      );
      text.paint(
        canvas,
        Offset(centre - text.width / 2, bottom - height - 4 - text.height),
      );
    });
  }

  @override
  bool shouldRepaint(_WeekBarsPainter old) =>
      !listEquals(old.minutes, minutes) ||
      old.todayIndex != todayIndex ||
      old.bar != bar ||
      old.today != today ||
      old.baseline != baseline ||
      old.valueStyle != valueStyle ||
      old.todayValueStyle != todayValueStyle ||
      old.textScaler != textScaler ||
      old.textDirection != textDirection;
}
