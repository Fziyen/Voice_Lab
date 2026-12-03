import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/analysis_widgets.dart';
import '../../app/design_tokens.dart';
import 'daily_routine.dart';

/// Choose the routine's length and steps, and whether Home suggests
/// listening back once a week. Changes are saved at once.
class RoutineSettingsScreen extends StatefulWidget {
  const RoutineSettingsScreen({
    super.key,
    this.initial,
    this.store,
    this.onChanged,
  });

  /// The current settings; loaded from [store] when null.
  final RoutineSettings? initial;
  final RoutineSettingsStore? store;
  final ValueChanged<RoutineSettings>? onChanged;

  static String describe(RoutinePart part) => switch (part) {
    RoutinePart.warmUp => 'Humming and lip trills',
    RoutinePart.glides => 'Slow slides from low to high',
    RoutinePart.pitchMatch => 'Hear a note, then sing it back',
    RoutinePart.findPitch => 'Counting and short phrases',
    RoutinePart.vowels => 'Held vowels with live formants',
    RoutinePart.resonance => 'A brighter or darker sound',
    RoutinePart.reading => 'A recorded reading, saved to History',
  };

  @override
  State<RoutineSettingsScreen> createState() => _RoutineSettingsScreenState();
}

class _RoutineSettingsScreenState extends State<RoutineSettingsScreen> {
  late final store = widget.store ?? RoutineSettingsStore();
  late RoutineSettings? settings = widget.initial;
  bool saveFailed = false;

  @override
  void initState() {
    super.initState();
    if (settings == null) {
      unawaited(
        store.load().then((value) {
          if (mounted) setState(() => settings = value);
        }),
      );
    }
  }

  Future<void> change(RoutineSettings next) async {
    if (next == settings) return;
    setState(() => settings = next);
    widget.onChanged?.call(next);
    try {
      await store.save(next);
      if (mounted && saveFailed) setState(() => saveFailed = false);
    } catch (_) {
      if (mounted) setState(() => saveFailed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = settings;
    return Scaffold(
      appBar: AppBar(title: const Text('Adjust routine')),
      body: s == null
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: SingleChildScrollView(
                padding: LabSpace.page,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SectionLabel('Length'),
                        SegmentedButton<RoutineLength>(
                          showSelectedIcon: false,
                          expandedInsets: EdgeInsets.zero,
                          segments: [
                            for (final l in RoutineLength.values)
                              ButtonSegment(
                                value: l,
                                label: Text(
                                  '${l.label}\n${l.minutes} min',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                          ],
                          selected: {s.length},
                          onSelectionChanged: (v) =>
                              change(s.copyWith(length: v.single)),
                        ),
                        const SizedBox(height: LabSpace.sm),
                        Text(
                          'With these steps: about ${s.minutes} min. Each step’s timer runs only while the microphone listens.',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: LabSpace.xl),
                        const SectionLabel('Steps'),
                        Card(
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            children: [
                              for (final part in RoutinePart.values)
                                _part(s, part),
                            ],
                          ),
                        ),
                        const SizedBox(height: LabSpace.sm),
                        Text(
                          s.parts.contains(RoutinePart.reading)
                              ? 'Steps run in this order. At least one stays on.'
                              : 'Steps run in this order. At least one stays on. Without the reading, the routine ends after the last step and nothing is recorded.',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: LabSpace.xl),
                        const SectionLabel('Listening back'),
                        Card(
                          clipBehavior: Clip.antiAlias,
                          child: SwitchListTile.adaptive(
                            title: const Text('Weekly listen-back on Home'),
                            subtitle: const Text(
                              'Once a week, suggests hearing a reading from this week next to one from about a month earlier',
                            ),
                            value: s.listenBack,
                            onChanged: (v) => change(s.copyWith(listenBack: v)),
                          ),
                        ),
                        if (saveFailed) ...[
                          const SizedBox(height: LabSpace.md),
                          Text(
                            'These choices couldn’t be saved on this device. They apply until you close the app.',
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }

  Widget _part(RoutineSettings s, RoutinePart part) {
    final on = s.parts.contains(part);
    final onlyOne = on && s.parts.length == 1;
    return CheckboxListTile.adaptive(
      value: on,
      title: Text(part.extra ? '${part.title} (extra)' : part.title),
      subtitle: Text(
        '${RoutineSettingsScreen.describe(part)} · ${routineDuration(part.seconds(s.length))}',
      ),
      onChanged: onlyOne ? null : (v) => change(s.withPart(part, v ?? false)),
    );
  }
}
