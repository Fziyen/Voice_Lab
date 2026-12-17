import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/analysis_widgets.dart';
import '../../app/confirm_dialog.dart';
import '../../app/design_tokens.dart';
import '../../app/page_widgets.dart';
import '../../core/models/resonance.dart';
import '../practice_sessions/practice_log.dart';
import '../practice_sessions/session_analysis.dart' show summaryFromAcoustics;
import '../practice_sessions/session_export.dart';
import '../practice_sessions/session_graphs.dart';
import '../practice_sessions/session_repository.dart';
import 'compare_screen.dart';
import 'monthly_summary.dart';
import 'progress_chart.dart';
import 'self_comparison.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({
    super.key,
    required this.onAnalyse,
    this.onOpen,
    this.repository,
    this.active = true,
    this.goal,
    this.exportService,
    this.onImport,
    this.showResonance = true,
    this.comparePlayer,
    this.loadPracticeLog,
  });

  /// Practice log for the monthly summary; defaults to [PracticeLog].
  final Future<List<PracticeRecord>> Function()? loadPracticeLog;

  /// Builds the players in Compare sessions (tests inject fakes).
  final ComparePlayerFactory? comparePlayer;
  final VoidCallback onAnalyse;

  /// Resonance in the trend and comparison; off when hidden in Settings.
  final bool showResonance;

  /// Opens a WAV file as an analysed session.
  final Future<void> Function()? onImport;
  final Future<void> Function(SessionEntry)? onOpen;
  final SessionRepository? repository;
  final bool active;
  final RangeValues? goal;
  final SessionExportService? exportService;
  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  SessionRepository? repo;
  Future<List<SessionEntry>>? entries;
  String? exporting;

  /// Practice days and minutes, for the monthly summary.
  List<PracticeRecord> practice = const [];

  /// Finding sessions: the search text, the chosen filter and how many
  /// matches are shown so far.
  final search = TextEditingController();
  String query = '';
  SessionFilter filter = SessionFilter.all;
  int shown = pageSize;
  static const pageSize = 30;

  /// Below this many sessions there's nothing to search or filter.
  static const findFrom = 4;

  @override
  void initState() {
    super.initState();
    if (widget.active) entries = load();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void _find({String? text, SessionFilter? to}) => setState(() {
    if (text != null) query = text;
    if (to != null) filter = to;
    shown = pageSize;
  });

  void _clearFind() {
    search.clear();
    _find(text: '', to: SessionFilter.all);
  }

  /// Stars or unstars [entry] and updates it where it is, without
  /// reloading the list.
  Future<void> star(SessionEntry entry) async {
    final s = entry.session;
    if (s == null || !entry.saved) return;
    try {
      final next = await repo!.setStarred(s, saved: true, value: !s.starred);
      final list = [...await entries!];
      final i = list.indexWhere((e) => e.id == entry.id && e.saved);
      if (i < 0 || !mounted) return;
      list[i] = SessionEntry(entry.id, true, next, entry.problem);
      setState(() {
        entries = Future.value(list);
      });
    } catch (_) {
      _message('Could not change the star. Please retry.');
    }
  }

  @override
  void didUpdateWidget(covariant HistoryScreen old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) entries = load();
  }

  Future<List<SessionEntry>> load() async {
    repo = widget.repository ?? await SessionRepository.local();
    final list = await repo!.list();
    practice = await (widget.loadPracticeLog ?? PracticeLog().load)();
    unawaited(_backfill(repo!, list));
    return list;
  }

  bool _backfilling = false;

  /// Saved sessions analysed by an earlier version get their intonation and
  /// a current-meter resonance reading from their stored analysis, once, in
  /// the background; the trends then refresh.
  Future<void> _backfill(
    SessionRepository repo,
    List<SessionEntry> list,
  ) async {
    if (_backfilling) return;
    _backfilling = true;
    var changed = false;
    final updated = [...list];
    try {
      for (var i = 0; i < updated.length; i++) {
        final e = updated[i], s = e.session, summary = s?.summary;
        if (!e.saved || s == null || summary == null || current(summary)) {
          continue;
        }
        try {
          final found = await summaryFromAcoustics(
            repo.directory(e.id, saved: true).path,
          );
          if (found == null) continue;
          final next = s.copy(summary: {...summary, ...found});
          await repo.write(next, saved: true);
          updated[i] = SessionEntry(e.id, e.saved, next, e.problem);
          changed = true;
        } catch (_) {
          // Damaged analysis: leave the session as it is.
        }
      }
    } finally {
      _backfilling = false;
    }
    if (changed && mounted) {
      setState(() {
        entries = Future.value(updated);
      });
    }
  }

  /// Whether a summary already has everything the trends need.
  static bool current(Map<String, dynamic> summary) =>
      summary.containsKey('intonation') &&
      summary['resonance_meter'] == Resonance.version;

  void reload() => setState(() {
    entries = load();
  });

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> export(SessionEntry entry) async {
    final session = entry.session;
    if (session == null || exporting != null) return;
    setState(() => exporting = entry.id);
    try {
      final bytes = await buildSessionExport(
        session,
        repo!.directory(entry.id, saved: entry.saved).path,
      );
      final saved = await (widget.exportService ?? PickerSessionExport())
          .saveZip(exportFileName(session), bytes);
      _message(saved ? 'Session exported.' : 'Export cancelled.');
    } catch (_) {
      _message(
        'Could not export this session. The original recording is unchanged.',
      );
    } finally {
      if (mounted) setState(() => exporting = null);
    }
  }

  Future<void> remove(SessionEntry entry) async {
    final yes = await confirmAction(
      context,
      title: 'Delete session?',
      message:
          'Remove this recording and its acoustic data from this app? This cannot be undone.',
      confirm: 'Delete',
      destructive: true,
    );
    if (!yes) return;
    try {
      await repo!.delete(entry.id, saved: entry.saved);
      if (mounted) reload();
    } catch (e) {
      _message('Could not delete this session. Close any player and retry.');
    }
  }

  Future<void> compare(List<SessionEntry> list, StartComparison start) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => CompareScreen(
            sessions: comparableSessions(list),
            directoryOf: (e) => repo!.directory(e.id, saved: true).path,
            initialFirst: start.first.first.id,
            initialSecond: start.last.last.id,
            goal: widget.goal,
            showResonance: widget.showResonance,
            playerFactory: widget.comparePlayer,
          ),
        ),
      );

  Future<void> importFile() async {
    await widget.onImport!();
    if (mounted) reload();
  }

  /// The session list, with search and filters once there are enough
  /// sessions, grouped under month headings and shown [pageSize] at a time.
  /// [wide]: two columns of session cards, each row as tall as its
  /// tallest card.
  List<Widget> _sessions(
    BuildContext context,
    List<SessionEntry> list, {
    bool wide = false,
  }) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final finding = list.length >= findFrom;
    final q = finding ? query.trim().toLowerCase() : '';
    final by = finding ? filter : SessionFilter.all;
    final matches = [
      for (final e in list)
        if (by.matches(e) && matchesSearch(e, q)) e,
    ];
    final filtered = matches.length != list.length;
    final chips = [
      for (final f in SessionFilter.values)
        if (f == SessionFilter.all || f == by || list.any(f.matches)) f,
    ];
    final visible = matches.take(shown).toList();
    final groups = <String, int>{};
    for (final e in matches) {
      final key = groupOf(e);
      groups[key] = (groups[key] ?? 0) + 1;
    }
    final muted = TextStyle(
      color: scheme.onSurfaceVariant,
      fontWeight: FontWeight.w500,
    );
    // Visible sessions by month, in order.
    final grouped = <(String, List<SessionEntry>)>[];
    for (final e in visible) {
      final name = groupOf(e);
      if (grouped.isEmpty || grouped.last.$1 != name) grouped.add((name, []));
      grouped.last.$2.add(e);
    }
    Widget card(SessionEntry e) => _SessionCard(
      entry: e,
      exporting: exporting == e.id,
      excerpt: noteExcerpt(e, q),
      onOpen: e.session == null || widget.onOpen == null
          ? null
          : () async {
              await widget.onOpen!(e);
              if (mounted) reload();
            },
      onStar: e.saved && e.session != null ? () => star(e) : null,
      onExport: e.saved && e.session != null ? () => export(e) : null,
      onDelete: () => remove(e),
    );
    return [
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: LabSpace.md,
        runSpacing: LabSpace.sm,
        children: [
          Semantics(
            header: true,
            child: Text.rich(
              TextSpan(
                text: 'Sessions',
                children: [
                  TextSpan(
                    text: filtered
                        ? '  ${matches.length} of ${list.length}'
                        : '  ${list.length}',
                    style: muted,
                  ),
                ],
              ),
              style: theme.textTheme.titleMedium,
            ),
          ),
          if (widget.onImport != null)
            TextButton.icon(
              onPressed: importFile,
              icon: const Icon(Icons.audio_file_rounded),
              label: const Text('Import recording'),
            ),
        ],
      ),
      if (finding) ...[
        const SizedBox(height: LabSpace.sm),
        TextField(
          controller: search,
          onChanged: (v) => _find(text: v),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            isDense: true,
            hintText: 'Search names and notes',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: query.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    onPressed: () {
                      search.clear();
                      _find(text: '');
                    },
                    icon: const Icon(Icons.close_rounded),
                  ),
          ),
        ),
        if (chips.length > 1) ...[
          const SizedBox(height: LabSpace.sm),
          Wrap(
            spacing: LabSpace.sm,
            runSpacing: LabSpace.xs,
            children: [
              for (final f in chips)
                ChoiceChip(
                  label: Text(f.label),
                  selected: by == f,
                  onSelected: (_) => _find(to: f),
                ),
            ],
          ),
        ],
      ],
      const SizedBox(height: LabSpace.sm),
      if (matches.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: LabSpace.lg),
          child: Column(
            children: [
              Text('No sessions match', style: theme.textTheme.titleSmall),
              const SizedBox(height: LabSpace.xs),
              TextButton(
                onPressed: _clearFind,
                child: const Text('Clear search and filters'),
              ),
            ],
          ),
        ),
      for (final (n, (name, items)) in grouped.indexed) ...[
        Padding(
          padding: EdgeInsets.only(
            top: n == 0 ? LabSpace.xs : LabSpace.md,
            bottom: LabSpace.sm,
          ),
          child: Semantics(
            header: true,
            child: Text.rich(
              TextSpan(
                text: name,
                children: [TextSpan(text: '  ${groups[name]}', style: muted)],
              ),
              style: theme.textTheme.titleSmall,
            ),
          ),
        ),
        if (wide)
          for (var i = 0; i < items.length; i += 2) ...[
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: card(items[i])),
                  const SizedBox(width: LabSpace.sm),
                  Expanded(
                    child: i + 1 < items.length
                        ? card(items[i + 1])
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: LabSpace.sm),
          ]
        else
          for (final e in items) ...[
            card(e),
            const SizedBox(height: LabSpace.sm),
          ],
      ],
      if (matches.length > visible.length)
        Center(
          child: OutlinedButton(
            onPressed: () => setState(() => shown += pageSize),
            child: Text(
              'Show ${math.min(pageSize, matches.length - visible.length)} more',
            ),
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) => WorkspacePage(
    title: 'History',
    wideMaxWidth: 1200,
    description:
        'Your saved recordings and progress. Everything stays on this device.',
    children: [
      FutureBuilder<List<SessionEntry>>(
        future: entries,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return EmptyState(
              icon: Icons.error_outline_rounded,
              title: 'Session history unavailable',
              description: 'Local files have not been deleted.',
              action: OutlinedButton(
                onPressed: reload,
                child: const Text('Retry history'),
              ),
            );
          }
          if (!widget.active) return const SizedBox.shrink();
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final list = snapshot.data!;
          if (list.isEmpty) {
            return EmptyState(
              title: 'No saved sessions',
              description:
                  'Save a practice recording to track your progress and replay it here. Live analysis is never saved.',
              action: Wrap(
                alignment: WrapAlignment.center,
                spacing: LabSpace.md,
                runSpacing: LabSpace.sm,
                children: [
                  OutlinedButton(
                    onPressed: widget.onAnalyse,
                    child: const Text('Open analysis'),
                  ),
                  if (widget.onImport != null)
                    OutlinedButton.icon(
                      onPressed: importFile,
                      icon: const Icon(Icons.audio_file_rounded),
                      label: const Text('Import recording'),
                    ),
                ],
              ),
            );
          }
          return LayoutBuilder(
            builder: (context, box) {
              final wide = WorkspacePage.isWide(context, box.maxWidth);
              final start = StartComparison.of(list);
              final months = MonthSummary.build(list, practice);
              final comparison = start == null
                  ? null
                  : StartComparisonCard(
                      comparison: start,
                      goal: widget.goal,
                      showResonance: widget.showResonance,
                      onListen: () => compare(list, start),
                    );
              final monthly = months.length < 2
                  ? null
                  : MonthlySummaryCard(
                      months: months,
                      goal: widget.goal,
                      showResonance: widget.showResonance,
                    );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ProgressOverview(
                    points: ProgressPoint.from(list),
                    goal: widget.goal,
                    showResonance: widget.showResonance,
                  ),
                  // Wide windows set the two summaries side by side.
                  if (wide && comparison != null && monthly != null) ...[
                    const SizedBox(height: LabSpace.lg),
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: comparison),
                          const SizedBox(width: LabSpace.lg),
                          Expanded(child: monthly),
                        ],
                      ),
                    ),
                  ] else ...[
                    if (comparison != null) ...[
                      const SizedBox(height: LabSpace.lg),
                      comparison,
                    ],
                    if (monthly != null) ...[
                      const SizedBox(height: LabSpace.lg),
                      monthly,
                    ],
                  ],
                  const SizedBox(height: LabSpace.xl),
                  ..._sessions(context, list, wide: wide),
                ],
              );
            },
          );
        },
      ),
    ],
  );
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({
    required this.entry,
    required this.exporting,
    required this.onDelete,
    this.onOpen,
    this.onExport,
    this.onStar,
    this.excerpt,
  });
  final SessionEntry entry;
  final bool exporting;
  final VoidCallback? onOpen, onExport, onStar;
  final VoidCallback onDelete;

  /// Part of the notes, with the search match, when only they matched.
  final (String before, String match, String after)? excerpt;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final s = entry.session, summary = s?.summary;
    final median = summary?['median_hz'];
    final percentages = summary?['percentages'];
    final details = s == null
        ? entry.problem ?? 'Unavailable'
        : [
            sessionDate(s.created),
            if (summary == null) 'Analysis pending',
          ].join(' · ');
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            LabSpace.lg,
            LabSpace.sm,
            LabSpace.xs,
            LabSpace.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s?.name ?? 'Damaged local session',
                          style: theme.textTheme.titleMedium,
                        ),
                        Text(details, style: theme.textTheme.bodySmall),
                        if (excerpt case (final a, final m, final b))
                          Text.rich(
                            TextSpan(
                              text: a,
                              children: [
                                TextSpan(
                                  text: m,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                TextSpan(text: b),
                              ],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall!.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (exporting)
                    const Padding(
                      padding: EdgeInsets.all(LabSpace.md),
                      child: SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  if (onStar != null)
                    IconButton(
                      tooltip: s!.starred ? 'Remove star' : 'Star session',
                      onPressed: onStar,
                      isSelected: s.starred,
                      icon: const Icon(Icons.star_outline_rounded, size: 20),
                      selectedIcon: Icon(
                        Icons.star_rounded,
                        size: 20,
                        color: scheme.primary,
                      ),
                    ),
                  if (onExport != null)
                    IconButton(
                      tooltip: 'Export session',
                      onPressed: exporting ? null : onExport,
                      icon: const Icon(Icons.ios_share_rounded, size: 20),
                    ),
                  IconButton(
                    tooltip: 'Delete session',
                    onPressed: onDelete,
                    icon: const Icon(Icons.delete_outline, size: 20),
                  ),
                ],
              ),
              if (s != null) ...[
                const SizedBox(height: LabSpace.sm),
                Padding(
                  padding: const EdgeInsets.only(right: LabSpace.md),
                  child: Wrap(
                    spacing: LabSpace.sm,
                    runSpacing: LabSpace.sm,
                    children: [
                      // Saved is the norm; only a draft needs calling out.
                      if (!entry.saved)
                        StatusPill(
                          icon: Icons.edit_note_rounded,
                          label: 'Unsaved draft • recover or delete',
                          color: scheme.tertiary,
                        ),
                      if (s.imported)
                        const StatusPill(
                          icon: Icons.audio_file_rounded,
                          label: 'Imported file',
                        ),
                      StatusPill(
                        icon: Icons.schedule_rounded,
                        label: sessionTime(s.durationUs),
                      ),
                      if (median is num)
                        StatusPill(
                          icon: Icons.multiline_chart_rounded,
                          label: 'Median ${median.toStringAsFixed(0)} Hz',
                        ),
                    ],
                  ),
                ),
                if (percentages is List && percentages.length == 3) ...[
                  const SizedBox(height: LabSpace.sm),
                  Padding(
                    padding: const EdgeInsets.only(right: LabSpace.md),
                    child: Text(
                      'Voiced pitch: lower ${percentages[0]}% • middle ${percentages[1]}% • higher ${percentages[2]}%',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Which sessions History lists.
enum SessionFilter {
  all('All'),
  starred('Starred'),
  readings('Readings'),
  imported('Imported'),
  drafts('Drafts');

  const SessionFilter(this.label);
  final String label;

  bool matches(SessionEntry e) => switch (this) {
    all => true,
    starred => e.session?.starred == true,
    readings => e.session?.setup?.passage != null,
    imported => e.session?.imported == true,
    drafts => !e.saved,
  };
}

/// Whether [e]'s name or notes contain [query] (already lower case);
/// everything matches an empty one.
bool matchesSearch(SessionEntry e, String query) {
  if (query.isEmpty) return true;
  final s = e.session;
  return s != null &&
      (s.name.toLowerCase().contains(query) ||
          s.notes.toLowerCase().contains(query));
}

/// The heading [e] goes under: its month, or last, for sessions that can't
/// be read.
String groupOf(SessionEntry e) =>
    e.session == null ? 'Unreadable sessions' : monthLabel(e.session!.created);

/// Where [query] appears in [e]'s notes, with a little text either side,
/// when it isn't in the name too.
(String, String, String)? noteExcerpt(SessionEntry e, String query) {
  final s = e.session;
  if (query.isEmpty || s == null || s.name.toLowerCase().contains(query)) {
    return null;
  }
  final notes = s.notes.replaceAll(RegExp(r'\s+'), ' ');
  final at = notes.toLowerCase().indexOf(query);
  if (at < 0) return null;
  var from = math.max(0, at - 24);
  if (from > 0) {
    final space = notes.indexOf(' ', from);
    from = space >= 0 && space < at ? space + 1 : from;
  }
  return (
    '${from > 0 ? '…' : ''}${notes.substring(from, at)}',
    notes.substring(at, at + query.length),
    notes.substring(at + query.length),
  );
}
