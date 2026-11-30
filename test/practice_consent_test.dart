import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/lab_select.dart';
import 'package:voice_trainer/core/models/voice_preferences.dart';
import 'package:voice_trainer/features/practice_sessions/practice_preferences.dart';
import 'package:voice_trainer/features/practice_sessions/practice_session_controller.dart';
import 'package:voice_trainer/features/practice_sessions/practice_session_screen.dart';
import 'package:voice_trainer/features/practice_sessions/session_models.dart';
import 'package:voice_trainer/features/practice_sessions/session_repository.dart';

import 'test_doubles.dart';

void main() {
  final accepted = const VoicePreferences().withAudioConsent(
    DateTime.utc(2026, 10, 19),
  );

  Widget screen(
    PracticeSessionController controller,
    PracticePreferences practicePreferences,
    VoicePreferences preferences,
  ) => MaterialApp(
    home: PracticeSessionScreen(
      controller: controller,
      practicePreferences: practicePreferences,
      preferences: preferences,
      defaultText: 'Read at your own pace.',
    ),
  );

  FilledButton startButton(WidgetTester tester) => tester.widget<FilledButton>(
    find.widgetWithText(FilledButton, 'Start recording'),
  );

  testWidgets(
    'practice uses first-run agreement without graph or reading checkboxes',
    (tester) async {
      final capture = FakeCapture();
      final controller = PracticeSessionController(
        capture,
        SessionRepository(Directory('/private/tmp/unused-practice-consent')),
        processorFactory: (_) async => FakeProcessor(),
      );
      final practice = PracticePreferences(write: (_) async {});
      expect(controller.consent, false);
      await tester.pumpWidget(screen(controller, practice, accepted));
      expect(controller.consent, true);
      expect(startButton(tester).onPressed, isNotNull);
      expect(find.byType(CheckboxListTile), findsNothing);
      expect(
        capture.streams,
        isEmpty,
        reason: 'Opening practice never records',
      );
      expect(
        find.textContaining(
          'Recorded on this device. Keep it with Save Session',
        ),
        findsOneWidget,
      );

      await tester.tap(find.byType(LabSelect<SessionDisplay>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reading').last);
      await tester.pumpAndSettle();
      expect(find.byType(CheckboxListTile), findsNothing);
      expect(startButton(tester).onPressed, isNotNull);
      expect(
        find.textContaining(
          'Recorded on this device. Keep it with Save Session',
        ),
        findsOneWidget,
      );
      expect(capture.streams, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(controller.shutdown);
      controller.dispose();
    },
  );

  testWidgets('missing central agreement overrides pre-set recording consent', (
    tester,
  ) async {
    final capture = FakeCapture();
    final controller = PracticeSessionController(
      capture,
      SessionRepository(Directory('/private/tmp/unused-practice-no-consent')),
      processorFactory: (_) async => FakeProcessor(),
    )..consent = true;
    await tester.pumpWidget(
      screen(
        controller,
        PracticePreferences(write: (_) async {}),
        const VoicePreferences(onboardingComplete: true),
      ),
    );
    expect(controller.consent, false);
    expect(startButton(tester).onPressed, isNull);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(
      find.text('Complete the one-time audio setup before recording.'),
      findsOneWidget,
    );
    await tester.runAsync(controller.start);
    expect(capture.streams, isEmpty);
    expect(controller.session, isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(controller.shutdown);
    controller.dispose();
  });

  testWidgets('first-run grant updates stop active practice when withdrawn', (
    tester,
  ) async {
    final root = await tester.runAsync(
      () => Directory.systemTemp.createTemp('practice-consent-test-'),
    );
    final capture = FakeCapture();
    final controller = PracticeSessionController(
      capture,
      SessionRepository(root!),
      processorFactory: (_) async => FakeProcessor(),
    );
    final practice = PracticePreferences(write: (_) async {});
    await tester.pumpWidget(
      screen(controller, practice, const VoicePreferences()),
    );
    expect(startButton(tester).onPressed, isNull);
    await tester.pumpWidget(screen(controller, practice, accepted));
    expect(controller.consent, true);
    expect(startButton(tester).onPressed, isNotNull);
    await tester.runAsync(controller.start);
    await tester.pump();
    expect(capture.capturing, true);
    expect(controller.state, PracticeState.recording);

    await tester.pumpWidget(
      screen(controller, practice, const VoicePreferences()),
    );
    for (var i = 0; i < 100 && controller.busy; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(controller.busy, false);
    expect(controller.consent, false);
    expect(capture.capturing, false);
    expect(capture.stops, greaterThan(0));
    expect(controller.state, isNot(PracticeState.recording));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    // Withdrawal begins Stop in the widget's fake-async zone. Its writer's
    // cached close future belongs to that zone, so cleanup must keep pumping
    // it rather than await the cached future inside runAsync.
    Future<void> finish(Future<void> Function() operation) async {
      var completed = false;
      unawaited(operation().then((_) => completed = true));
      for (var i = 0; i < 100 && !completed; i++) {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      await tester.pump();
      expect(completed, true, reason: 'Practice cleanup did not settle');
    }

    await finish(controller.discard);
    await finish(controller.shutdown);
    controller.dispose();
    await tester.runAsync(() => root.delete(recursive: true));
  });
}
