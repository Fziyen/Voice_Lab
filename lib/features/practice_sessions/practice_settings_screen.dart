import 'package:flutter/material.dart';
import '../../app/lab_select.dart';
import 'practice_preferences.dart';
import 'session_models.dart';
import 'session_graphs.dart';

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
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Restore practice preferences?'),
        content: const Text(
          'This resets your custom passage, reading appearance, graph choices and future pitch category boundaries. Recordings and their original boundaries are kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (yes != true) return;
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
            padding: const EdgeInsets.all(24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 800),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('Session goal', style: TextStyle(fontSize: 22)),
                    const SizedBox(height: 4),
                    const Text(
                      'Shows your progress toward a target length while you record. Recording never stops automatically.',
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final m in PracticePreferences.goalChoices)
                          ChoiceChip(
                            label: Text(m == 0 ? 'No goal' : '$m min'),
                            selected: prefs!.goalMinutes == m,
                            onSelected: (_) =>
                                setState(() => prefs!.goalMinutes = m),
                          ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    const Text('Practice text', style: TextStyle(fontSize: 22)),
                    const SizedBox(height: 12),
                    TextField(
                      controller: text,
                      minLines: 8,
                      maxLines: null,
                      decoration: const InputDecoration(
                        labelText: 'Reading passage',
                        alignLabelWithHint: true,
                      ),
                    ),
                    OutlinedButton(
                      onPressed: saving
                          ? null
                          : () async {
                              final original =
                                  await PracticePreferences.defaultText();
                              if (mounted) setState(() => text.text = original);
                            },
                      child: const Text('Restore default Rainbow Passage'),
                    ),
                    const Text(
                      'Empty text uses the bundled Rainbow Passage. The original asset is preserved.',
                    ),
                    const SizedBox(height: 24),
                    const Text('Preferred live view'),
                    DisplaySelector(
                      mode: prefs!.liveDisplay,
                      onChanged: (v) => setState(() => prefs!.liveDisplay = v),
                    ),
                    GraphToggles(
                      mask: prefs!.liveMask,
                      onChanged: (v) => setState(() => prefs!.liveMask = v),
                    ),
                    const SizedBox(height: 16),
                    const Text('Preferred replay view'),
                    DisplaySelector(
                      mode: prefs!.replayDisplay,
                      reading: false,
                      onChanged: (v) =>
                          setState(() => prefs!.replayDisplay = v),
                    ),
                    GraphToggles(
                      mask: prefs!.replayMask,
                      onChanged: (v) => setState(() => prefs!.replayMask = v),
                    ),
                    const SizedBox(height: 24),
                    const Text(
                      'Pitch categories',
                      style: TextStyle(fontSize: 22),
                    ),
                    const Text(
                      'Starting boundaries 145 / 175 Hz are inherited editable UI conventions, not universal gender standards. Below lower: male-associated pitch; lower inclusive to upper exclusive: androgynous-associated pitch; upper and above: female-associated pitch. Only reliable 65–600 Hz measurements are counted. Sessions freeze these settings.',
                    ),
                    TextField(
                      controller: lower,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Lower category boundary (Hz)',
                      ),
                    ),
                    TextField(
                      controller: upper,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Upper category boundary (Hz)',
                      ),
                    ),
                    LabSelect<double>(
                      label: 'Reading text size',
                      value: prefs!.fontSize,
                      options: const [
                        (18.0, 'Small'),
                        (22.0, 'Medium'),
                        (28.0, 'Large'),
                        (34.0, 'Extra large'),
                      ],
                      onChanged: (v) => setState(() => prefs!.fontSize = v),
                    ),
                    Slider(
                      value: prefs!.lineHeight,
                      min: 1.2,
                      max: 2,
                      divisions: 8,
                      label:
                          'Line spacing ${prefs!.lineHeight.toStringAsFixed(1)}',
                      onChanged: (v) => setState(() => prefs!.lineHeight = v),
                    ),
                    if (error != null)
                      Text(
                        error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    Wrap(
                      spacing: 16,
                      children: [
                        FilledButton(
                          onPressed: saving ? null : save,
                          child: const Text('Save changes'),
                        ),
                        TextButton(
                          onPressed: saving
                              ? null
                              : () => Navigator.pop(context),
                          child: const Text('Cancel editing'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
  );
}
