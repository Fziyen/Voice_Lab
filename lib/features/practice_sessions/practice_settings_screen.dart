import 'package:material_ui/material_ui.dart';

import '../../app/analysis_widgets.dart';
import '../../app/confirm_dialog.dart';
import '../../app/design_tokens.dart';
import '../../app/lab_select.dart';
import 'passage_editor.dart';
import 'passages.dart';
import 'practice_preferences.dart';
import 'session_graphs.dart';
import 'session_models.dart';

class PracticeSettingsScreen extends StatefulWidget {
  const PracticeSettingsScreen({
    super.key,
    this.loadPreferences,
    this.loadPassages,
  });

  /// For tests; defaults to the saved practice preferences.
  final Future<PracticePreferences> Function()? loadPreferences;

  /// For tests; defaults to the built-in passages.
  final Future<PassageLibrary> Function()? loadPassages;
  @override
  State<PracticeSettingsScreen> createState() => _PracticeSettingsScreenState();
}

class _PracticeSettingsScreenState extends State<PracticeSettingsScreen> {
  final lower = TextEditingController(), upper = TextEditingController();
  PracticePreferences? prefs;
  PassageLibrary? library;

  /// Whether the whole of the chosen built-in passage is shown.
  bool wholePassage = false;
  String? error;
  bool saving = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final p = await (widget.loadPreferences ?? PracticePreferences.load)(),
          passages = await (widget.loadPassages ?? PassageLibrary.load)();
      if (!mounted) return;
      library = passages;
      lower.text = '${p.categories.lower}';
      upper.text = '${p.categories.upper}';
      setState(() {
        prefs = p;
        error = null;
      });
    } catch (e) {
      if (mounted) {
        setState(
          () => error =
              'Could not load practice settings. Retry, or explicitly restore defaults.',
        );
      }
    }
  }

  Future<void> restorePreferences() async {
    final yes = await confirmAction(
      context,
      title: 'Restore practice preferences?',
      message:
          'Your practice settings can’t be read, so this resets them: your own passages, the reading appearance, graph choices and future pitch category boundaries. Recordings and their original boundaries are kept.',
      confirm: 'Restore',
    );
    if (!yes) return;
    try {
      await PracticePreferences().save();
      await load();
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Could not restore practice settings. Please retry.',
        );
      }
    }
  }

  Future<void> save() async {
    final config = PitchCategories(
      lower: double.tryParse(lower.text) ?? double.nan,
      upper: double.tryParse(upper.text) ?? double.nan,
    );
    if (!config.valid) {
      setState(() => error = 'Use ordered boundaries between 65 and 600 Hz.');
      return;
    }
    setState(() => saving = true);
    try {
      prefs!.categories = config;
      await prefs!.save();
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = 'Could not save practice settings. Please retry.',
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  /// Adds, changes or deletes ([passage] null) one of your own passages.
  /// Saved straight away, like the editor's Save says, without saving the
  /// rest of this form.
  Future<void> _storeOwn(String id, OwnPassage? passage) async {
    List<OwnPassage> updated(List<OwnPassage> own) => [
      for (final p in own)
        if (p.id != id) p else ?passage,
      if (passage != null && !own.any((p) => p.id == id)) passage,
    ];
    final p = prefs!;
    setState(() {
      p.own = updated(p.own);
      if (passage == null && p.passage == '$ownPrefix$id') {
        p.passage = rainbowKey;
      }
    });
    try {
      final stored =
          await (widget.loadPreferences ?? PracticePreferences.load)();
      if (!identical(stored, p)) {
        stored.own = updated(stored.own);
        if (passage == null && stored.passage == '$ownPrefix$id') {
          stored.passage = rainbowKey;
        }
      }
      await stored.save();
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              error = 'Could not save your passage. Use Save changes to retry.',
        );
      }
    }
  }

  Future<void> _edit([OwnPassage? passage]) async {
    final result = await Navigator.of(context).push<OwnPassage>(
      MaterialPageRoute(
        builder: (_) =>
            PassageEditor(passage: passage, id: OwnPassage.newId(prefs!.own)),
      ),
    );
    if (result == null || !mounted) return;
    await _storeOwn(result.id, result);
    // A new passage is usually written to be read next.
    if (passage == null && mounted) {
      setState(() => prefs!.passage = result.key);
    }
  }

  Future<void> _delete(OwnPassage passage) async {
    final yes = await confirmAction(
      context,
      title: 'Delete “${passage.title}”?',
      message:
          'It’s removed from your passages. Recordings made while reading it are kept.',
      confirm: 'Delete',
      destructive: true,
    );
    if (yes) await _storeOwn(passage.id, null);
  }

  @override
  void dispose() {
    lower.dispose();
    upper.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Practice sessions')),
    body: prefs == null
        ? Center(
            child: error == null
                ? const CircularProgressIndicator()
                : Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(error!),
                        TextButton(onPressed: load, child: const Text('Retry')),
                        OutlinedButton(
                          onPressed: restorePreferences,
                          child: const Text('Restore practice preferences'),
                        ),
                      ],
                    ),
                  ),
          )
        : SingleChildScrollView(
            padding: LabSpace.page,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: _form(context),
              ),
            ),
          ),
  );

  /// The passage to read, a look at it, and your own passages.
  List<Widget> _passages(BuildContext context) {
    final theme = Theme.of(context), p = prefs!, lib = library!;
    final choices = passageChoices(p.own, lib);
    final chosen = resolvePassage(p.passage, p.own, lib, DateTime.now());
    final builtIn = builtInPassages.where((b) => b.id == p.passage).firstOrNull;
    final small = theme.textTheme.bodySmall;
    final muted = small!.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return [
      LabSelect<String>(
        label: 'Passage',
        value: choices.any((c) => c.$1 == p.passage) ? p.passage : chosen.id,
        options: choices,
        onChanged: (v) => setState(() {
          p.passage = v;
          wholePassage = false;
        }),
      ),
      const SizedBox(height: LabSpace.xs),
      Text(
        p.passage == dailyKey
            ? 'A different built-in passage each day, the same one all day. Today: ${chosen.title}.'
            : builtIn != null
            ? '${builtIn.blurb} · ${readingTime(chosen.text)}'
            : 'Your passage · ${readingTime(chosen.text)}',
        style: small,
      ),
      if (p.passage != dailyKey) ...[
        const SizedBox(height: LabSpace.sm),
        Text(
          chosen.text,
          maxLines: wholePassage ? null : 6,
          overflow: wholePassage ? null : TextOverflow.fade,
          style: muted,
        ),
        InlineAction(
          onPressed: () => setState(() => wholePassage = !wholePassage),
          icon: wholePassage
              ? Icons.unfold_less_rounded
              : Icons.unfold_more_rounded,
          label: wholePassage ? 'Show less' : 'Show the whole passage',
        ),
      ],
      const SizedBox(height: LabSpace.lg),
      Semantics(
        header: true,
        child: Text('Your passages', style: theme.textTheme.titleSmall),
      ),
      const SizedBox(height: LabSpace.xs),
      if (p.own.isEmpty)
        Text(
          'Add texts of your own, such as lines you want to get comfortable saying. They stay on this device.',
          style: small,
        ),
      for (final own in p.own)
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(own.title, style: theme.textTheme.bodyMedium),
                  Text(readingTime(own.text), style: muted),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Edit ${own.title}',
              onPressed: () => _edit(own),
              icon: const Icon(Icons.edit_outlined, size: 20),
            ),
            IconButton(
              tooltip: 'Delete ${own.title}',
              onPressed: () => _delete(own),
              icon: const Icon(Icons.delete_outline, size: 20),
            ),
          ],
        ),
      InlineAction(
        onPressed: p.own.length >= OwnPassage.maxCount ? null : _edit,
        icon: Icons.add_rounded,
        label: 'Add a passage',
      ),
    ];
  }

  /// One card per topic, in the app's card style, instead of loose headings.
  Widget _form(BuildContext context) {
    final theme = Theme.of(context), p = prefs!;
    const gap = SizedBox(height: LabSpace.lg);
    Widget card(String title, IconData icon, List<Widget> children) => LabCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeading(title: title, icon: icon),
          const SizedBox(height: LabSpace.md),
          ...children,
        ],
      ),
    );
    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: theme.textTheme.labelMedium!.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
    Widget view(
      String title,
      SessionDisplay mode,
      int mask, {
      required bool reading,
      required ValueChanged<SessionDisplay> onMode,
      required ValueChanged<int> onMask,
      ValueChanged<SplitPair>? onSplit,
    }) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        label(title),
        DisplaySelector(
          mode: mode,
          reading: reading,
          onChanged: onMode,
          split: p.splitPanes,
          onSplitChanged: onSplit,
        ),
        // The graph choice only matters for Custom.
        if (mode == SessionDisplay.custom) ...[
          const SizedBox(height: LabSpace.sm),
          GraphToggles(mask: mask, onChanged: onMask),
        ],
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        card('Session goal', Icons.flag_outlined, [
          Text(
            'Shows your progress toward a target length while you record. Recording never stops automatically.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: LabSpace.md),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in PracticePreferences.goalChoices)
                ChoiceChip(
                  label: Text(m == 0 ? 'No goal' : '$m min'),
                  selected: p.goalMinutes == m,
                  onSelected: (_) => setState(() => p.goalMinutes = m),
                ),
            ],
          ),
        ]),
        gap,
        card('Passages', Icons.menu_book_outlined, [
          ..._passages(context),
          const SizedBox(height: LabSpace.lg),
          LabSelect<double>(
            label: 'Reading text size',
            value: p.fontSize,
            options: const [
              (18.0, 'Small'),
              (22.0, 'Medium'),
              (28.0, 'Large'),
              (34.0, 'Extra large'),
            ],
            onChanged: (v) => setState(() => p.fontSize = v),
          ),
          const SizedBox(height: LabSpace.md),
          label('Line spacing · ${p.lineHeight.toStringAsFixed(1)}'),
          Slider(
            // Starts and ends with the fields above, not 24 px inside them.
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            value: p.lineHeight,
            min: 1.2,
            max: 2,
            divisions: 8,
            label: 'Line spacing ${p.lineHeight.toStringAsFixed(1)}',
            onChanged: (v) => setState(() => p.lineHeight = v),
          ),
        ]),
        gap,
        card('Graphs', Icons.tune_rounded, [
          view(
            'Preferred live view',
            p.liveDisplay,
            p.liveMask,
            reading: true,
            onMode: (v) => setState(() => p.liveDisplay = v),
            onMask: (v) => setState(() => p.liveMask = v),
            onSplit: (pair) => setState(() {
              p.liveDisplay = SessionDisplay.split;
              p.splitPanes = pair;
            }),
          ),
          const SizedBox(height: LabSpace.lg),
          view(
            'Preferred replay view',
            p.replayDisplay,
            p.replayMask,
            reading: false,
            onMode: (v) => setState(() => p.replayDisplay = v),
            onMask: (v) => setState(() => p.replayMask = v),
          ),
        ]),
        gap,
        card('Pitch categories', Icons.multiline_chart_rounded, [
          for (final line in [
            'Below the lower boundary: male-associated pitch',
            'From the lower boundary to just under the upper: androgynous-associated pitch',
            'The upper boundary and above: female-associated pitch',
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('•  ', style: theme.textTheme.bodySmall),
                  Expanded(child: Text(line, style: theme.textTheme.bodySmall)),
                ],
              ),
            ),
          const SizedBox(height: LabSpace.sm),
          Text(
            'The starting 145 / 175 Hz are editable conventions, not gender standards. Only reliable 65–600 Hz measurements count, and each session keeps the boundaries it was recorded with.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: LabSpace.md),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: lower,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Lower boundary (Hz)',
                  ),
                ),
              ),
              const SizedBox(width: LabSpace.md),
              Expanded(
                child: TextField(
                  controller: upper,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Upper boundary (Hz)',
                  ),
                ),
              ),
            ],
          ),
        ]),
        if (error != null) ...[
          const SizedBox(height: LabSpace.md),
          Text(error!, style: TextStyle(color: theme.colorScheme.error)),
        ],
        const SizedBox(height: LabSpace.lg),
        Wrap(
          spacing: LabSpace.sm,
          runSpacing: LabSpace.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton(
              onPressed: saving ? null : save,
              child: const Text('Save changes'),
            ),
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(context),
              child: const Text('Cancel editing'),
            ),
          ],
        ),
      ],
    );
  }
}
