import 'dart:async';
import 'package:flutter/material.dart';
import '../../app/analysis_widgets.dart';
import '../../app/design_tokens.dart';
import '../../app/page_widgets.dart';
import '../home/home_tool_tile.dart';
import '../practice_sessions/practice_preferences.dart';
import '../practice_sessions/session_models.dart';

/// Practice destination: recorded sessions, exercises and session options.
class PracticeHubScreen extends StatefulWidget {
  const PracticeHubScreen({
    super.key,
    required this.onSession,
    required this.onPitchMatch,
    required this.onVowels,
    required this.onReferences,
    this.onImport,
    this.loadPreferences,
  });

  /// Opens a WAV file as an analysed session.
  final VoidCallback? onImport;

  /// Opens a recorded practice session, optionally in a starting view.
  final void Function(SessionDisplay? display) onSession;
  final VoidCallback onPitchMatch, onVowels, onReferences;
  final Future<PracticePreferences> Function()? loadPreferences;
  @override
  State<PracticeHubScreen> createState() => _PracticeHubScreenState();
}

class _PracticeHubScreenState extends State<PracticeHubScreen> {
  PracticePreferences? prefs;
  bool prefsFailed = false;
  String? saveError;
  int phrase = 0;
  static const phrases = [
    'The morning light fills the room.',
    'I have time to find my own rhythm.',
    'A quiet breeze moves through the trees.',
    'Today I am making space for myself.',
  ];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final loaded = await (widget.loadPreferences ?? PracticePreferences.load)
          .call();
      if (mounted) setState(() => prefs = loaded);
    } catch (_) {
      if (mounted) setState(() => prefsFailed = true);
    }
  }

  Future<void> _save() async {
    try {
      await prefs!.save();
      if (mounted) setState(() => saveError = null);
    } catch (_) {
      if (mounted) {
        setState(
          () => saveError =
              'Could not save this option. It applies until you close the app.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return WorkspacePage(
      title: 'Practice',
      description: 'Record yourself, or pick something to focus on.',
      children: [
        HomeToolTile(
          title: 'Start a practice session',
          description:
              'Speak or read with live pitch, then listen back to how it went.',
          icon: Icons.mic_rounded,
          accent: colors.primary,
          onPressed: () => widget.onSession(null),
          prominent: true,
        ),
        if (widget.onImport != null) ...[
          const SizedBox(height: LabSpace.md),
          HomeToolTile(
            title: 'Analyse a WAV file',
            description:
                'See the pitch, resonance and spectrogram of a recording you already have.',
            icon: Icons.audio_file_rounded,
            accent: colors.primary,
            onPressed: widget.onImport,
          ),
        ],
        const SizedBox(height: LabSpace.xl),
        const SectionLabel('Exercises'),
        ToolGrid(
          tiles: [
            (
              'Pitch match',
              'Hear a note, then sing it back',
              Icons.music_note_rounded,
              FeatureColors.match(context),
              widget.onPitchMatch,
            ),
            (
              'Reading practice',
              'Read a passage aloud and play it back',
              Icons.menu_book_outlined,
              FeatureColors.growth(context),
              () => widget.onSession(SessionDisplay.reading),
            ),
            (
              'Guided vowels',
              'Explore resonance on held vowels',
              Icons.waves_rounded,
              FeatureColors.resonance(context),
              widget.onVowels,
            ),
            (
              'Spectrogram',
              'Your sound across frequencies',
              Icons.graphic_eq_rounded,
              FeatureColors.spectrum(context),
              () => widget.onSession(SessionDisplay.spectrogram),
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
        _sessionOptions(context),
        const SizedBox(height: LabSpace.xl),
        LabCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PanelHeading(
                title: 'Warm-up line',
                icon: Icons.format_quote_rounded,
                accent: FeatureColors.growth(context),
                trailing: IconButton(
                  tooltip: 'Next practice sentence',
                  onPressed: () =>
                      setState(() => phrase = (phrase + 1) % phrases.length),
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ),
              const SizedBox(height: LabSpace.md),
              Text(
                phrases[phrase],
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: LabSpace.sm),
              Text(
                'Read at your own pace. Stop if you feel discomfort.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _sessionOptions(BuildContext context) {
    final theme = Theme.of(context);
    final p = prefs;
    return LabCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeading(
            title: 'Session options',
            icon: Icons.timer_outlined,
            accent: FeatureColors.pitch(context),
          ),
          const SizedBox(height: LabSpace.xs),
          const SizedBox(height: LabSpace.md),
          if (p == null)
            Text(
              prefsFailed
                  ? 'Practice options could not be read. Sessions still use safe defaults.'
                  : 'Loading options…',
              style: theme.textTheme.bodySmall,
            )
          else ...[
            Text('Session goal', style: theme.textTheme.labelLarge),
            const SizedBox(height: LabSpace.xs),
            Text(
              'Shows your progress toward a target length. Recording never stops automatically.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: LabSpace.sm),
            Wrap(
              spacing: LabSpace.sm,
              runSpacing: LabSpace.sm,
              children: [
                for (final m in PracticePreferences.goalChoices)
                  ChoiceChip(
                    label: Text(m == 0 ? 'No goal' : '$m min'),
                    selected: p.goalMinutes == m,
                    onSelected: (_) {
                      setState(() => p.goalMinutes = m);
                      unawaited(_save());
                    },
                  ),
              ],
            ),
            const SizedBox(height: LabSpace.md),
            Text(
              'The screen stays on while the microphone is in use or a recording is playing.',
              style: theme.textTheme.bodySmall,
            ),
            if (saveError != null)
              Text(
                saveError!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
          ],
        ],
      ),
    );
  }
}

/// Tools as a grouped list on a single surface, with hairline dividers.
/// Wide layouts (and normal text sizes) split the list into two groups.
class ToolGrid extends StatelessWidget {
  const ToolGrid({super.key, required this.tiles});
  final List<(String, String, IconData, Color, VoidCallback?)> tiles;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final columns = constraints.maxWidth >= 720 && scale <= 1.3 ? 2 : 1;
      Widget group(
        Iterable<(String, String, IconData, Color, VoidCallback?)> items,
      ) {
        final list = items.toList();
        return Card(
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < list.length; i++) ...[
                  if (i > 0) const Divider(),
                  HomeToolTile(
                    title: list[i].$1,
                    description: list[i].$2,
                    icon: list[i].$3,
                    accent: list[i].$4,
                    onPressed: list[i].$5,
                  ),
                ],
              ],
            ),
          ),
        );
      }

      if (columns == 1) return group(tiles);
      final half = (tiles.length + 1) ~/ 2;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: group(tiles.take(half))),
          const SizedBox(width: LabSpace.lg),
          Expanded(child: group(tiles.skip(half))),
        ],
      );
    },
  );
}
