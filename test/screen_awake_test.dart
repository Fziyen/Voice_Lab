import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/core/audio/screen_awake.dart';
import 'package:voice_trainer/core/models/voice_preferences.dart';
import 'package:voice_trainer/features/practice_sessions/practice_preferences.dart';
import 'package:voice_trainer/features/practice_sessions/practice_session_controller.dart';
import 'package:voice_trainer/features/practice_sessions/practice_session_screen.dart';
import 'package:voice_trainer/features/practice_sessions/session_repository.dart';
import 'test_doubles.dart';
import 'practice_session_test.dart' show tone;

void main() {
  final applied = <bool>[];
  setUp(() {
    applied.clear();
    ScreenAwake.apply = (on) async => applied.add(on);
  });

  test('stays on until every user has let go', () async {
    final mic = Object(), player = Object();
    ScreenAwake.hold(mic);
    ScreenAwake.hold(player);
    ScreenAwake.hold(mic); // Holding twice counts once.
    expect(ScreenAwake.held, true);
    ScreenAwake.release(mic);
    expect(ScreenAwake.held, true);
    ScreenAwake.release(player);
    expect(ScreenAwake.held, false);
    ScreenAwake.release(player); // Releasing again is harmless.
    await pumpEventQueue();
    expect(applied, [true, false]);
  });

  test('changes are applied in order even if one fails', () async {
    var calls = 0;
    ScreenAwake.apply = (on) async {
      calls++;
      applied.add(on);
      if (calls == 1) throw StateError('no wakelock here');
    };
    final a = Object();
    ScreenAwake.hold(a);
    ScreenAwake.release(a);
    ScreenAwake.hold(a);
    await pumpEventQueue();
    expect(applied, [true, false, true]);
    ScreenAwake.release(a);
    await pumpEventQueue();
  });

  testWidgets('the screen stays on during a practice recording, paused too', (
    tester,
  ) async {
    final dir = await tester.runAsync(
      () => Directory.systemTemp.createTemp('awake-test-'),
    );
    final capture = FakeCapture(),
        c = PracticeSessionController(
          capture,
          SessionRepository(dir!),
          processorFactory: (_) async => FakeProcessor(),
        )..consent = true;
    await tester.pumpWidget(
      MaterialApp(
        home: PracticeSessionScreen(
          controller: c,
          preferences: const VoicePreferences().withAudioConsent(
            DateTime.utc(2026, 10, 19),
          ),
          // The old opt-out no longer turns it off.
          practicePreferences: PracticePreferences(write: (_) async {})
            ..keepAwake = false,
          defaultText: 'Rainbow',
        ),
      ),
    );
    expect(ScreenAwake.held, false);
    await tester.runAsync(c.start);
    await tester.pump();
    expect(ScreenAwake.held, true);
    await tester.runAsync(() async {
      capture.stream.add(tone(9600));
      await c.pause();
    });
    await tester.pump();
    expect(capture.capturing, false);
    expect(ScreenAwake.held, true, reason: 'paused recordings stay awake');
    await tester.pumpWidget(const SizedBox());
    expect(ScreenAwake.held, false);
    await tester.runAsync(() async {
      await c.discard();
      await c.shutdown();
      c.dispose();
      await dir.delete(recursive: true);
    });
  });
}
