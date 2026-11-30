import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:voice_trainer/features/reminders/reminder_models.dart';
import 'package:voice_trainer/features/reminders/reminder_service.dart';

/// Schedules real weekly reminders through the platform plugin, checks the
/// system lists them as pending, then clears them. Run on a device or Mac:
/// flutter test integration_test/reminders_smoke_test.dart -d macos
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('weekly reminders reach the system scheduler', (tester) async {
    final notifier = LocalReminderNotifier();
    if (!notifier.supported) return;
    await notifier.initialize((_) {});
    final plan = planReminders(
      const ReminderSettings(
        enabled: true,
        reminders: [
          Reminder(id: 'a', hour: 9, minute: 0, days: weekdays),
          Reminder(id: 'b', hour: 20, minute: 30, message: 'Smoke test'),
        ],
      ),
      DateTime.now(),
    );
    await notifier.replaceAll(plan);
    final pending = await FlutterLocalNotificationsPlugin()
        .pendingNotificationRequests();
    debugPrint('pending reminders: ${pending.length}');
    expect(pending.map((p) => p.id).toSet(), plan.map((p) => p.id).toSet());
    expect(pending.where((p) => p.body == 'Smoke test').length, 7);
    // A snooze is kept when reminders are rebuilt, then can be cleared.
    await notifier.snooze('Snoozed', const Duration(minutes: 15));
    await notifier.replaceAll(plan);
    final ids =
        (await FlutterLocalNotificationsPlugin().pendingNotificationRequests())
            .map((p) => p.id);
    expect(ids, contains(LocalReminderNotifier.snoozeId));
    await notifier.replaceAll(const [], clearSnooze: true);
    expect(
      await FlutterLocalNotificationsPlugin().pendingNotificationRequests(),
      isEmpty,
    );
  });
}
