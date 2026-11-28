/// Practice reminders: what the user chose, and the weekly notifications
/// that choice turns into. Pure Dart so the planning can be tested without a
/// device or the notification plugin.
library;

/// Days use [DateTime.monday] (1) … [DateTime.sunday] (7).
const allDays = {1, 2, 3, 4, 5, 6, 7};
const weekdays = {1, 2, 3, 4, 5};
const weekendDays = {6, 7};
const dayShortNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const dayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// Used when a reminder has no message of its own. Rotated across times and
/// days so a busy schedule doesn't repeat the same line all day.
const defaultReminderMessages = [
  'Time for a few minutes of voice practice.',
  'A short practice session keeps your streak going.',
  'Warm up gently and see where your pitch is today.',
  'Your voice practice is ready whenever you are.',
];

/// "Every day", "Weekdays", "Weekends", or "Mon, Wed, Fri".
String describeDays(Set<int> days) {
  if (days.length == 7) return 'Every day';
  if (days.length == 5 && days.containsAll(weekdays)) return 'Weekdays';
  if (days.length == 2 && days.containsAll(weekendDays)) return 'Weekends';
  if (days.isEmpty) return 'No days';
  return [
    for (final d in days.toList()..sort()) dayShortNames[d - 1],
  ].join(', ');
}

class Reminder {
  const Reminder({
    required this.id,
    required this.hour,
    required this.minute,
    this.days = allDays,
    this.enabled = true,
    this.message = '',
  });

  final String id;
  final int hour, minute;
  final Set<int> days;
  final bool enabled;

  /// Optional text shown instead of the built-in messages.
  final String message;

  static const maxMessageLength = 120;

  int get minuteOfDay => hour * 60 + minute;

  Reminder copyWith({
    int? hour,
    int? minute,
    Set<int>? days,
    bool? enabled,
    String? message,
  }) => Reminder(
    id: id,
    hour: hour ?? this.hour,
    minute: minute ?? this.minute,
    days: days ?? this.days,
    enabled: enabled ?? this.enabled,
    message: message ?? this.message,
  );

  Map<String, Object> toJson() => {
    'id': id,
    'hour': hour,
    'minute': minute,
    'days': days.toList()..sort(),
    'enabled': enabled,
    'message': message,
  };

  /// Returns null for anything malformed rather than throwing.
  static Reminder? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'], hour = j['hour'], minute = j['minute'];
    if (id is! String || hour is! int || minute is! int) return null;
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
    final days = <int>{
      if (j['days'] is List)
        for (final d in j['days'] as List)
          if (d is int && d >= 1 && d <= 7) d,
    };
    if (days.isEmpty) return null;
    final message = j['message'] is String ? j['message'] as String : '';
    return Reminder(
      id: id,
      hour: hour,
      minute: minute,
      days: days,
      enabled: j['enabled'] is bool ? j['enabled'] as bool : true,
      message: message.length > maxMessageLength
          ? message.substring(0, maxMessageLength)
          : message,
    );
  }
}

class ReminderSettings {
  const ReminderSettings({
    this.enabled = false,
    this.reminders = const [],
    this.skipPractisedDays = true,
    this.snoozeMinutes = defaultSnoozeMinutes,
  });

  /// How long *Remind me later* waits before showing a reminder again.
  final int snoozeMinutes;
  static const defaultSnoozeMinutes = 15;
  static const snoozeChoices = [5, 10, 15, 20, 30, 45, 60];

  /// Master switch. Reminders are kept while it's off.
  final bool enabled;
  final List<Reminder> reminders;

  /// Once a practice recording exists for today, today's remaining
  /// reminders stay quiet.
  final bool skipPractisedDays;

  /// iOS keeps at most 64 pending notifications per app; a little headroom
  /// is left for the test notification.
  static const maxWeekly = 60;

  /// How many weekly notifications the switched-on reminders need.
  int get weeklyCount => reminders
      .where((r) => r.enabled)
      .fold(0, (sum, r) => sum + r.days.length);

  /// Reminders sorted by time of day, for display.
  List<Reminder> get sorted =>
      [...reminders]..sort((a, b) => a.minuteOfDay.compareTo(b.minuteOfDay));

  ReminderSettings copyWith({
    bool? enabled,
    List<Reminder>? reminders,
    bool? skipPractisedDays,
    int? snoozeMinutes,
  }) => ReminderSettings(
    enabled: enabled ?? this.enabled,
    reminders: reminders ?? this.reminders,
    skipPractisedDays: skipPractisedDays ?? this.skipPractisedDays,
    snoozeMinutes: snoozeMinutes ?? this.snoozeMinutes,
  );

  Map<String, Object> toJson() => {
    'version': 1,
    'enabled': enabled,
    'skipPractisedDays': skipPractisedDays,
    'snoozeMinutes': snoozeMinutes,
    'reminders': [for (final r in reminders) r.toJson()],
  };

  /// Unknown or damaged data falls back to defaults instead of throwing.
  static ReminderSettings fromJson(Object? j) {
    if (j is! Map || j['version'] != 1) return const ReminderSettings();
    final ids = <String>{};
    return ReminderSettings(
      enabled: j['enabled'] == true,
      skipPractisedDays: j['skipPractisedDays'] is bool
          ? j['skipPractisedDays'] as bool
          : true,
      // Older saves have no snooze time; unknown values fall back too.
      snoozeMinutes: snoozeChoices.contains(j['snoozeMinutes'])
          ? j['snoozeMinutes'] as int
          : defaultSnoozeMinutes,
      reminders: [
        if (j['reminders'] is List)
          for (final r in (j['reminders'] as List).map(Reminder.fromJson))
            if (r != null && ids.add(r.id)) r,
      ],
    );
  }
}

/// One weekly notification: shown first at [first], then every week on
/// [weekday] at [hour]:[minute].
class PlannedReminder {
  const PlannedReminder({
    required this.id,
    required this.weekday,
    required this.hour,
    required this.minute,
    required this.first,
    required this.body,
  });
  final int id, weekday, hour, minute;
  final DateTime first;
  final String body;
}

/// The next time [weekday] at [hour]:[minute] comes round strictly after
/// [now]. Built from calendar fields, so daylight-saving changes keep the
/// clock time. With [skipToday], an occurrence later today moves a week on.
DateTime nextOccurrence(
  DateTime now,
  int weekday,
  int hour,
  int minute, {
  bool skipToday = false,
}) {
  for (var k = 0; k < 15; k++) {
    final d = DateTime(now.year, now.month, now.day + k, hour, minute);
    if (d.weekday != weekday || !d.isAfter(now)) continue;
    if (skipToday && k == 0) continue;
    return d;
  }
  throw StateError('unreachable');
}

/// Turns [settings] into weekly notifications. Nothing is planned while the
/// master switch is off. Two reminders at the same time on the same day
/// produce one notification.
List<PlannedReminder> planReminders(
  ReminderSettings settings,
  DateTime now, {
  bool practisedToday = false,
}) {
  if (!settings.enabled) return const [];
  final skip = settings.skipPractisedDays && practisedToday;
  final seen = <int>{};
  final out = <PlannedReminder>[];
  final active = settings.sorted.where((r) => r.enabled).toList();
  for (var i = 0; i < active.length; i++) {
    final r = active[i];
    for (final day in r.days.toList()..sort()) {
      final slot = day * 1440 + r.minuteOfDay;
      if (!seen.add(slot)) continue;
      if (out.length >= ReminderSettings.maxWeekly) return out;
      final custom = r.message.trim();
      out.add(
        PlannedReminder(
          id: slot, // Unique per weekday and minute, stable across rebuilds.
          weekday: day,
          hour: r.hour,
          minute: r.minute,
          first: nextOccurrence(
            now,
            day,
            r.hour,
            r.minute,
            skipToday: skip && day == now.weekday,
          ),
          body: custom.isNotEmpty
              ? custom
              : defaultReminderMessages[(i + day) %
                    defaultReminderMessages.length],
        ),
      );
    }
  }
  return out;
}

/// Times from [startMinute] to [endMinute] (inclusive, minutes after
/// midnight) every [intervalMinutes]. Used by "Add several".
List<int> timesBetween(int startMinute, int endMinute, int intervalMinutes) {
  if (intervalMinutes <= 0 || endMinute < startMinute) return const [];
  return [for (var m = startMinute; m <= endMinute; m += intervalMinutes) m];
}
