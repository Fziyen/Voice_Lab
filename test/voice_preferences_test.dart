import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/core/models/voice_preferences.dart';
import 'package:voice_trainer/core/storage/voice_preferences_store.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_controller.dart';
import 'package:voice_trainer/features/live_analysis/pitch_bands.dart';
import 'package:voice_trainer/main.dart';
import 'test_doubles.dart';

class MemoryPreferencesStore implements VoicePreferencesStore {
  String? encoded;
  bool failLoad = false, failSave = false;
  @override
  Future<VoicePreferences> load() async {
    if (failLoad) throw StateError('Test load failure');
    return encoded == null
        ? const VoicePreferences()
        : VoicePreferences.decode(encoded!);
  }

  @override
  Future<void> save(VoicePreferences preferences) async {
    if (failSave) throw StateError('Test write failure');
    encoded = preferences.encode();
  }
}

void main() {
  test('presets and custom/cleared ranges survive serialized cold loads', () {
    for (final goal in VoiceGoal.values) {
      final loaded = VoicePreferences.decode(
        VoicePreferences.forGoal(goal).encode(),
      );
      expect(loaded.onboardingComplete, isTrue);
      expect(loaded.goal, goal);
      expect(loaded.lower, goal.lower);
      expect(loaded.upper, goal.upper);
    }
    final saved = VoicePreferences.decode(
      const VoicePreferences(
        onboardingComplete: true,
        goal: VoiceGoal.feminize,
        lower: 165,
        upper: 235,
        showFormants: false,
        showPitchBands: false,
      ).encode(),
    );
    expect(saved.lower, 165);
    expect(saved.showFormants, isFalse);
    expect(saved.showPitchBands, isFalse);
    final cleared = VoicePreferences.decode(
      const VoicePreferences(
        onboardingComplete: true,
        goal: VoiceGoal.feminize,
      ).encode(),
    );
    expect(cleared.lower, isNull);
    expect(cleared.onboardingComplete, isTrue);
  });
  test(
    'invalid or future preferences fail explicitly instead of corrupting goals',
    () {
      final valid =
          jsonDecode(VoicePreferences.forGoal(VoiceGoal.feminize).encode())
              as Map<String, dynamic>;
      for (final patch in [
        {'version': 2},
        {'goal': 'unknown'},
        {'lower': '180'},
        {'upper': null},
        {'lower': 250, 'upper': 150},
        {'lower': 60},
        {'upper': 700},
        {'complete': 1},
      ]) {
        expect(
          () => VoicePreferences.decode(jsonEncode({...valid, ...patch})),
          throwsFormatException,
        );
      }
    },
  );
  test(
    'pitch colours use current valid band; missing/outside values are neutral',
    () {
      expect(PitchBands.at(100), PitchBand.masculine);
      expect(PitchBands.at(145), PitchBand.androgynous);
      expect(PitchBands.at(175), PitchBand.feminine);
      expect(PitchBands.at(280), PitchBand.feminine);
      for (final value in [null, double.nan, double.infinity, 65.0, 281.0]) {
        expect(PitchBands.at(value), isNull);
      }
      final colors = ColorScheme.fromSeed(seedColor: Colors.teal);
      expect(PitchBands.forPitch(null, colors), colors.onSurfaceVariant);
      expect(PitchBands.forPitch(200, colors, enabled: false), colors.primary);
    },
  );

  for (final step in [0, 1, 3]) {
    testWidgets(
      'first launch skips tutorial page $step but requires one agreement and no capture',
      (tester) async {
        final store = MemoryPreferencesStore();
        final permission = FakeMicrophonePermission();
        final capture = FakeCapture();
        final controller = LiveAnalysisController(
          capture,
          processorFactory: (_) async => FakeProcessor(),
        );
        await tester.pumpWidget(
          VoiceLabApp(
            preferencesStore: store,
            controller: controller,
            microphonePermission: permission,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Welcome to Voice Lab'), findsOneWidget);
        Future<void> tap(String label) async {
          await tester.ensureVisible(find.text(label));
          await tester.tap(find.text(label));
          await tester.pumpAndSettle();
        }

        // Welcome → direction → live → practice, then skip from there.
        const route = ['Get started', 'Just exploring', 'Continue', 'Continue'];
        for (final label in route.take(step == 3 ? 4 : step)) {
          await tap(label);
        }
        await tap('Skip onboarding');
        expect(find.byKey(const ValueKey('home-greeting')), findsNothing);
        expect(permission.requests, 0);
        await tap('Agree and enable microphone');
        expect(permission.requests, 1);
        await tap('Not now');
        await tap('Start practising');
        expect((await store.load()).hasAudioConsent, isTrue);
        expect(find.byKey(const ValueKey('home-greeting')), findsOneWidget);
        expect(capture.capturing, false);
        expect((await store.load()).lower, isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        await tester.pumpWidget(
          VoiceLabApp(
            preferencesStore: store,
            controller: controller,
            microphonePermission: permission,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Welcome to Voice Lab'), findsNothing);
        expect(capture.capturing, false);
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(controller.shutdown);
        controller.dispose();
      },
    );
  }
  testWidgets('failed onboarding save remains retryable without capture', (
    tester,
  ) async {
    final store = MemoryPreferencesStore()..failSave = true;
    final permission = FakeMicrophonePermission();
    final controller = LiveAnalysisController(
      FakeCapture(),
      processorFactory: (_) async => FakeProcessor(),
    );
    await tester.pumpWidget(
      VoiceLabApp(
        preferencesStore: store,
        controller: controller,
        microphonePermission: permission,
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Skip onboarding'));
    await tester.tap(find.text('Skip onboarding'));
    await tester.pumpAndSettle();
    for (final label in [
      'Agree and enable microphone',
      'Not now',
      'Start practising',
    ]) {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('Could not save setup'), findsOneWidget);
    expect(store.encoded, isNull);
    expect(controller.active, false);
    store.failSave = false;
    expect(permission.requests, 1);
    await tester.ensureVisible(find.text('Start practising'));
    await tester.tap(find.text('Start practising'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-greeting')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(controller.shutdown);
    controller.dispose();
  });
  testWidgets('load errors preserve stored choice and offer retry', (
    tester,
  ) async {
    final store = MemoryPreferencesStore()
      ..encoded = VoicePreferences.forGoal(
        VoiceGoal.masculinize,
      ).withAudioConsent(DateTime.utc(2026, 10, 19)).encode()
      ..failLoad = true;
    final controller = LiveAnalysisController(
      FakeCapture(),
      processorFactory: (_) async => FakeProcessor(),
    );
    await tester.pumpWidget(
      VoiceLabApp(preferencesStore: store, controller: controller),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Could not load your preferences'),
      findsOneWidget,
    );
    expect(find.text('Start'), findsNothing);
    store.failLoad = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Live analysis'));
    await tester.pumpAndSettle();
    expect(find.text('Your range: 90–140 Hz'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(controller.shutdown);
    controller.dispose();
  });

  testWidgets('edited target and view preferences survive app relaunch', (
    tester,
  ) async {
    final store = MemoryPreferencesStore()
      ..encoded = VoicePreferences.forGoal(
        VoiceGoal.feminize,
      ).withAudioConsent(DateTime.utc(2026, 10, 19)).encode();
    final controller = LiveAnalysisController(
      FakeCapture(),
      processorFactory: (_) async => FakeProcessor(),
    );
    await tester.pumpWidget(
      VoiceLabApp(preferencesStore: store, controller: controller),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(TextField, 'Lower Hz'));
    await tester.enterText(find.widgetWithText(TextField, 'Lower Hz'), '165');
    await tester.enterText(find.widgetWithText(TextField, 'Upper Hz'), '240');
    await tester.ensureVisible(find.text('Apply range'));
    await tester.tap(find.text('Apply range'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Show pitch reference bands'));
    await tester.tap(find.text('Show pitch reference bands'));
    await tester.pumpAndSettle();
    final saved = await store.load();
    expect(saved.lower, 165);
    expect(saved.upper, 240);
    expect(saved.showPitchBands, isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await tester.pumpWidget(
      VoiceLabApp(preferencesStore: store, controller: controller),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Live analysis'));
    await tester.pumpAndSettle();
    expect(find.text('Your range: 165–240 Hz'), findsOneWidget);
    expect(find.text('Your voice, your direction'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(controller.shutdown);
    controller.dispose();
  });
}
