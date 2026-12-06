import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/analysis_widgets.dart';
import '../../app/confirm_dialog.dart';
import '../../app/design_tokens.dart';
import '../../app/page_widgets.dart';
import '../../core/models/resonance.dart';
import '../practice_sessions/session_analysis.dart' show summaryFromAcoustics;
import '../practice_sessions/session_export.dart';
import '../practice_sessions/session_graphs.dart';
import '../practice_sessions/session_repository.dart';
import 'compare_screen.dart';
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
  });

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
  @override
  void initState() {
    super.initState();
    if (widget.active) entries = load();
  }

  @override
  void didUpdateWidget(covariant HistoryScreen old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) entries = load();
  }

  Future<List<SessionEntry>> load() async {
    repo = widget.repository ?? await SessionRepository.local();
    final list = await repo!.list();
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

  @override
  Widget build(BuildContext context) => WorkspacePage(
    title: 'History',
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
                  'Save a practice recording to track your progress and replay it here. Ordinary Live Analysis is never saved.',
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
                      label: const Text('Import WAV file'),
                    ),
                ],
              ),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ProgressOverview(
                points: ProgressPoint.from(list),
                goal: widget.goal,
                showResonance: widget.showResonance,
              ),
              if (StartComparison.of(list) case final start?) ...[
                const SizedBox(height: LabSpace.lg),
                StartComparisonCard(
                  comparison: start,
                  goal: widget.goal,
                  showResonance: widget.showResonance,
                  onListen: () => compare(list, start),
                ),
              ],
              const SizedBox(height: LabSpace.xl),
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
                            text: '  ${list.length}',
                            style: TextStyle(
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  if (widget.onImport != null)
                    TextButton.icon(
                      onPressed: importFile,
                      icon: const Icon(Icons.audio_file_rounded),
                      label: const Text('Import WAV file'),
                    ),
                ],
              ),
              const SizedBox(height: LabSpace.sm),
              for (final e in list) ...[
                _SessionCard(
                  entry: e,
                  exporting: exporting == e.id,
                  onOpen: e.session == null || widget.onOpen == null
                      ? null
                      : () async {
                          await widget.onOpen!(e);
                          if (mounted) reload();
                        },
                  onExport: e.saved && e.session != null
                      ? () => export(e)
                      : null,
                  onDelete: () => remove(e),
                ),
                const SizedBox(height: LabSpace.sm),
              ],
            ],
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
  });
  final SessionEntry entry;
  final bool exporting;
  final VoidCallback? onOpen, onExport;
  final VoidCallback onDelete;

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
