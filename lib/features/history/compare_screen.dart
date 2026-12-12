import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/analysis_widgets.dart';
import '../../app/design_tokens.dart';
import '../../app/lab_select.dart';
import '../practice_sessions/session_analysis.dart' show ReplayWindow;
import '../practice_sessions/session_graphs.dart' show sessionTime;
import '../practice_sessions/session_models.dart';
import '../practice_sessions/session_replay_controller.dart';
import '../practice_sessions/session_repository.dart';
import 'self_comparison.dart';

/// Builds the player for one side (tests inject a fake one).
typedef ComparePlayerFactory =
    SessionReplayController Function(String path, PracticeSession session);

/// Two saved sessions side by side: play either, switch between them at the
/// same moment, and see how the values changed.
class CompareScreen extends StatefulWidget {
  const CompareScreen({
    super.key,
    required this.sessions,
    required this.directoryOf,
    this.initialFirst,
    this.initialSecond,
    this.goal,
    this.showResonance = true,
    this.playerFactory,
  });

  /// Comparable sessions, oldest first.
  final List<SessionEntry> sessions;
  final String Function(SessionEntry) directoryOf;
  final String? initialFirst, initialSecond;
  final RangeValues? goal;
  final bool showResonance;
  final ComparePlayerFactory? playerFactory;

  @override
  State<CompareScreen> createState() => _CompareScreenState();
}

/// Players here only need the audio, not the analysis windows.
Future<ReplayWindow> _noWindow(String _, int _, int _, double _) async =>
    const ReplayWindow([], null, [], 0, 0);

class _CompareScreenState extends State<CompareScreen> {
  late String firstId = widget.initialFirst ?? widget.sessions.first.id;
  late String secondId = widget.initialSecond ?? widget.sessions.last.id;
  SessionReplayController? first, second;

  SessionEntry _entry(String id) =>
      widget.sessions.firstWhere((e) => e.id == id);

  SessionReplayController _player(String id) {
    final entry = _entry(id), path = widget.directoryOf(entry);
    final player =
        widget.playerFactory?.call(path, entry.session!) ??
        SessionReplayController(path, entry.session!, reader: _noWindow);
    unawaited(player.initialize());
    return player;
  }

  @override
  void initState() {
    super.initState();
    first = _player(firstId);
    second = _player(secondId);
  }

  @override
  void dispose() {
    first?.dispose();
    second?.dispose();
    super.dispose();
  }

  void choose(bool isFirst, String id) {
    if (id == (isFirst ? firstId : secondId)) return;
    final old = isFirst ? first : second;
    // Silenced now; released once nothing on screen listens to it.
    unawaited(old?.close());
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
    setState(() {
      if (isFirst) {
        firstId = id;
        first = _player(id);
      } else {
        secondId = id;
        second = _player(id);
      }
    });
  }

  /// Plays one side and pauses the other, so only one is heard.
  Future<void> toggle(SessionReplayController player) async {
    final other = identical(player, first) ? second : first;
    if (player.playing) return player.pause();
    if (other?.playing ?? false) await other!.pause();
    await player.play();
  }

  /// Pauses whichever side is playing and plays the other from the same
  /// point: the quickest way to hear a change on the same words.
  Future<void> switchSides() async {
    final a = first!, b = second!;
    final from = b.playing && !a.playing ? b : a,
        to = identical(from, a) ? b : a;
    final at = from.positionUs;
    if (from.playing) await from.pause();
    await to.seek(at.clamp(0, to.session.durationUs));
    await to.play();
  }

  String _label(SessionEntry e) {
    final c = e.session!.created.toLocal();
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${e.session!.name} · ${months[c.month - 1]} ${c.day}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final options = [for (final e in widget.sessions) (e.id, _label(e))];
    final rows = comparisonRows(
      VoiceValues.of(_entry(firstId).session!, goal: widget.goal),
      VoiceValues.of(_entry(secondId).session!, goal: widget.goal),
      resonance: widget.showResonance,
      target: widget.goal != null,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Compare sessions')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: LabSpace.page,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 880),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Listen to an earlier session and a recent one. Recordings of the same passage show a change best.',
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: LabSpace.lg),
                  _Side(
                    title: 'Then',
                    options: options,
                    value: firstId,
                    onChanged: (id) => choose(true, id),
                    player: first!,
                    onToggle: () => toggle(first!),
                  ),
                  const SizedBox(height: LabSpace.md),
                  Center(
                    child: ListenableBuilder(
                      listenable: Listenable.merge([first, second]),
                      builder: (context, _) => FilledButton.tonalIcon(
                        onPressed: first!.busy || second!.busy
                            ? null
                            : switchSides,
                        icon: const Icon(Icons.swap_vert_rounded),
                        label: Text(
                          second!.playing && !first!.playing
                              ? 'Switch to Then at the same point'
                              : 'Switch to Now at the same point',
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: LabSpace.md),
                  _Side(
                    title: 'Now',
                    options: options,
                    value: secondId,
                    onChanged: (id) => choose(false, id),
                    player: second!,
                    onToggle: () => toggle(second!),
                  ),
                  const SizedBox(height: LabSpace.xl),
                  LabCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        PanelHeading(
                          title: 'What changed',
                          icon: Icons.compare_arrows_rounded,
                          accent: FeatureColors.growth(context),
                        ),
                        const SizedBox(height: LabSpace.md),
                        SetupNote(
                          then: [_entry(firstId).session!],
                          now: [_entry(secondId).session!],
                          explainUnknown: true,
                        ),
                        ComparisonTable(rows: rows),
                        const SizedBox(height: LabSpace.md),
                        Text(
                          'From Then to Now. This describes the change, not whether it is right.',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Side extends StatelessWidget {
  const _Side({
    required this.title,
    required this.options,
    required this.value,
    required this.onChanged,
    required this.player,
    required this.onToggle,
  });
  final String title;
  final List<(String, String)> options;
  final String value;
  final ValueChanged<String> onChanged;
  final SessionReplayController player;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LabCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LabSelect<String>(
            label: title,
            value: value,
            options: options,
            onChanged: onChanged,
          ),
          const SizedBox(height: LabSpace.sm),
          ListenableBuilder(
            listenable: player,
            builder: (context, _) {
              final total = player.session.durationUs;
              final at = player.positionUs.clamp(0, total);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      IconButton.filled(
                        // Matches the app's filled buttons.
                        style: IconButton.styleFrom(
                          backgroundColor: theme.colorScheme.onSurface,
                          foregroundColor: theme.colorScheme.surface,
                        ),
                        tooltip: player.playing
                            ? 'Pause $title'
                            : 'Play $title',
                        onPressed: player.busy && !player.playing
                            ? null
                            : onToggle,
                        icon: Icon(
                          player.playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                        ),
                      ),
                      Expanded(
                        child: Slider(
                          value: total == 0 ? 0 : at / total,
                          semanticFormatterCallback: (_) =>
                              '${sessionTime(at)} of ${sessionTime(total)}',
                          onChanged: total == 0
                              ? null
                              : (v) => player.seek((v * total).round()),
                        ),
                      ),
                      // Beside the slider rather than on a line of its own.
                      Text(
                        '${sessionTime(at)} / ${sessionTime(total)}',
                        style: theme.textTheme.bodySmall!.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  if (player.error != null)
                    Text(
                      'This recording can’t be played.',
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
