import 'package:flutter/material.dart';

import '../../app/analysis_widgets.dart';
import '../../app/confirm_dialog.dart';
import '../../app/design_tokens.dart';
import '../../app/lab_select.dart';
import 'practice_preferences.dart';
import 'session_graphs.dart';
import 'session_models.dart';

class PracticeSettingsScreen extends StatefulWidget {
  const PracticeSettingsScreen({super.key, this.loadPreferences});

  /// For tests; defaults to the saved practice preferences.
  final Future<PracticePreferences> Function()? loadPreferences;
  @override
  State<PracticeSettingsScreen> createState() => _PracticeSettingsScreenState();
}

class _PracticeSettingsScreenState extends State<PracticeSettingsScreen> {
  final text = TextEditingController(),
      lower = TextEditingController(),
      upper = TextEditingController();
  PracticePreferences? prefs;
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
          defaultText = await PracticePreferences.defaultText();
      if (!mounted) return;
      text.text = p.text ?? defaultText;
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
          'This resets your custom passage, reading appearance, graph choices and future pitch category boundaries. Recordings and their original boundaries are kept.',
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
      prefs!.text = text.text.trim().isEmpty ? null : text.text;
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

  @override
  void dispose() {
    text.dispose();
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
        card('Practice text', Icons.menu_book_outlined, [
          TextField(
            controller: text,
            minLines: 6,
            // Scrolls inside the box instead of making the page very long.
            maxLines: 12,
            decoration: const InputDecoration(
              labelText: 'Reading passage',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: LabSpace.xs),
          InlineAction(
            onPressed: saving
                ? null
                : () async {
                    final original = await PracticePreferences.defaultText();
                    if (mounted) setState(() => text.text = original);
                  },
            icon: Icons.restore_rounded,
            label: 'Restore default Rainbow Passage',
          ),
          Text(
            'Empty text uses the bundled Rainbow Passage. The original asset is preserved.',
            style: theme.textTheme.bodySmall,
          ),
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
