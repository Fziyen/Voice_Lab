// Leaving a saved recording must never ask to delete it.
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/core/models/voice_preferences.dart';
import 'package:voice_trainer/features/practice_sessions/practice_log.dart';
import 'package:voice_trainer/features/practice_sessions/practice_preferences.dart';
import 'package:voice_trainer/features/practice_sessions/practice_session_controller.dart';
import 'package:voice_trainer/features/practice_sessions/practice_session_screen.dart';
import 'package:voice_trainer/features/practice_sessions/session_analysis.dart';
import 'package:voice_trainer/features/practice_sessions/session_replay_controller.dart';
import 'package:voice_trainer/features/practice_sessions/session_repository.dart';
import 'practice_session_test.dart' show tone, FakeSessionPlayer;
import 'test_doubles.dart';

/// A player whose pause never answers, like a native player stuck mid-call.
class StuckPausePlayer extends FakeSessionPlayer {
  @override
  Future<void> pause() => Completer<void>().future;
}

void main() {
  for (final stuck in [false, true]) {
    testWidgets('a saved session leaves without a delete prompt, now and later'
        '${stuck ? ' (player stuck)' : ''}', (tester) async {
      final root = await tester.runAsync(
        () => Directory.systemTemp.createTemp('saved-leave-'),
      );
      addTearDown(() => root!.delete(recursive: true));
      final repo = SessionRepository(root!);
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(navigatorKey: nav, home: const Text('Home')),
      );
      Future<void> settle(bool Function() done) async {
        for (var i = 0; i < 150 && !done(); i++) {
          await tester.pump(const Duration(milliseconds: 50));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
        }
        await tester.pump();
      }

      Future<void> show(PracticeSessionController c) async {
        unawaited(
          nav.currentState!.push(
            MaterialPageRoute<void>(
              builder: (_) => PracticeSessionScreen(
                controller: c,
                preferences: const VoicePreferences().withAudioConsent(
                  DateTime.utc(2026, 10, 19),
                ),
                practicePreferences: PracticePreferences(write: (_) async {}),
                defaultText: 'Read at your own pace.',
                replayFactory: (path, session) => SessionReplayController(
                  path,
                  session,
                  player: stuck ? StuckPausePlayer() : FakeSessionPlayer(),
                  reader: (_, at, d, v) async =>
                      ReplayWindow(const [], null, const [], 0, d),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> leaveExpectingNoPrompt() async {
        await tester.tap(find.byTooltip('Leave practice session'));
        await settle(() => find.text('Home').evaluate().isNotEmpty);
        await tester.pumpAndSettle();
        expect(find.text('Delete saved session?'), findsNothing);
        expect(find.text('Discard recording?'), findsNothing);
        expect(find.text('Home'), findsOneWidget);
      }

      // Record, review and save.
      final capture = FakeCapture();
      final c = PracticeSessionController(
        capture,
        repo,
        processorFactory: (_) async => FakeProcessor(),
        practiceLog: PracticeLog(read: () async => null, write: (_) async {}),
      )..consent = true;
      await show(c);
      await tester.runAsync(c.start);
      await tester.runAsync(() async {
        capture.stream.add(tone(48000));
        await c.writer!.drain();
      });
      await tester.runAsync(c.stop);
      await settle(() => c.state == PracticeState.results && !c.busy);
      expect(c.state, PracticeState.results);
      // Listen back first, as you would before saving.
      await tester.ensureVisible(find.text('Play').first);
      await tester.tap(find.text('Play').first);
      await settle(() => !c.busy);
      await tester.ensureVisible(find.text('Save Session'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Session'));
      await settle(() => c.saved && !c.busy);
      expect(c.saved, isTrue, reason: 'save error: ${c.error}');
      await leaveExpectingNoPrompt();
      await tester.runAsync(c.shutdown);

      // Later: reopen it from the saved list, review, and go back.
      final entries = await tester.runAsync(repo.list);
      final entry = entries!.single;
      expect(entry.saved, isTrue);
      final again = PracticeSessionController(
        FakeCapture(),
        repo,
        processorFactory: (_) async => FakeProcessor(),
        practiceLog: PracticeLog(read: () async => null, write: (_) async {}),
      );
      await tester.runAsync(
        () => again.open(entry.session!, isSaved: entry.saved),
      );
      await show(again);
      expect(again.saved, isTrue);
      await leaveExpectingNoPrompt();
      expect(
        (await tester.runAsync(repo.list))!.single.saved,
        isTrue,
        reason: 'the saved recording is still there',
      );
      await tester.runAsync(again.shutdown);
      // Let any player-call timeouts run out.
      await tester.pump(const Duration(seconds: 7));
    });
  }
}
