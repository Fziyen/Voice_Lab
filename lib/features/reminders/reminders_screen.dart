import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../../app/analysis_widgets.dart';
import '../../app/confirm_dialog.dart';
import '../../app/design_tokens.dart';
import '../../app/lab_select.dart';
import '../routine/daily_routine.dart';
import 'reminder_models.dart';
import 'reminder_service.dart';

String _formatTime(BuildContext context, int hour, int minute) =>
    MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay(hour: hour, minute: minute),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );

/// Only Android batches alarms to save battery; other platforms don't
/// mention it (the App Store doesn't allow naming other platforms).
String _androidDelayNote() =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android
    ? ' Android may deliver them, and snoozed ones, a few minutes late to save battery.'
    : '';

int _idCounter = 0;
String _newId() =>
    '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${_idCounter++}';

Widget _page(List<Widget> children) => SingleChildScrollView(
  padding: LabSpace.page,
  child: Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 640),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  ),
);

class RemindersScreen extends StatefulWidget {
  const RemindersScreen({super.key, this.reminders, this.routineSettings});

  /// Defaults to [Reminders.instance].
  final Reminders? reminders;

  /// Whether the daily routine is on; defaults to the saved settings.
  final RoutineSettingsStore? routineSettings;
  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  late final Reminders service = widget.reminders ?? Reminders.instance;
  ReminderSettings? settings;
  bool? permission;

  /// With the routine off, Begin practice always opens a session.
  bool routineOn = true;
  String? error;
  Future<void> _saving = Future.value();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final loaded = await service.load();
    final routine = await (widget.routineSettings ?? RoutineSettingsStore())
        .load();
    bool? granted;
    if (service.notifier.supported) {
      try {
        granted = await service.notifier.permissionGranted();
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      settings = loaded;
      permission = granted;
      routineOn = routine.enabled;
    });
  }

  /// Applies [next] right away and saves in order behind earlier changes.
  void _update(ReminderSettings next) {
    setState(() {
      settings = next;
      error = null;
    });
    _saving = _saving.catchError((Object _) {}).then((_) async {
      try {
        await service.save(next);
      } catch (_) {
        if (mounted) {
          setState(
            () => error =
                'Could not save your reminders. Your changes will be lost if you leave; please retry.',
          );
        }
      }
    });
  }

  Future<void> _setEnabled(bool on) async {
    final s = settings!;
    if (!on) return _update(s.copyWith(enabled: false));
    var granted = false;
    try {
      granted = await service.notifier.requestPermission();
    } catch (_) {}
    if (!mounted) return;
    setState(() => permission = granted);
    if (!granted) {
      setState(
        () => error =
            'Voice Lab isn\'t allowed to send notifications. Turn them on for Voice Lab in $notificationSettingsPlace, then try again.',
      );
      return;
    }
    _update(
      s.copyWith(
        enabled: true,
        // A first-time switch-on starts with one sensible reminder.
        reminders: s.reminders.isEmpty
            ? [Reminder(id: _newId(), hour: 18, minute: 0)]
            : null,
      ),
    );
  }

  int _room({Reminder? replacing}) {
    final s = settings!;
    final used =
        s.weeklyCount -
        (replacing != null && replacing.enabled ? replacing.days.length : 0);
    return ReminderSettings.maxWeekly - used;
  }

  Future<void> _edit(Reminder? existing) async {
    final s = settings!;
    final initial =
        existing ??
        Reminder(
          id: _newId(),
          hour: (TimeOfDay.now().hour + 1) % 24,
          minute: 0,
        );
    final result = await Navigator.of(context).push<_EditResult>(
      MaterialPageRoute(
        builder: (_) => ReminderEditorScreen(
          initial: initial,
          isNew: existing == null,
          room: _room(replacing: existing),
        ),
      ),
    );
    if (result == null || !mounted) return;
    final others = [
      for (final r in s.reminders)
        if (r.id != initial.id) r,
    ];
    _update(
      s.copyWith(
        reminders: result.deleted ? others : [...others, result.reminder!],
      ),
    );
    if (result.deleted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Reminder deleted'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => _update(
              settings!.copyWith(reminders: [...settings!.reminders, initial]),
            ),
          ),
        ),
      );
    }
  }

  Future<void> _addSeveral() async {
    final added = await Navigator.of(context).push<List<Reminder>>(
      MaterialPageRoute(builder: (_) => AddSeveralScreen(room: _room())),
    );
    if (added == null || added.isEmpty || !mounted) return;
    _update(settings!.copyWith(reminders: [...settings!.reminders, ...added]));
  }

  void _toggle(Reminder r, bool on) {
    if (on && _room() < r.days.length) {
      setState(() => error = _limitMessage);
      return;
    }
    _update(
      settings!.copyWith(
        reminders: [
          for (final x in settings!.reminders)
            x.id == r.id ? x.copyWith(enabled: on) : x,
        ],
      ),
    );
  }

  Future<void> _clearAll() async {
    final yes = await confirmAction(
      context,
      title: 'Delete all reminders?',
      message: 'Every reminder time will be removed.',
      confirm: 'Delete all',
      destructive: true,
    );
    if (yes) _update(settings!.copyWith(reminders: const []));
  }

  Future<void> _test() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (permission != true) {
        final granted = await service.notifier.requestPermission();
        if (mounted) setState(() => permission = granted);
        if (!granted) {
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                'Notifications are off for Voice Lab. Turn them on in $notificationSettingsPlace.',
              ),
            ),
          );
          return;
        }
      }
      await service.notifier.showTest(defaultReminderMessages.first);
      messenger.showSnackBar(
        const SnackBar(content: Text('Test notification sent')),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not send a test notification.')),
      );
    }
  }

  static const _limitMessage =
      'That would be more than ${ReminderSettings.maxWeekly} reminders a week, the most your phone allows one app. Remove some times or days first.';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = settings;
    return Scaffold(
      appBar: AppBar(title: const Text('Practice reminders')),
      body: s == null
          ? const Center(child: CircularProgressIndicator())
          : !service.notifier.supported
          ? _page([LabCard(child: InfoNote(text: remindersUnavailable))])
          : _page([
              LabCard(
                padding: 4,
                child: SwitchListTile.adaptive(
                  title: const Text('Remind me to practise'),
                  subtitle: Text(
                    s.enabled
                        ? _summary(s)
                        : 'Get a gentle notification at the times you choose',
                  ),
                  value: s.enabled,
                  onChanged: _setEnabled,
                ),
              ),
              if (kIsWeb) ...[
                const SizedBox(height: LabSpace.md),
                const InfoNote(text: remindersInBrowser),
              ],
              if (s.enabled && permission == false) ...[
                const SizedBox(height: LabSpace.md),
                InfoNote(
                  icon: Icons.notifications_off_outlined,
                  color: theme.colorScheme.error,
                  text:
                      'Notifications are turned off for Voice Lab, so reminders can\'t appear. Turn them on in $notificationSettingsPlace.',
                ),
              ],
              if (error != null) ...[
                const SizedBox(height: LabSpace.md),
                Text(error!, style: TextStyle(color: theme.colorScheme.error)),
              ],
              const SizedBox(height: LabSpace.xl),
              SectionLabel(
                'Reminder times',
                trailing: s.reminders.isEmpty
                    ? null
                    : Text(
                        '${s.weeklyCount} a week',
                        style: theme.textTheme.bodySmall,
                      ),
              ),
              _timesCard(context, s),
              const SizedBox(height: LabSpace.md),
              Wrap(
                spacing: LabSpace.sm,
                runSpacing: LabSpace.sm,
                children: [
                  FilledButton.icon(
                    onPressed: () => _edit(null),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Add a time'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _addSeveral,
                    icon: const Icon(Icons.repeat_rounded),
                    label: const Text('Add several'),
                  ),
                  if (s.reminders.length > 1)
                    TextButton(
                      onPressed: _clearAll,
                      child: const Text('Delete all'),
                    ),
                ],
              ),
              const SizedBox(height: LabSpace.xl),
              const SectionLabel('Options'),
              LabCard(
                padding: 4,
                child: Column(
                  children: [
                    SwitchListTile.adaptive(
                      title: const Text('Skip days I\'ve already practised'),
                      subtitle: const Text(
                        'Once you\'ve turned on the microphone and spoken that day, its other reminders stay quiet',
                      ),
                      value: s.skipPractisedDays,
                      onChanged: (v) =>
                          _update(s.copyWith(skipPractisedDays: v)),
                    ),
                    const Divider(indent: 16, endIndent: 16),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          LabSelect<int>(
                            label: '“Remind me later” waits',
                            value: s.snoozeMinutes,
                            options: [
                              for (final m in ReminderSettings.snoozeChoices)
                                (m, m == 60 ? '1 hour' : '$m minutes'),
                            ],
                            onChanged: (v) =>
                                _update(s.copyWith(snoozeMinutes: v)),
                          ),
                          if (routineOn) ...[
                            const SizedBox(height: LabSpace.lg),
                            LabSelect<ReminderStart>(
                              label: '“Begin practice” opens',
                              value: s.beginOpens,
                              options: [
                                for (final v in ReminderStart.values)
                                  (v, v.label),
                              ],
                              onChanged: (v) =>
                                  _update(s.copyWith(beginOpens: v)),
                            ),
                          ],
                          const SizedBox(height: LabSpace.sm),
                          Text(
                            routineOn
                                ? 'Every reminder has two buttons: Remind me later shows it again after the time above, and Begin practice opens what you choose here.'
                                : 'Every reminder has two buttons: Remind me later shows it again after the time above, and Begin practice opens a practice session (the daily routine is off in Settings › Practice).',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    const Divider(indent: 16, endIndent: 16),
                    ListTile(
                      leading: const Icon(Icons.notifications_active_outlined),
                      title: const Text('Send a test notification'),
                      subtitle: const Text(
                        'See how a reminder looks and try its buttons',
                      ),
                      onTap: _test,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: LabSpace.lg),
              InfoNote(
                text:
                    'Reminders are set up on this device only; nothing is sent anywhere. Tapping one opens Home.${_androidDelayNote()}',
              ),
            ]),
    );
  }

  String _summary(ReminderSettings s) {
    final on = s.reminders.where((r) => r.enabled).length;
    if (on == 0) return 'On, but no reminder times are switched on';
    return 'On · $on ${on == 1 ? 'time' : 'times'}, ${s.weeklyCount} a week';
  }

  Widget _timesCard(BuildContext context, ReminderSettings s) {
    final theme = Theme.of(context);
    if (s.reminders.isEmpty) {
      return LabCard(
        child: Text(
          'No reminder times yet. Add one, or add several at once, such as every two hours from 9:00 to 21:00.',
          style: theme.textTheme.bodyMedium,
        ),
      );
    }
    final list = s.sorted;
    return LabCard(
      padding: 4,
      child: Column(
        children: [
          for (var i = 0; i < list.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16),
            _ReminderTile(
              reminder: list[i],
              dimmed: !s.enabled,
              onTap: () => _edit(list[i]),
              onToggle: (v) => _toggle(list[i], v),
            ),
          ],
        ],
      ),
    );
  }
}

class _ReminderTile extends StatelessWidget {
  const _ReminderTile({
    required this.reminder,
    required this.dimmed,
    required this.onTap,
    required this.onToggle,
  });
  final Reminder reminder;
  final bool dimmed;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggle;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = reminder;
    final time = _formatTime(context, r.hour, r.minute);
    final muted = dimmed || !r.enabled;
    final message = r.message.trim();
    return ListTile(
      onTap: onTap,
      title: Text(
        time,
        style: theme.textTheme.titleLarge!.copyWith(
          fontFeatures: const [FontFeature.tabularFigures()],
          color: muted ? theme.colorScheme.onSurfaceVariant : null,
        ),
      ),
      subtitle: Text(
        message.isEmpty
            ? describeDays(r.days)
            : '${describeDays(r.days)} · “$message”',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Switch.adaptive(value: r.enabled, onChanged: onToggle),
      contentPadding: const EdgeInsets.only(left: 16, right: 8),
    );
  }
}

class DayPicker extends StatelessWidget {
  const DayPicker({super.key, required this.days, required this.onChanged});
  final Set<int> days;
  final ValueChanged<Set<int>> onChanged;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (var d = 1; d <= 7; d++)
            Semantics(
              label: dayNames[d - 1],
              excludeSemantics: true,
              selected: days.contains(d),
              button: true,
              child: FilterChip(
                label: Text(dayShortNames[d - 1]),
                selected: days.contains(d),
                showCheckmark: false,
                onSelected: (on) =>
                    onChanged(on ? {...days, d} : ({...days}..remove(d))),
              ),
            ),
        ],
      ),
      const SizedBox(height: LabSpace.xs),
      Wrap(
        spacing: LabSpace.xs,
        children: [
          for (final (label, preset) in const [
            ('Every day', allDays),
            ('Weekdays', weekdays),
            ('Weekends', weekendDays),
          ])
            TextButton(
              onPressed: () => onChanged({...preset}),
              child: Text(label),
            ),
        ],
      ),
    ],
  );
}

class _TimeField extends StatelessWidget {
  const _TimeField({
    required this.label,
    required this.minuteOfDay,
    required this.onChanged,
  });
  final String label;
  final int minuteOfDay;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) {
    final hour = minuteOfDay ~/ 60, minute = minuteOfDay % 60;
    final time = _formatTime(context, hour, minute);
    return Semantics(
      button: true,
      label: '$label, $time',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(LabRadius.control),
        onTap: () async {
          final picked = await showTimePicker(
            context: context,
            helpText: label,
            initialTime: TimeOfDay(hour: hour, minute: minute),
          );
          if (picked != null) onChanged(picked.hour * 60 + picked.minute);
        },
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            suffixIcon: const Icon(Icons.schedule_rounded),
          ),
          child: Text(
            time,
            style: Theme.of(context).textTheme.titleLarge!.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}

class _EditResult {
  const _EditResult.saved(Reminder this.reminder) : deleted = false;
  const _EditResult.deleted() : reminder = null, deleted = true;
  final Reminder? reminder;
  final bool deleted;
}

class ReminderEditorScreen extends StatefulWidget {
  const ReminderEditorScreen({
    super.key,
    required this.initial,
    required this.isNew,
    required this.room,
  });
  final Reminder initial;
  final bool isNew;

  /// Weekly notifications still available for this reminder.
  final int room;
  @override
  State<ReminderEditorScreen> createState() => _ReminderEditorScreenState();
}

class _ReminderEditorScreenState extends State<ReminderEditorScreen> {
  late int minuteOfDay = widget.initial.minuteOfDay;
  late Set<int> days = {...widget.initial.days};
  late final message = TextEditingController(text: widget.initial.message);
  String? error;

  @override
  void dispose() {
    message.dispose();
    super.dispose();
  }

  void _save() {
    if (days.isEmpty) {
      setState(() => error = 'Choose at least one day.');
      return;
    }
    if (widget.initial.enabled && days.length > widget.room) {
      setState(
        () => error =
            'Only ${widget.room} more weekly reminders fit (${ReminderSettings.maxWeekly} is the most your phone allows one app). Choose fewer days.',
      );
      return;
    }
    Navigator.pop(
      context,
      _EditResult.saved(
        widget.initial.copyWith(
          hour: minuteOfDay ~/ 60,
          minute: minuteOfDay % 60,
          days: days,
          message: message.text.trim(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isNew ? 'New reminder' : 'Edit reminder'),
        actions: [
          if (!widget.isNew)
            IconButton(
              tooltip: 'Delete reminder',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () =>
                  Navigator.pop(context, const _EditResult.deleted()),
            ),
        ],
      ),
      body: _page([
        LabCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _TimeField(
                label: 'Time',
                minuteOfDay: minuteOfDay,
                onChanged: (v) => setState(() => minuteOfDay = v),
              ),
              const SizedBox(height: LabSpace.xl),
              Text('Repeat on', style: theme.textTheme.titleSmall),
              const SizedBox(height: LabSpace.sm),
              DayPicker(
                days: days,
                onChanged: (v) => setState(() {
                  days = v;
                  error = null;
                }),
              ),
              const SizedBox(height: LabSpace.lg),
              TextField(
                controller: message,
                maxLength: Reminder.maxMessageLength,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: 'Message (optional)',
                  hintText: defaultReminderMessages.first,
                ),
              ),
              Text(
                'Leave it empty for a short, friendly built-in message.',
                style: theme.textTheme.bodySmall,
              ),
              if (error != null) ...[
                const SizedBox(height: LabSpace.md),
                Text(error!, style: TextStyle(color: theme.colorScheme.error)),
              ],
            ],
          ),
        ),
        const SizedBox(height: LabSpace.lg),
        Wrap(
          spacing: LabSpace.sm,
          runSpacing: LabSpace.sm,
          children: [
            FilledButton(
              onPressed: _save,
              child: Text(widget.isNew ? 'Add reminder' : 'Save'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ]),
    );
  }
}

class AddSeveralScreen extends StatefulWidget {
  const AddSeveralScreen({super.key, required this.room});
  final int room;
  @override
  State<AddSeveralScreen> createState() => _AddSeveralScreenState();
}

class _AddSeveralScreenState extends State<AddSeveralScreen> {
  int start = 9 * 60, end = 21 * 60, interval = 120;
  Set<int> days = {...allDays};
  static const intervals = [
    (30, 'Every 30 minutes'),
    (60, 'Every hour'),
    (90, 'Every 1½ hours'),
    (120, 'Every 2 hours'),
    (180, 'Every 3 hours'),
    (240, 'Every 4 hours'),
    (360, 'Every 6 hours'),
  ];

  List<int> get times => timesBetween(start, end, interval);

  String? get problem {
    if (end < start) return 'The last reminder must be after the first.';
    if (days.isEmpty) return 'Choose at least one day.';
    final needed = times.length * days.length;
    if (needed > widget.room) {
      return 'This needs $needed weekly reminders but only ${widget.room} more fit '
          '(${ReminderSettings.maxWeekly} is the most your phone allows one app). '
          'Choose a longer gap, a shorter span or fewer days.';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final list = times;
    final issue = problem;
    return Scaffold(
      appBar: AppBar(title: const Text('Add several reminders')),
      body: _page([
        LabCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _TimeField(
                      label: 'From',
                      minuteOfDay: start,
                      onChanged: (v) => setState(() => start = v),
                    ),
                  ),
                  const SizedBox(width: LabSpace.md),
                  Expanded(
                    child: _TimeField(
                      label: 'Until',
                      minuteOfDay: end,
                      onChanged: (v) => setState(() => end = v),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: LabSpace.lg),
              LabSelect<int>(
                label: 'How often',
                value: interval,
                options: intervals,
                onChanged: (v) => setState(() => interval = v),
              ),
              const SizedBox(height: LabSpace.xl),
              Text('Repeat on', style: theme.textTheme.titleSmall),
              const SizedBox(height: LabSpace.sm),
              DayPicker(days: days, onChanged: (v) => setState(() => days = v)),
              const SizedBox(height: LabSpace.lg),
              if (issue != null)
                Text(issue, style: TextStyle(color: theme.colorScheme.error))
              else
                Text(
                  '${list.length} ${list.length == 1 ? 'reminder' : 'reminders'}, '
                  '${describeDays(days).toLowerCase()}: '
                  '${list.map((m) => _formatTime(context, m ~/ 60, m % 60)).join(', ')}',
                  style: theme.textTheme.bodyMedium,
                ),
            ],
          ),
        ),
        const SizedBox(height: LabSpace.lg),
        Wrap(
          spacing: LabSpace.sm,
          runSpacing: LabSpace.sm,
          children: [
            FilledButton(
              onPressed: issue != null || list.isEmpty
                  ? null
                  : () => Navigator.pop(context, [
                      for (final m in list)
                        Reminder(
                          id: _newId(),
                          hour: m ~/ 60,
                          minute: m % 60,
                          days: {...days},
                        ),
                    ]),
              child: Text(
                list.isEmpty || issue != null
                    ? 'Add reminders'
                    : 'Add ${list.length} ${list.length == 1 ? 'reminder' : 'reminders'}',
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ]),
    );
  }
}
