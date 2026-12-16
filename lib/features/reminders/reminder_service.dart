import 'dart:async';
import 'dart:convert';
import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../practice_sessions/practice_log.dart';
import 'browser_reminders.dart';
import 'reminder_models.dart';

enum ReminderAction {
  /// Tapped the notification itself: opens Home.
  open,

  /// The Start button: opens a new practice session.
  start,

  /// Remind me later: shows it again after the snooze time, without opening the app.
  snooze,
}

/// Where notifications are turned back on.
String get notificationSettingsPlace => kIsWeb
    ? 'your browser\'s settings for this site'
    : 'your device\'s Settings app';

/// Why there are no reminders here.
String get remindersUnavailable => kIsWeb
    ? 'This browser can\'t show notifications. On iPhone and iPad, add Voice Lab to your Home Screen and open it from there.'
    : 'Practice reminders are available on Android, iPhone, iPad and Mac.';

/// Browsers show a reminder only while the app runs (see
/// BrowserReminderNotifier).
const remindersInBrowser =
    'In a browser, reminders arrive while Voice Lab is open in a tab. The tab can stay in the background.';

class ReminderResponse {
  const ReminderResponse(this.action, this.body);
  final ReminderAction action;

  final String body;
}

abstract class ReminderNotifier {
  bool get supported;

  /// [onResponse] runs on taps while the app is running. Returns the reminder
  /// that launched the app, if any.
  Future<ReminderResponse?> initialize(
    void Function(ReminderResponse) onResponse,
  );

  Future<bool> requestPermission();

  /// Null when the platform can't say.
  Future<bool?> permissionGranted();

  /// Replaces every pending reminder with [plan]. A snoozed reminder is
  /// kept unless [clearSnooze].
  Future<void> replaceAll(List<PlannedReminder> plan, {bool clearSnooze});

  /// Shows [body] again after [delay]; replaces any earlier snooze.
  Future<void> snooze(String body, Duration delay);

  Future<void> showTest(String body);
}

/// Handles Remind me later in a background isolate. Must be top-level.
@pragma('vm:entry-point')
Future<void> reminderActionInBackground(NotificationResponse response) async {
  final r = LocalReminderNotifier.decode(response);
  if (r?.action != ReminderAction.snooze) return;
  DartPluginRegistrant.ensureInitialized();
  try {
    final notifier = LocalReminderNotifier();
    await notifier.initialize((_) {});
    await Reminders(notifier: notifier).snooze(r!.body);
  } catch (e) {
    debugPrint('Could not snooze reminder: $e');
  }
}

class Reminders {
  Reminders({
    ReminderNotifier? notifier,
    Future<bool> Function(DateTime now)? practisedOn,
    this.read,
    this.write,
    DateTime Function()? clock,
  }) : notifier =
           notifier ??
           (kIsWeb ? browserReminderNotifier() : LocalReminderNotifier()),
       practisedOn = practisedOn ?? PracticeLog().practisedOn,
       clock = clock ?? DateTime.now;

  /// Until [start] runs, [refresh] does nothing, so widget tests never touch
  /// the plugin.
  static Reminders instance = Reminders();

  static const key = 'voice_lab.reminders.v1';
  final ReminderNotifier notifier;

  final Future<bool> Function(DateTime now) practisedOn;
  final Future<String?> Function()? read;
  final Future<void> Function(String)? write;
  final DateTime Function() clock;

  /// Bumped on a reminder tap; the shell opens Home.
  final ValueNotifier<int> taps = ValueNotifier(0);

  final ValueNotifier<int> starts = ValueNotifier(0);
  ReminderAction? _launch;
  bool _started = false;
  Future<void> _pending = Future.value();

  bool get started => _started;

  /// Reads and clears how a reminder launched the app.
  ReminderAction? consumeLaunchAction() {
    final value = _launch;
    _launch = null;
    return value;
  }

  void _handle(ReminderResponse r) {
    switch (r.action) {
      case ReminderAction.open:
        taps.value++;
      case ReminderAction.start:
        starts.value++;
      case ReminderAction.snooze:
        unawaited(snooze(r.body));
    }
  }

  /// Shows [body] again after the snooze time. Never throws.
  Future<void> snooze(String body) async {
    try {
      final settings = await load();
      await notifier.snooze(body, Duration(minutes: settings.snoozeMinutes));
    } catch (e) {
      debugPrint('Could not snooze reminder: $e');
    }
  }

  /// Never throws: reminders must not stop the app from starting.
  Future<void> start() async {
    if (_started || !notifier.supported) return;
    try {
      final launch = await notifier.initialize(_handle);
      if (launch?.action == ReminderAction.snooze) {
        await snooze(launch!.body);
      } else {
        _launch = launch?.action;
      }
      _started = true;
      await refresh();
    } catch (e) {
      debugPrint('Reminders unavailable: $e');
    }
  }

  /// Never throws: damaged data reads as the defaults.
  Future<ReminderSettings> load() async {
    try {
      final encoded = await (read != null
          ? read!()
          : SharedPreferencesAsync().getString(key));
      if (encoded == null) return const ReminderSettings();
      return ReminderSettings.fromJson(jsonDecode(encoded));
    } catch (_) {
      return const ReminderSettings();
    }
  }

  /// Saves [settings] and reschedules. Throws if saving fails.
  Future<void> save(ReminderSettings settings) async {
    final encoded = jsonEncode(settings.toJson());
    await (write != null
        ? write!(encoded)
        : SharedPreferencesAsync().setString(key, encoded));
    await refresh();
  }

  /// Rebuilds the schedule from the settings and today's practice. Calls are
  /// serialised; failures are logged, never thrown.
  Future<void> refresh() {
    if (!_started) return Future.value();
    final next = _pending.catchError((Object _) {}).then((_) async {
      try {
        final settings = await load();
        final now = clock();
        final practised = settings.enabled && settings.skipPractisedDays
            ? await practisedOn(now)
            : false;
        await notifier.replaceAll(
          planReminders(settings, now, practisedToday: practised),
          // Practising (or turning reminders off) cancels a snoozed one.
          clearSnooze: practised || !settings.enabled,
        );
      } catch (e) {
        debugPrint('Could not schedule reminders: $e');
      }
    });
    _pending = next;
    return next;
  }
}

/// Weekly repeats keep working even if the app isn't opened for a while.
class LocalReminderNotifier implements ReminderNotifier {
  final _plugin = FlutterLocalNotificationsPlugin();
  static const _payload = 'practice';
  static const _testId = 9999999;
  static const snoozeId = 8888888;
  static const _category = 'practice_reminder';
  static const snoozeActionId = 'snooze', startActionId = 'start';
  static const snoozeLabel = 'Remind me later', startLabel = 'Begin practice';

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'practice_reminders',
      'Practice reminders',
      channelDescription: 'The practice reminders you set in Voice Lab',
      category: AndroidNotificationCategory.reminder,
      actions: [
        // Handled in the background: the app stays closed.
        AndroidNotificationAction(snoozeActionId, snoozeLabel),
        AndroidNotificationAction(
          startActionId,
          startLabel,
          showsUserInterface: true,
        ),
      ],
    ),
    iOS: DarwinNotificationDetails(categoryIdentifier: _category),
    macOS: DarwinNotificationDetails(categoryIdentifier: _category),
  );

  /// The message travels in the payload so a snooze can repeat it.
  static String _encode(String body) => '$_payload\n$body';

  static ReminderResponse? decode(NotificationResponse r) {
    final payload = r.payload;
    if (payload == null || !payload.startsWith(_payload)) return null;
    final body = payload.length > _payload.length + 1
        ? payload.substring(_payload.length + 1)
        : defaultReminderMessages.first;
    return ReminderResponse(switch (r.actionId) {
      snoozeActionId => ReminderAction.snooze,
      startActionId => ReminderAction.start,
      _ => ReminderAction.open,
    }, body);
  }

  @override
  bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  @override
  Future<ReminderResponse?> initialize(
    void Function(ReminderResponse) onResponse,
  ) async {
    tz_data.initializeTimeZones();
    await _syncTimeZone();
    final darwin = DarwinInitializationSettings(
      // Permission is asked only when the user turns reminders on.
      requestAlertPermission: false,
      requestSoundPermission: false,
      requestBadgePermission: false,
      notificationCategories: [
        DarwinNotificationCategory(
          _category,
          actions: [
            DarwinNotificationAction.plain(snoozeActionId, snoozeLabel),
            DarwinNotificationAction.plain(
              startActionId,
              startLabel,
              options: {DarwinNotificationActionOption.foreground},
            ),
          ],
        ),
      ],
    );
    await _plugin.initialize(
      settings: InitializationSettings(
        android: const AndroidInitializationSettings('ic_notification'),
        iOS: darwin,
        macOS: darwin,
      ),
      onDidReceiveNotificationResponse: (response) {
        final r = decode(response);
        if (r != null) onResponse(r);
      },
      onDidReceiveBackgroundNotificationResponse: reminderActionInBackground,
    );
    final launch = await _plugin.getNotificationAppLaunchDetails();
    final response = launch?.notificationResponse;
    return launch?.didNotificationLaunchApp == true && response != null
        ? decode(response)
        : null;
  }

  /// Follows the device time zone, so 18:00 stays 18:00 local time.
  Future<void> _syncTimeZone() async {
    try {
      final name = (await FlutterTimezone.getLocalTimezone()).identifier;
      tz.setLocalLocation(tz.getLocation(name));
    } catch (_) {
      // Unknown name: pick any zone with the device's current offset.
      final offset = DateTime.now().timeZoneOffset;
      final match = tz.timeZoneDatabase.locations.values.where(
        (l) => l.currentTimeZone.offset == offset,
      );
      if (match.isNotEmpty) tz.setLocalLocation(match.first);
    }
  }

  @override
  Future<bool> requestPermission() async {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        final android = _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        return await android?.requestNotificationsPermission() ?? false;
      case TargetPlatform.iOS:
        return await _plugin
                .resolvePlatformSpecificImplementation<
                  IOSFlutterLocalNotificationsPlugin
                >()
                ?.requestPermissions(alert: true, sound: true) ??
            false;
      case TargetPlatform.macOS:
        return await _plugin
                .resolvePlatformSpecificImplementation<
                  MacOSFlutterLocalNotificationsPlugin
                >()
                ?.requestPermissions(alert: true, sound: true) ??
            false;
      default:
        return false;
    }
  }

  @override
  Future<bool?> permissionGranted() async {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.areNotificationsEnabled();
      case TargetPlatform.iOS:
        final o = await _plugin
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >()
            ?.checkPermissions();
        return o?.isEnabled;
      case TargetPlatform.macOS:
        final o = await _plugin
            .resolvePlatformSpecificImplementation<
              MacOSFlutterLocalNotificationsPlugin
            >()
            ?.checkPermissions();
        return o?.isEnabled;
      default:
        return null;
    }
  }

  @override
  Future<void> replaceAll(
    List<PlannedReminder> plan, {
    bool clearSnooze = false,
  }) async {
    await _syncTimeZone();
    for (final p in await _plugin.pendingNotificationRequests()) {
      if (p.id == snoozeId && !clearSnooze) continue;
      await _plugin.cancel(id: p.id);
    }
    for (final p in plan) {
      await _plugin.zonedSchedule(
        id: p.id,
        scheduledDate: tz.TZDateTime(
          tz.local,
          p.first.year,
          p.first.month,
          p.first.day,
          p.hour,
          p.minute,
        ),
        notificationDetails: _details,
        // Inexact: no exact-alarm permission; may arrive a few minutes late.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
        title: 'Voice Lab',
        body: p.body,
        payload: _encode(p.body),
      );
    }
  }

  @override
  Future<void> snooze(String body, Duration delay) => _plugin.zonedSchedule(
    id: snoozeId,
    // An absolute moment, so the time zone doesn't matter.
    scheduledDate: tz.TZDateTime.now(tz.UTC).add(delay),
    notificationDetails: _details,
    androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    title: 'Voice Lab',
    body: body,
    payload: _encode(body),
  );

  @override
  Future<void> showTest(String body) => _plugin.show(
    id: _testId,
    title: 'Voice Lab',
    body: body,
    notificationDetails: _details,
    payload: _encode(body),
  );
}
