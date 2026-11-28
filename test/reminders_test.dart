import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/features/practice_sessions/practice_log.dart';
import 'package:voice_trainer/features/reminders/reminder_models.dart';
import 'package:voice_trainer/features/reminders/reminder_service.dart';
import 'package:voice_trainer/features/reminders/reminders_screen.dart';

class FakeNotifier implements ReminderNotifier {
  FakeNotifier({this.grant = true, this.supported = true, this.launch});
  bool grant;
  @override
  final bool supported;
  final ReminderResponse? launch;
  List<PlannedReminder> scheduled = [];
  int replaceCalls = 0, tests = 0, permissionRequests = 0;
  bool lastClearSnooze = false;
  final snoozes = <(String, Duration)>[];

  /// Simulates the user tapping a reminder or one of its buttons.
  late void Function(ReminderResponse) respond;
  @override
  Future<ReminderResponse?> initialize(
    void Function(ReminderResponse) onResponse,
  ) async {
    respond = onResponse;
    return launch;
  }

  @override
  Future<void> snooze(String body, Duration delay) async =>
      snoozes.add((body, delay));
  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return grant;
  }

  @override
  Future<bool?> permissionGranted() async => grant;
  @override
  Future<void> replaceAll(
    List<PlannedReminder> plan, {
    bool clearSnooze = false,
  }) async {
    replaceCalls++;
    scheduled = plan;
    lastClearSnooze = clearSnooze;
  }

  @override
  Future<void> showTest(String body) async => tests++;
}

// Wednesday 27 November 2030, 10:00.
final wed10 = DateTime(2030, 11, 27, 10);

Reminders makeService(
  FakeNotifier notifier, {
  String? stored,
  List<PracticeRecord> practice = const [],
}) {
  var value = stored;
  return Reminders(
    notifier: notifier,
    read: () async => value,
    write: (v) async => value = v,
    clock: () => wed10,
    practisedOn: (now) async => practice.any(
      (p) =>
          p.created.year == now.year &&
          p.created.month == now.month &&
          p.created.day == now.day,
    ),
  );
}

void main() {
  group('planning', () {
    test('next occurrence is strictly in the future on the right weekday', () {
      expect(nextOccurrence(wed10, 3, 18, 0), DateTime(2030, 11, 27, 18));
      // Already passed today: next week.
      expect(nextOccurrence(wed10, 3, 9, 0), DateTime(2030, 12, 4, 9));
      expect(nextOccurrence(wed10, 3, 10, 0), DateTime(2030, 12, 4, 10));
      expect(nextOccurrence(wed10, 5, 8, 30), DateTime(2030, 11, 29, 8, 30));
      expect(
        nextOccurrence(wed10, 3, 18, 0, skipToday: true),
        DateTime(2030, 12, 4, 18),
      );
    });

    test('one weekly notification per reminder and day', () {
      final s = ReminderSettings(
        enabled: true,
        reminders: [
          const Reminder(id: 'a', hour: 18, minute: 0),
          const Reminder(id: 'b', hour: 9, minute: 15, days: weekdays),
          const Reminder(id: 'c', hour: 12, minute: 0, enabled: false),
        ],
      );
      final plan = planReminders(s, wed10);
      expect(plan.length, 12);
      expect(plan.map((p) => p.id).toSet().length, 12);
      expect(plan.where((p) => p.hour == 12), isEmpty);
      expect(planReminders(s.copyWith(enabled: false), wed10), isEmpty);
    });

    test('duplicate times on the same day schedule once', () {
      const s = ReminderSettings(
        enabled: true,
        reminders: [
          Reminder(id: 'a', hour: 8, minute: 0),
          Reminder(id: 'b', hour: 8, minute: 0, days: {1}),
        ],
      );
      expect(planReminders(s, wed10).length, 7);
    });

    test('practising today quiets only today\'s remaining reminders', () {
      const s = ReminderSettings(
        enabled: true,
        reminders: [Reminder(id: 'a', hour: 18, minute: 0)],
      );
      DateTime firstWed(List<PlannedReminder> p) =>
          p.firstWhere((x) => x.weekday == 3).first;
      expect(firstWed(planReminders(s, wed10)), DateTime(2030, 11, 27, 18));
      final quiet = planReminders(s, wed10, practisedToday: true);
      expect(firstWed(quiet), DateTime(2030, 12, 4, 18));
      expect(
        quiet.firstWhere((x) => x.weekday == 4).first,
        DateTime(2030, 11, 28, 18),
      );
      // Option off: practice doesn't matter.
      final loud = planReminders(
        s.copyWith(skipPractisedDays: false),
        wed10,
        practisedToday: true,
      );
      expect(firstWed(loud), DateTime(2030, 11, 27, 18));
    });

    test('custom messages are used; empty ones rotate built-ins', () {
      const s = ReminderSettings(
        enabled: true,
        reminders: [
          Reminder(id: 'a', hour: 7, minute: 0, message: '  Hum a scale  '),
          Reminder(id: 'b', hour: 20, minute: 0),
        ],
      );
      final plan = planReminders(s, wed10);
      expect(
        plan.where((p) => p.hour == 7).every((p) => p.body == 'Hum a scale'),
        isTrue,
      );
      final defaults = plan.where((p) => p.hour == 20).map((p) => p.body);
      expect(defaults.every(defaultReminderMessages.contains), isTrue);
      expect(defaults.toSet().length, greaterThan(1));
    });

    test('never plans more than the platform limit', () {
      final s = ReminderSettings(
        enabled: true,
        reminders: [
          for (var h = 0; h < 12; h++) Reminder(id: '$h', hour: h, minute: 0),
        ],
      );
      expect(s.weeklyCount, 84);
      expect(planReminders(s, wed10).length, ReminderSettings.maxWeekly);
    });

    test('times between two clock times', () {
      expect(timesBetween(9 * 60, 21 * 60, 120).length, 7);
      expect(timesBetween(9 * 60, 10 * 60, 30), [540, 570, 600]);
      expect(timesBetween(10 * 60, 9 * 60, 30), isEmpty);
    });

    test('day descriptions', () {
      expect(describeDays(allDays), 'Every day');
      expect(describeDays(weekdays), 'Weekdays');
      expect(describeDays(weekendDays), 'Weekends');
      expect(describeDays({5, 1, 3}), 'Mon, Wed, Fri');
    });
  });

  group('storage', () {
    test('round-trips and tolerates damaged data', () {
      const s = ReminderSettings(
        enabled: true,
        skipPractisedDays: false,
        reminders: [
          Reminder(id: 'a', hour: 6, minute: 45, days: {2, 4}, message: 'Hi'),
        ],
      );
      final back = ReminderSettings.fromJson(s.toJson());
      expect(back.enabled, true);
      expect(back.skipPractisedDays, false);
      expect(back.reminders.single.days, {2, 4});
      expect(back.reminders.single.message, 'Hi');
      expect(ReminderSettings.fromJson('nope').enabled, false);
      expect(ReminderSettings.fromJson({'version': 9}).reminders, isEmpty);
      final partial = ReminderSettings.fromJson({
        'version': 1,
        'enabled': true,
        'reminders': [
          {
            'id': 'x',
            'hour': 25,
            'minute': 0,
            'days': [1],
          },
          {'id': 'y', 'hour': 8, 'minute': 0, 'days': []},
          {
            'id': 'z',
            'hour': 8,
            'minute': 0,
            'days': [1, 9],
          },
          {
            'id': 'z',
            'hour': 9,
            'minute': 0,
            'days': [1],
          },
        ],
      });
      expect(partial.reminders.single.id, 'z');
      expect(partial.reminders.single.days, {1});
    });
  });

  group('service', () {
    test('does nothing until started, then schedules on save', () async {
      final notifier = FakeNotifier();
      final service = makeService(notifier);
      await service.refresh();
      expect(notifier.replaceCalls, 0);
      await service.start();
      expect(notifier.replaceCalls, 1);
      expect(notifier.scheduled, isEmpty);
      await service.save(
        const ReminderSettings(
          enabled: true,
          reminders: [
            Reminder(id: 'a', hour: 18, minute: 0, days: {3, 4}),
          ],
        ),
      );
      expect(notifier.scheduled.length, 2);
      expect((await service.load()).reminders.single.id, 'a');
    });

    test(
      'a practice recording today pushes today\'s reminder a week',
      () async {
        final notifier = FakeNotifier();
        final service = makeService(
          notifier,
          practice: [PracticeRecord('p', DateTime(2030, 11, 27, 8), 60000000)],
        );
        await service.start();
        await service.save(
          const ReminderSettings(
            enabled: true,
            reminders: [
              Reminder(id: 'a', hour: 18, minute: 0, days: {3}),
            ],
          ),
        );
        expect(notifier.scheduled.single.first, DateTime(2030, 12, 4, 18));
      },
    );

    test('practice log knows whether today had practice', () async {
      final log = PracticeLog(
        read: () async =>
            '{"version":1,"entries":[{"id":"p","created":"${DateTime(2030, 11, 27, 8).toUtc().toIso8601String()}","us":1}]}',
      );
      expect(await log.practisedOn(wed10), true);
      expect(await log.practisedOn(DateTime(2030, 11, 28, 9)), false);
    });

    test('Remind me later snoozes for the chosen time', () async {
      final notifier = FakeNotifier();
      final service = makeService(notifier);
      await service.start();
      notifier.respond(
        const ReminderResponse(ReminderAction.snooze, 'Hum a scale'),
      );
      await pumpEventQueue();
      expect(notifier.snoozes.single, (
        'Hum a scale',
        const Duration(minutes: 15),
      ));
      await service.save(const ReminderSettings(snoozeMinutes: 30));
      notifier.respond(const ReminderResponse(ReminderAction.snooze, 'Again'));
      await pumpEventQueue();
      expect(notifier.snoozes.last, ('Again', const Duration(minutes: 30)));
    });

    test('Start and taps reach the app; launch actions are kept', () async {
      final notifier = FakeNotifier(
        launch: const ReminderResponse(ReminderAction.start, 'x'),
      );
      final service = makeService(notifier);
      await service.start();
      expect(service.consumeLaunchAction(), ReminderAction.start);
      expect(service.consumeLaunchAction(), isNull);
      notifier.respond(const ReminderResponse(ReminderAction.start, 'x'));
      notifier.respond(const ReminderResponse(ReminderAction.open, 'x'));
      expect(service.starts.value, 1);
      expect(service.taps.value, 1);
    });

    test(
      'a snooze survives rescheduling until practice or switch-off',
      () async {
        final notifier = FakeNotifier();
        final service = makeService(
          notifier,
          practice: [PracticeRecord('p', DateTime(2030, 11, 27, 8), 1)],
        );
        await service.start();
        // Reminders off: nothing to keep.
        expect(notifier.lastClearSnooze, true);
        await service.save(
          const ReminderSettings(
            enabled: true,
            skipPractisedDays: false,
            reminders: [Reminder(id: 'a', hour: 18, minute: 0)],
          ),
        );
        expect(notifier.lastClearSnooze, false);
        // Practised today with "skip days I've practised": the snooze goes too.
        await service.save(
          const ReminderSettings(
            enabled: true,
            reminders: [Reminder(id: 'a', hour: 18, minute: 0)],
          ),
        );
        expect(notifier.lastClearSnooze, true);
      },
    );

    test('older saves get the default snooze; bad values are ignored', () {
      expect(
        ReminderSettings.fromJson({'version': 1}).snoozeMinutes,
        ReminderSettings.defaultSnoozeMinutes,
      );
      expect(
        ReminderSettings.fromJson({
          'version': 1,
          'snoozeMinutes': 7,
        }).snoozeMinutes,
        15,
      );
      expect(
        ReminderSettings.fromJson(
          const ReminderSettings(snoozeMinutes: 45).toJson(),
        ).snoozeMinutes,
        45,
      );
    });

    test('unsupported platforms never start', () async {
      final notifier = FakeNotifier(supported: false);
      final service = makeService(notifier);
      await service.start();
      expect(service.started, false);
    });
  });

  group('screen', () {
    Future<void> pump(WidgetTester tester, Reminders service) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: VoiceLabTheme.light,
          home: RemindersScreen(reminders: service),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('turning reminders on asks permission and adds 18:00', (
      tester,
    ) async {
      final notifier = FakeNotifier();
      final service = makeService(notifier);
      await service.start();
      await pump(tester, service);
      expect(find.textContaining('No reminder times yet'), findsOneWidget);
      await tester.tap(find.text('Remind me to practise'));
      await tester.pumpAndSettle();
      expect(notifier.permissionRequests, 1);
      expect(find.text('6:00 PM'), findsOneWidget);
      expect(find.text('Every day'), findsOneWidget);
      await service.refresh();
      expect(notifier.scheduled.length, 7);
      expect(tester.takeException(), isNull);
    });

    testWidgets('denied permission keeps reminders off and explains', (
      tester,
    ) async {
      final notifier = FakeNotifier(grant: false);
      final service = makeService(notifier);
      await pump(tester, service);
      await tester.tap(find.text('Remind me to practise'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('isn\'t allowed to send notifications'),
        findsOneWidget,
      );
      expect((await service.load()).enabled, false);
    });

    testWidgets('add several creates evenly spaced reminders', (tester) async {
      final notifier = FakeNotifier();
      final service = makeService(notifier);
      await pump(tester, service);
      await tester.tap(find.text('Add several'));
      await tester.pumpAndSettle();
      // Defaults: every 2 hours, 9:00–21:00, every day.
      expect(find.text('Add 7 reminders'), findsOneWidget);
      await tester.tap(find.text('Weekdays'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add 7 reminders'));
      await tester.pumpAndSettle();
      expect(find.text('9:00 AM'), findsOneWidget);
      expect(find.text('9:00 PM'), findsOneWidget);
      expect(find.text('35 a week'), findsOneWidget);
      final saved = (await service.load());
      expect(saved.reminders.length, 7);
      expect(saved.reminders.every((r) => r.days.length == 5), isTrue);
    });

    testWidgets('too many reminders are refused with an explanation', (
      tester,
    ) async {
      final service = makeService(FakeNotifier());
      await pump(tester, service);
      await tester.tap(find.text('Add several'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Every 2 hours'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Every 30 minutes').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('only 60 more fit'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Add reminders'),
            )
            .onPressed,
        isNull,
      );
    });

    testWidgets('edit a reminder: days, message, then delete with undo', (
      tester,
    ) async {
      final service = makeService(
        FakeNotifier(),
        stored:
            '{"version":1,"enabled":true,"skipPractisedDays":true,"reminders":[{"id":"a","hour":8,"minute":0,"days":[1,2,3,4,5,6,7],"enabled":true,"message":""}]}',
      );
      await pump(tester, service);
      await tester.tap(find.text('8:00 AM'));
      await tester.pumpAndSettle();
      expect(find.text('Edit reminder'), findsOneWidget);
      await tester.tap(find.text('Weekends'));
      await tester.enterText(find.byType(TextField), 'Lip trills first');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Weekends · “Lip trills first”'), findsOneWidget);
      await tester.tap(find.text('8:00 AM'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Delete reminder'));
      await tester.pumpAndSettle();
      expect(find.text('8:00 AM'), findsNothing);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.text('8:00 AM'), findsOneWidget);
    });

    testWidgets('snooze length can be changed in settings', (tester) async {
      final service = makeService(FakeNotifier());
      await pump(tester, service);
      await tester.ensureVisible(find.text('15 minutes'));
      await tester.tap(find.text('15 minutes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('30 minutes').last);
      await tester.pumpAndSettle();
      expect((await service.load()).snoozeMinutes, 30);
    });

    testWidgets('unsupported platforms say where reminders work', (
      tester,
    ) async {
      await pump(tester, makeService(FakeNotifier(supported: false)));
      expect(find.textContaining('available on Android, iPhone'), findsOne);
    });
  });
}
