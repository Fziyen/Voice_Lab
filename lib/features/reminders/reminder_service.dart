import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import '../practice_sessions/practice_log.dart';
import 'reminder_models.dart';

/// What the app needs from the system's notifications. Swapped for a fake in
/// tests.
abstract class ReminderNotifier {
  /// Whether this platform can schedule reminders at all.
  bool get supported;

  /// Sets up the plugin. [onTap] runs when the user taps a reminder while
  /// the app is running. Returns whether a reminder tap launched the app.
  Future<bool> initialize(VoidCallback onTap);

  /// Asks the system for permission. Returns whether it was granted.
  Future<bool> requestPermission();

  /// Null when the platform can't say.
  Future<bool?> permissionGranted();

  /// Replaces every pending reminder with [plan].
  Future<void> replaceAll(List<PlannedReminder> plan);

  Future<void> showTest(String body);
}

/// Keeps the scheduled notifications in step with the saved settings.
class Reminders {
  Reminders({
    ReminderNotifier? notifier,
    Future<bool> Function(DateTime now)? practisedOn,
    this.read,
    this.write,
    DateTime Function()? clock,
  }) : notifier = notifier ?? LocalReminderNotifier(),
       practisedOn = practisedOn ?? PracticeLog().practisedOn,
       clock = clock ?? DateTime.now;

  /// The app-wide instance. [start] is called from `main`; until then
  /// [refresh] does nothing, so widget tests never touch the plugin.
  static Reminders instance = Reminders();

  static const key = 'voice_lab.reminders.v1';
  final ReminderNotifier notifier;

  /// Whether any practice was recorded on that calendar day.
  final Future<bool> Function(DateTime now) practisedOn;
  final Future<String?> Function()? read;
  final Future<void> Function(String)? write;
  final DateTime Function() clock;

  /// Bumped when the user taps a reminder; the shell opens Practice.
  final ValueNotifier<int> taps = ValueNotifier(0);
  bool _launchTap = false;
  bool _started = false;
  Future<void> _pending = Future.value();

  bool get started => _started;

  /// Reads (and clears) whether a reminder tap launched the app.
  bool consumeLaunchTap() {
    final value = _launchTap;
    _launchTap = false;
    return value;
  }

  /// Never throws: reminders must not stop the app from starting.
  Future<void> start() async {
    if (_started || !notifier.supported) return;
    try {
      _launchTap = await notifier.initialize(() => taps.value++);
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

  /// Rebuilds the schedule from the saved settings and today's practice.
  /// Runs on start, on resume, after practice and after every change.
  /// Calls are serialised; failures are logged, never thrown.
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
        );
      } catch (e) {
        debugPrint('Could not schedule reminders: $e');
      }
    });
    _pending = next;
    return next;
  }
}

/// flutter_local_notifications on Android, iOS and macOS. Reminders repeat
/// weekly, so they keep working even if the app isn't opened for a while.
class LocalReminderNotifier implements ReminderNotifier {
  final _plugin = FlutterLocalNotificationsPlugin();
  static const _payload = 'practice';
  static const _testId = 9999999;

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'practice_reminders',
      'Practice reminders',
      channelDescription: 'The practice reminders you set in Voice Lab',
      category: AndroidNotificationCategory.reminder,
    ),
    iOS: DarwinNotificationDetails(),
    macOS: DarwinNotificationDetails(),
  );

  @override
  bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  @override
  Future<bool> initialize(VoidCallback onTap) async {
    tz_data.initializeTimeZones();
    await _syncTimeZone();
    const darwin = DarwinInitializationSettings(
      // Permission is asked only when the user turns reminders on.
      requestAlertPermission: false,
      requestSoundPermission: false,
      requestBadgePermission: false,
    );
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_notification'),
        iOS: darwin,
        macOS: darwin,
      ),
      onDidReceiveNotificationResponse: (response) {
        if (response.payload == _payload) onTap();
      },
    );
    final launch = await _plugin.getNotificationAppLaunchDetails();
    return launch?.didNotificationLaunchApp == true &&
        launch?.notificationResponse?.payload == _payload;
  }

  /// Uses the device's current time zone so a reminder at 18:00 stays at
  /// 18:00 local time after travelling.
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
  Future<void> replaceAll(List<PlannedReminder> plan) async {
    await _syncTimeZone();
    await _plugin.cancelAllPendingNotifications();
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
        // Inexact: no exact-alarm permission, kinder to the battery. Android
        // may deliver a few minutes late.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
        title: 'Voice Lab',
        body: p.body,
        payload: _payload,
      );
    }
  }

  @override
  Future<void> showTest(String body) => _plugin.show(
    id: _testId,
    title: 'Voice Lab',
    body: body,
    notificationDetails: _details,
    payload: _payload,
  );
}
