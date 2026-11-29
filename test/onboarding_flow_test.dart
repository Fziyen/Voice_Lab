import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/core/models/voice_preferences.dart';
import 'package:voice_trainer/features/onboarding/introduction_screen.dart';
import 'package:voice_trainer/features/onboarding/onboarding_art.dart';
import 'package:voice_trainer/features/reminders/reminder_service.dart';
import 'first_run_consent_test.dart' show FixtureMicrophonePermission;
import 'reminders_test.dart' show FakeNotifier;

class Harness {
  Harness({VoicePreferences? initial, this.reopened = false, bool grant = true})
    : initial = initial ?? const VoicePreferences(),
      notifier = FakeNotifier(grant: grant);
  final VoicePreferences initial;
  final bool reopened;
  final FakeNotifier notifier;
  final permission = FixtureMicrophonePermission();
  final completed = <VoicePreferences>[];
  String? storedReminders;
  late final reminders = Reminders(
    notifier: notifier,
    read: () async => storedReminders,
    write: (v) async => storedReminders = v,
  );

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: VoiceLabTheme.light,
        home: IntroductionScreen(
          initial: initial,
          reopened: reopened,
          microphonePermission: permission,
          reminders: reminders,
          onComplete: (p) async => completed.add(p),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

Future<void> tap(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label).last);
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

Future<void> throughTour(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tap(tester, 'Continue');
  }
}

void main() {
  testWidgets('choosing a direction brings Continue into view', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final h = Harness();
    await h.pump(tester);
    await tap(tester, 'Get started');
    // On a phone the button starts below the fold.
    final waiting = find.text('Choose one to continue');
    expect(tester.getRect(waiting).top, greaterThan(844));
    await tester.tap(find.text('Feminizing'));
    await tester.pumpAndSettle();
    final button = tester.getRect(
      find.ancestor(
        of: find.text('Continue'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(button.top, greaterThanOrEqualTo(0));
    expect(button.bottom, lessThanOrEqualTo(844));
    // The optional choices stay in view above it.
    expect(
      tester
          .getRect(find.text('What would you like to work on? (optional)'))
          .top,
      greaterThanOrEqualTo(0),
    );
    // Changing the choice brings the button back into view again.
    await tester.ensureVisible(find.text('Androgynous'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Androgynous'));
    await tester.pumpAndSettle();
    expect(
      tester
          .getRect(
            find.ancestor(
              of: find.text('Continue'),
              matching: find.byType(FilledButton),
            ),
          )
          .bottom,
      lessThanOrEqualTo(844),
    );
    await tap(tester, 'Continue');
    expect(
      find.textContaining('androgynous starting range, 145–175 Hz'),
      findsOne,
    );
  });

  testWidgets('nothing scrolls when Continue is already visible', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final h = Harness();
    await h.pump(tester);
    await tap(tester, 'Get started');
    await tester.tap(find.text('Feminizing'));
    await tester.pumpAndSettle();
    expect(
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .pixels,
      0,
    );
  });

  testWidgets('choosing a direction sets its starting range', (tester) async {
    final h = Harness();
    await h.pump(tester);
    await tap(tester, 'Get started');
    expect(find.text('Which way is your voice heading?'), findsOneWidget);
    // A direction must be chosen before continuing.
    expect(find.text('Choose one to continue'), findsOneWidget);
    await tap(tester, 'Masculinizing');
    await tap(tester, 'Practise consistency');
    await tap(tester, 'Continue');
    // The live tour shows the chosen range.
    expect(
      find.textContaining('masculine starting range, 90–140 Hz'),
      findsOne,
    );
    await throughTour(tester);
    await tap(tester, 'Agree and enable microphone');
    await tap(tester, 'Not now');
    expect(find.text('Masculinizing'), findsOneWidget);
    expect(find.text('90–140 Hz'), findsOneWidget);
    await tap(tester, 'Start practising');
    final saved = h.completed.single;
    expect(saved.goal, VoiceGoal.masculinize);
    expect(saved.lower, 90);
    expect(saved.upper, 140);
    expect(saved.practiceGoals, [PracticeGoal.consistency]);
    expect(saved.hasAudioConsent, true);
    expect(saved.onboardingComplete, true);
  });

  testWidgets('feminizing works the same way', (tester) async {
    final h = Harness();
    await h.pump(tester);
    await tap(tester, 'Get started');
    await tap(tester, 'Feminizing');
    await tap(tester, 'Continue');
    await throughTour(tester);
    await tap(tester, 'Agree and enable microphone');
    await tap(tester, 'Not now');
    await tap(tester, 'Start practising');
    expect(h.completed.single.goal, VoiceGoal.feminize);
    expect(h.completed.single.lower, 180);
  });

  testWidgets('turning on reminders during setup saves and schedules them', (
    tester,
  ) async {
    final h = Harness();
    await h.pump(tester);
    await tap(tester, 'Skip onboarding');
    await tap(tester, 'Agree and enable microphone');
    // Evening is chosen by default; add Morning and use weekdays.
    await tap(tester, 'Morning · 9:00 AM');
    await tap(tester, 'Weekdays');
    await tap(tester, 'Turn on reminders');
    expect(h.notifier.permissionRequests, 1);
    expect(find.text('You\'re all set'), findsOneWidget);
    expect(find.text('2 times, 10 a week'), findsOneWidget);
    final settings = await h.reminders.load();
    expect(settings.enabled, true);
    expect(settings.reminders.map((r) => r.hour).toList()..sort(), [9, 18]);
    expect(settings.reminders.every((r) => r.days.length == 5), true);
  });

  testWidgets('denied notifications explain and allow continuing', (
    tester,
  ) async {
    final h = Harness(grant: false);
    await h.pump(tester);
    await tap(tester, 'Skip onboarding');
    await tap(tester, 'Agree and enable microphone');
    await tap(tester, 'Turn on reminders');
    expect(
      find.textContaining('Notifications are off for Voice Lab'),
      findsOne,
    );
    expect((await h.reminders.load()).enabled, false);
    await tap(tester, 'Not now');
    expect(find.text('Off. Turn them on in Settings'), findsOneWidget);
  });

  testWidgets('back returns to the previous page', (tester) async {
    final h = Harness();
    await h.pump(tester);
    await tap(tester, 'Get started');
    await tap(tester, 'Androgynous');
    await tap(tester, 'Continue');
    expect(find.text('See your pitch as you speak'), findsOneWidget);
    await tester.tap(find.byTooltip('Previous page'));
    await tester.pumpAndSettle();
    expect(find.text('Which way is your voice heading?'), findsOneWidget);
    // The choice is remembered.
    expect(find.text('Continue'), findsOneWidget);
  });

  testWidgets('reopening keeps a custom range unless direction changes', (
    tester,
  ) async {
    final accepted = const VoicePreferences(
      onboardingComplete: true,
      goal: VoiceGoal.feminize,
      lower: 170,
      upper: 215,
    ).withAudioConsent(DateTime.utc(2026, 10, 19));
    final h = Harness(initial: accepted, reopened: true);
    await h.pump(tester);
    await tap(tester, 'Get started');
    await tap(tester, 'Continue'); // Feminizing is already chosen.
    await throughTour(tester);
    await tap(tester, 'Continue'); // Agreement already saved.
    expect(h.permission.requests, 0);
    await tap(tester, 'Not now');
    expect(find.text('170–215 Hz'), findsOneWidget);
    await tap(tester, 'Done');
    expect(h.completed.single.lower, 170);
    expect(h.completed.single.upper, 215);
  });

  testWidgets('reduced motion shows still illustrations', (tester) async {
    final h = Harness();
    await tester.pumpWidget(
      MaterialApp(
        theme: VoiceLabTheme.dark,
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: IntroductionScreen(
          initial: h.initial,
          microphonePermission: h.permission,
          reminders: h.reminders,
          onComplete: (_) async {},
        ),
      ),
    );
    // Settles in a single frame: nothing is animating.
    await tester.pump();
    expect(tester.hasRunningAnimations, false);
    expect(find.text('Welcome to Voice Lab'), findsOneWidget);
  });

  testWidgets('illustrations keep looping smoothly instead of freezing', (
    tester,
  ) async {
    LoopingArt.animateInTests = true;
    addTearDown(() => LoopingArt.animateInTests = null);
    await tester.pumpWidget(
      MaterialApp(
        theme: VoiceLabTheme.light,
        home: const Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                VoiceWaveArt(),
                PitchLineArt(
                  band: RangeValues(180, 230),
                  bandColor: Colors.pink,
                ),
                ResultsArt(),
                StreakArt(),
                PrivacyArt(),
                BellArt(),
                CelebrationArt(),
              ],
            ),
          ),
        ),
      ),
    );
    // Two minutes in, at 60 fps: still moving, and every frame draws cleanly.
    for (var i = 0; i < 120 * 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (i % 600 == 0) expect(tester.takeException(), isNull);
    }
    expect(tester.hasRunningAnimations, true);
    // Streak text changes over a loop rather than freezing on one value.
    final seen = <String>{};
    for (var i = 0; i < 90; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      seen.add(
        tester.widgetList<Text>(find.textContaining('day streak')).single.data!,
      );
    }
    expect(seen.length, greaterThan(4));
    await tester.pumpWidget(const SizedBox());
  });
}
