import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/design_tokens.dart';
import 'daily_routine.dart';

String _describe(RoutinePart part) => switch (part) {
  RoutinePart.warmUp => 'Humming and lip trills',
  RoutinePart.glides => 'Slides up and down along a pitch line',
  RoutinePart.pitchMatch => 'Hear a note, then sing it back',
  RoutinePart.findPitch => 'Counting and short phrases',
  RoutinePart.vowels => 'Held vowels with live formants',
  RoutinePart.resonance => 'A brighter or darker sound',
  RoutinePart.reading => 'A recorded reading, saved to History',
};

/// The routine's length and steps, on the routine's settings page.
class RoutineOptions extends StatelessWidget {
  const RoutineOptions({
    super.key,
    required this.settings,
    required this.onChanged,
  });
  final RoutineSettings settings;
  final ValueChanged<RoutineSettings> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = settings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Length', style: theme.textTheme.titleSmall),
        const SizedBox(height: LabSpace.sm),
        SegmentedButton<RoutineLength>(
          showSelectedIcon: false,
          expandedInsets: EdgeInsets.zero,
          // Two-line segments need more than the default 40 px to breathe.
          style: SegmentedButton.styleFrom(
            padding: const EdgeInsets.symmetric(
              horizontal: LabSpace.sm,
              vertical: LabSpace.sm,
            ),
          ),
          segments: [
            for (final l in RoutineLength.values)
              ButtonSegment(
                value: l,
                // Large text shrinks the label rather than breaking a word.
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text.rich(
                    TextSpan(
                      text: l.label,
                      children: [
                        TextSpan(
                          text: '\n${l.minutes} min',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                    textAlign: TextAlign.center,
                    softWrap: false,
                  ),
                ),
              ),
          ],
          selected: {s.length},
          onSelectionChanged: (v) => onChanged(s.copyWith(length: v.single)),
        ),
        const SizedBox(height: LabSpace.sm),
        Text(
          'With these steps: about ${s.minutes} min. Each step’s timer runs only while the microphone listens.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: LabSpace.lg),
        Text('Steps', style: theme.textTheme.titleSmall),
        for (final part in RoutinePart.values) _part(part),
        Text(
          s.parts.contains(RoutinePart.reading)
              ? 'Steps run in this order. At least one stays on.'
              : 'Steps run in this order. At least one stays on. Without the reading, the routine ends after the last step and nothing is recorded.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _part(RoutinePart part) {
    final s = settings, on = s.parts.contains(part);
    return CheckboxListTile.adaptive(
      contentPadding: EdgeInsets.zero,
      value: on,
      title: Text(part.extra ? '${part.title} (extra)' : part.title),
      subtitle: Text(
        '${_describe(part)} · ${routineDuration(part.seconds(s.length))}',
      ),
      onChanged: on && s.parts.length == 1
          ? null
          : (v) => onChanged(s.withPart(part, v ?? false)),
    );
  }
}

/// Loads routine settings, applies changes at once and saves them in order.
mixin _RoutineSettingsState<T extends StatefulWidget> on State<T> {
  RoutineSettingsStore get store;
  RoutineSettings? settings;
  bool saveFailed = false;
  Future<void> _saving = Future.value();

  void loadSettings(RoutineSettings? initial) {
    settings = initial;
    if (initial != null) return;
    unawaited(
      store.load().then((value) {
        if (mounted) setState(() => settings ??= value);
      }),
    );
  }

  void changed(RoutineSettings next) {}

  void change(RoutineSettings next) {
    if (next == settings) return;
    setState(() => settings = next);
    changed(next);
    _saving = _saving.then((_) async {
      try {
        await store.save(next);
        if (mounted && saveFailed) setState(() => saveFailed = false);
      } catch (_) {
        if (mounted) setState(() => saveFailed = true);
      }
    });
  }

  Widget saveError(BuildContext context) => Text(
    'These choices couldn’t be saved on this device. They apply until you close the app.',
    style: TextStyle(color: Theme.of(context).colorScheme.error),
  );
}

/// The routine's own settings page. From Settings it's "Daily routine",
/// with the on/off switch and, while on, the length and steps; from the
/// routine it's "Adjust routine", with just the length and steps. Changes
/// are saved at once.
class RoutineSettingsScreen extends StatefulWidget {
  const RoutineSettingsScreen({
    super.key,
    this.initial,
    this.store,
    this.onChanged,
    this.showSwitch = false,
  });

  /// The current settings; loaded from [store] when null.
  final RoutineSettings? initial;
  final RoutineSettingsStore? store;
  final ValueChanged<RoutineSettings>? onChanged;

  /// Opened from Settings: show the Daily routine switch.
  final bool showSwitch;

  @override
  State<RoutineSettingsScreen> createState() => _RoutineSettingsScreenState();
}

class _RoutineSettingsScreenState extends State<RoutineSettingsScreen>
    with _RoutineSettingsState {
  @override
  late final store = widget.store ?? RoutineSettingsStore();

  @override
  void initState() {
    super.initState();
    loadSettings(widget.initial);
  }

  @override
  void changed(RoutineSettings next) => widget.onChanged?.call(next);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = settings;
    final on = s != null && (s.enabled || !widget.showSwitch);
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.showSwitch ? 'Daily routine' : 'Adjust routine'),
      ),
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
                        if (widget.showSwitch) ...[
                          Card(
                            clipBehavior: Clip.antiAlias,
                            child: SwitchListTile.adaptive(
                              secondary: const Icon(
                                Icons.self_improvement_rounded,
                              ),
                              title: const Text('Daily routine'),
                              subtitle: Text(
                                s.enabled
                                    ? 'A guided practice on Home, about ${s.minutes} min'
                                    : 'Off: hidden from Home and reminders',
                              ),
                              value: s.enabled,
                              onChanged: (v) => change(s.copyWith(enabled: v)),
                            ),
                          ),
                          const SizedBox(height: LabSpace.md),
                        ],
                        AnimatedSwitcher(
                          duration: reduced
                              ? Duration.zero
                              : const Duration(milliseconds: 220),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          transitionBuilder: (child, animation) =>
                              SizeTransition(
                                sizeFactor: animation,
                                alignment: AlignmentDirectional.topStart,
                                child: FadeTransition(
                                  opacity: animation,
                                  child: child,
                                ),
                              ),
                          layoutBuilder: (current, previous) => Stack(
                            alignment: Alignment.topCenter,
                            children: [...previous, ?current],
                          ),
                          child: on
                              ? Card(
                                  key: const ValueKey('routine-options'),
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      16,
                                      16,
                                      16,
                                      14,
                                    ),
                                    child: RoutineOptions(
                                      settings: s,
                                      onChanged: change,
                                    ),
                                  ),
                                )
                              : Padding(
                                  key: const ValueKey('routine-off'),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                  child: Text(
                                    'Turn it on for a guided practice of about 5 to 12 minutes, one step at a time. While it’s off, it’s hidden from Home, and Begin practice on reminders opens a practice session.',
                                    style: theme.textTheme.bodyMedium,
                                  ),
                                ),
                        ),
                        if (saveFailed) ...[
                          const SizedBox(height: LabSpace.md),
                          saveError(context),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

/// Settings › Practice: a Daily routine row that opens the routine's own
/// page, and the weekly listen-back switch.
class RoutineSettingsSection extends StatefulWidget {
  const RoutineSettingsSection({super.key, this.store});
  final RoutineSettingsStore? store;

  @override
  State<RoutineSettingsSection> createState() => _RoutineSettingsSectionState();
}

class _RoutineSettingsSectionState extends State<RoutineSettingsSection>
    with _RoutineSettingsState {
  @override
  late final store = widget.store ?? RoutineSettingsStore();

  @override
  void initState() {
    super.initState();
    loadSettings(null);
    // Follows changes made on the routine's page.
    RoutineSettingsStore.saved.addListener(_reload);
  }

  @override
  void dispose() {
    RoutineSettingsStore.saved.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    final value = await store.load();
    if (mounted) setState(() => settings = value);
  }

  void open() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => RoutineSettingsScreen(
        initial: settings,
        store: store,
        showSwitch: true,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = settings ?? const RoutineSettings();
    final loaded = settings != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          leading: const Icon(Icons.self_improvement_rounded),
          title: const Text('Daily routine'),
          subtitle: Text(
            !loaded
                ? 'Length and steps'
                : s.enabled
                ? 'On · about ${s.minutes} min'
                : 'Off',
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: loaded ? open : null,
        ),
        const Divider(indent: 56),
        SwitchListTile.adaptive(
          secondary: const Icon(Icons.hearing_rounded),
          title: const Text('Weekly listen-back'),
          subtitle: const Text(
            'Once a week, Home suggests hearing a recent session next to one from about a month earlier',
          ),
          value: s.listenBack,
          onChanged: loaded ? (v) => change(s.copyWith(listenBack: v)) : null,
        ),
        if (saveFailed)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: saveError(context),
          ),
      ],
    );
  }
}
