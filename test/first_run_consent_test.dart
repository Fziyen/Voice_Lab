import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/core/audio/microphone_permission_service.dart';
import 'package:voice_trainer/core/models/local_audio_agreement.dart';
import 'package:voice_trainer/core/models/voice_preferences.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_controller.dart';
import 'package:voice_trainer/features/onboarding/introduction_screen.dart';
import 'package:voice_trainer/main.dart';
import 'test_doubles.dart';
import 'ui_milestone_test.dart' show EmptySessionRepository;
import 'voice_preferences_test.dart' show MemoryPreferencesStore;

class FixtureMicrophonePermission implements MicrophonePermissionService {
  int requests = 0;
  bool allowed = true;
  Object? failure;
  Completer<bool>? pending;
  @override
  Future<bool> request() async {
    requests++;
    if (failure != null) throw failure!;
    return pending == null ? allowed : await pending!.future;
  }
}

class AttemptedPreferencesStore extends MemoryPreferencesStore {
  final attempts = <VoicePreferences>[];
  @override
  Future<void> save(VoicePreferences preferences) async {
    attempts.add(preferences);
    await super.save(preferences);
  }
}

class FirstRunFixture {
  FirstRunFixture(this.store, this.permission) : capture = FakeCapture() {
    controller = LiveAnalysisController(
      capture,
      processorFactory: (_) async => FakeProcessor(),
    );
  }
  final MemoryPreferencesStore store;
  final FixtureMicrophonePermission permission;
  final FakeCapture capture;
  late final LiveAnalysisController controller;
  Widget app() => VoiceLabApp(
    preferencesStore: store,
    controller: controller,
    sessionRepository: EmptySessionRepository(),
    microphonePermission: permission,
  );
  Future<void> launch(WidgetTester tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
  }

  Future<void> relaunch(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await launch(tester);
  }
}

Future<FirstRunFixture> firstRun(
  WidgetTester tester, {
  MemoryPreferencesStore? store,
  FixtureMicrophonePermission? permission,
}) async {
  final fixture = FirstRunFixture(
    store ?? MemoryPreferencesStore(),
    permission ?? FixtureMicrophonePermission(),
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(fixture.controller.shutdown);
    fixture.controller.dispose();
  });
  await fixture.launch(tester);
  return fixture;
}

Future<void> tapLabel(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label));
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

/// After the agreement: skip reminders and finish on the last page.
Future<void> finishSetup(WidgetTester tester) async {
  expect(find.text('Want a gentle nudge to practise?'), findsOneWidget);
  await tapLabel(tester, 'Not now');
  expect(find.text('You\'re all set'), findsOneWidget);
  await tapLabel(tester, 'Start practising');
}

void main() {
  testWidgets('first boot can skip the tutorial but cannot skip agreement', (
    tester,
  ) async {
    final fixture = await firstRun(tester);
    expect(find.text('Welcome to Voice Lab'), findsOneWidget);
    expect(fixture.permission.requests, 0);
    expect(fixture.capture.streams, isEmpty);
    await tapLabel(tester, 'Skip onboarding');
    expect(find.text('Your recordings, your choice'), findsOneWidget);
    expect(find.text(localAudioAgreementText), findsOneWidget);
    expect(find.text('Agree and enable microphone'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-greeting')), findsNothing);
    expect(fixture.store.encoded, isNull);
    expect(find.text('Skip onboarding'), findsNothing);
    expect(find.text('Agree and enable microphone'), findsOneWidget);
    expect(fixture.permission.requests, 0);
    expect(fixture.capture.streams, isEmpty);
    expect(fixture.store.encoded, isNull);
  });

  testWidgets(
    'explicit agreement requests permission without starting PCM and persists once',
    (tester) async {
      final permission = FixtureMicrophonePermission()
        ..pending = Completer<bool>();
      final fixture = await firstRun(tester, permission: permission);
      await tapLabel(tester, 'Skip onboarding');
      expect(permission.requests, 0);
      await tester.ensureVisible(find.text('Agree and enable microphone'));
      await tester.tap(find.text('Agree and enable microphone'));
      await tester.pump();
      expect(permission.requests, 1);
      expect(fixture.capture.streams, isEmpty);
      expect(fixture.store.encoded, isNull);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      permission.pending!.complete(true);
      await tester.pumpAndSettle();
      // Nothing is saved until the last page.
      expect(fixture.store.encoded, isNull);
      await finishSetup(tester);
      expect(find.byKey(const ValueKey('home-greeting')), findsOneWidget);
      final saved = await fixture.store.load();
      expect(saved.onboardingComplete, true);
      expect(saved.hasAudioConsent, true);
      expect(saved.audioConsentVersion, localAudioAgreementVersion);
      expect(saved.audioConsentAcceptedAt!.isUtc, true);
      expect(fixture.capture.streams, isEmpty);
      await fixture.relaunch(tester);
      expect(find.byKey(const ValueKey('home-greeting')), findsOneWidget);
      expect(find.text('Agree and enable microphone'), findsNothing);
      expect(permission.requests, 1);
      expect(fixture.capture.streams, isEmpty);
      expect(
        (await fixture.store.load()).audioConsentAcceptedAt,
        saved.audioConsentAcceptedAt,
      );
    },
  );

  for (final throwsPermissionError in [false, true]) {
    testWidgets(
      'permission ${throwsPermissionError ? 'error' : 'denial'} can continue offline without capture',
      (tester) async {
        final permission = FixtureMicrophonePermission()..allowed = false;
        if (throwsPermissionError) {
          permission.failure = StateError('Synthetic permission failure');
        }
        final fixture = await firstRun(tester, permission: permission);
        await tapLabel(tester, 'Skip onboarding');
        await tapLabel(tester, 'Agree and enable microphone');
        expect(find.text('Retry microphone permission'), findsOneWidget);
        expect(find.text('Continue without microphone'), findsOneWidget);
        expect(
          find.textContaining(
            throwsPermissionError
                ? 'Could not request microphone access.'
                : 'Microphone access is off.',
          ),
          findsOneWidget,
        );
        expect(permission.requests, 1);
        expect(fixture.store.encoded, isNull);
        expect(fixture.capture.streams, isEmpty);
        await tapLabel(tester, 'Continue without microphone');
        expect(fixture.store.encoded, isNull);
        await finishSetup(tester);
        expect(find.byKey(const ValueKey('home-greeting')), findsOneWidget);
        expect((await fixture.store.load()).hasAudioConsent, true);
        expect(fixture.capture.capturing, false);
        await fixture.relaunch(tester);
        expect(find.byKey(const ValueKey('home-greeting')), findsOneWidget);
        expect(permission.requests, 1);
        expect(fixture.capture.streams, isEmpty);
      },
    );
  }

  testWidgets(
    'saving setup can retry without repeating the OS permission request',
    (tester) async {
      final store = AttemptedPreferencesStore()..failSave = true;
      final fixture = await firstRun(tester, store: store);
      await tapLabel(tester, 'Skip onboarding');
      await tapLabel(tester, 'Agree and enable microphone');
      await finishSetup(tester);
      expect(find.textContaining('Could not save setup.'), findsOneWidget);
      expect(find.text('Start practising'), findsOneWidget);
      expect(store.encoded, isNull);
      expect(store.attempts, hasLength(1));
      final acceptedAt = store.attempts.single.audioConsentAcceptedAt;
      expect(acceptedAt, isNotNull);
      expect(fixture.permission.requests, 1);
      store.failSave = false;
      await tapLabel(tester, 'Start practising');
      expect(find.byKey(const ValueKey('home-greeting')), findsOneWidget);
      expect(fixture.permission.requests, 1);
      expect((await store.load()).audioConsentAcceptedAt, acceptedAt);
      expect(fixture.capture.streams, isEmpty);
    },
  );

  testWidgets(
    'legacy completed setup requests the new agreement once and preserves preferences',
    (tester) async {
      const original = VoicePreferences(
        onboardingComplete: true,
        goal: VoiceGoal.masculinize,
        lower: 123,
        upper: 198,
        appearance: AppAppearance.light,
        showFormants: false,
        showPitchBands: false,
        showSpectrogram: false,
        practiceGoals: [PracticeGoal.resonance, PracticeGoal.reading],
      );
      final legacy = jsonDecode(original.encode()) as Map<String, dynamic>
        ..remove('audioConsentVersion')
        ..remove('audioConsentAcceptedAt');
      final store = MemoryPreferencesStore()..encoded = jsonEncode(legacy);
      final fixture = await firstRun(tester, store: store);
      expect(find.text('Your recordings, your choice'), findsOneWidget);
      expect(find.text('Welcome to Voice Lab'), findsNothing);
      expect(fixture.permission.requests, 0);
      await tapLabel(tester, 'Agree and enable microphone');
      await finishSetup(tester);
      final saved = await store.load();
      expect(saved.hasAudioConsent, true);
      expect(saved.goal, original.goal);
      expect(saved.lower, original.lower);
      expect(saved.upper, original.upper);
      expect(saved.appearance, original.appearance);
      expect(saved.showFormants, original.showFormants);
      expect(saved.showPitchBands, original.showPitchBands);
      expect(saved.showSpectrogram, original.showSpectrogram);
      expect(saved.practiceGoals, original.practiceGoals);
      await fixture.relaunch(tester);
      expect(find.byKey(const ValueKey('home-greeting')), findsOneWidget);
      expect(fixture.permission.requests, 1);
      expect(fixture.capture.streams, isEmpty);
    },
  );

  testWidgets(
    'reopening an accepted introduction never requests microphone permission again',
    (tester) async {
      final permission = FixtureMicrophonePermission()
        ..failure = StateError('Must never request permission on reopening');
      final accepted = const VoicePreferences(
        onboardingComplete: true,
      ).withAudioConsent(DateTime.utc(2026, 10, 19));
      final completions = <VoicePreferences>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => IntroductionScreen(
                      initial: accepted,
                      reopened: true,
                      microphonePermission: permission,
                      onComplete: (value) async => completions.add(value),
                    ),
                  ),
                ),
                child: const Text('Review introduction'),
              ),
            ),
          ),
        ),
      );
      await tapLabel(tester, 'Review introduction');
      await tapLabel(tester, 'Close introduction');
      expect(find.text('Review introduction'), findsOneWidget);
      expect(permission.requests, 0);
      await tapLabel(tester, 'Review introduction');
      await tapLabel(tester, 'Get started');
      for (var i = 0; i < 4; i++) {
        await tapLabel(tester, 'Continue');
      }
      expect(
        find.textContaining('Your local audio agreement is already saved.'),
        findsOneWidget,
      );
      expect(find.text('Agree and enable microphone'), findsNothing);
      await tapLabel(tester, 'Continue');
      await tapLabel(tester, 'Not now');
      await tapLabel(tester, 'Done');
      expect(find.text('Review introduction'), findsOneWidget);
      expect(permission.requests, 0);
      expect(completions, hasLength(2));
      expect(
        completions.every(
          (value) =>
              value.audioConsentAcceptedAt == accepted.audioConsentAcceptedAt,
        ),
        true,
      );
    },
  );

  test('agreement metadata round-trips in UTC and survives goals updates', () {
    final accepted = const VoicePreferences(
      lower: 110,
      upper: 210,
    ).withAudioConsent(DateTime.parse('2026-10-19T12:00:00+03:00'));
    final updated = accepted.withGoals([
      PracticeGoal.resonance,
    ], complete: true);
    final loaded = VoicePreferences.decode(updated.encode());
    expect(loaded.hasAudioConsent, true);
    expect(loaded.audioConsentVersion, localAudioAgreementVersion);
    expect(loaded.audioConsentAcceptedAt, DateTime.utc(2026, 10, 19, 9));
    expect(loaded.onboardingComplete, true);
    expect(loaded.lower, 110);
    expect(loaded.upper, 210);
    expect(loaded.practiceGoals, [PracticeGoal.resonance]);
  });

  test(
    'missing legacy agreement stays unaccepted; malformed agreement fails closed',
    () {
      final base =
          jsonDecode(const VoicePreferences(onboardingComplete: true).encode())
              as Map<String, dynamic>;
      final legacy = Map<String, dynamic>.of(base)
        ..remove('audioConsentVersion')
        ..remove('audioConsentAcceptedAt');
      expect(
        VoicePreferences.decode(jsonEncode(legacy)).hasAudioConsent,
        false,
      );
      const timestamp = '2026-10-19T09:00:00.000Z';
      for (final patch in [
        {'audioConsentVersion': -1},
        {
          'audioConsentVersion': localAudioAgreementVersion + 1,
          'audioConsentAcceptedAt': timestamp,
        },
        {'audioConsentVersion': '1', 'audioConsentAcceptedAt': timestamp},
        {'audioConsentVersion': true, 'audioConsentAcceptedAt': timestamp},
        {'audioConsentVersion': 1, 'audioConsentAcceptedAt': null},
        {
          'audioConsentVersion': 1,
          'audioConsentAcceptedAt': 'invalid-timestamp',
        },
        {'audioConsentVersion': 1, 'audioConsentAcceptedAt': 123},
        {
          'audioConsentVersion': 1,
          'audioConsentAcceptedAt': '2026-01-42T09:00:00.000Z',
        },
        {
          'audioConsentVersion': 1,
          'audioConsentAcceptedAt': '2026-10-19T09:00:00',
        },
        {'audioConsentVersion': 0, 'audioConsentAcceptedAt': timestamp},
      ]) {
        expect(
          () => VoicePreferences.decode(jsonEncode({...base, ...patch})),
          throwsFormatException,
          reason: '$patch',
        );
      }
    },
  );
}
