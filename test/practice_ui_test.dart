import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/lab_select.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/core/models/voice_preferences.dart';
import 'package:voice_trainer/features/history/history_screen.dart';
import 'package:voice_trainer/features/practice_sessions/practice_preferences.dart';
import 'package:voice_trainer/features/practice_sessions/practice_session_controller.dart';
import 'package:voice_trainer/features/practice_sessions/practice_session_screen.dart';
import 'package:voice_trainer/features/practice_sessions/session_analysis.dart';
import 'package:voice_trainer/features/practice_sessions/session_models.dart';
import 'package:voice_trainer/features/practice_sessions/session_replay_controller.dart';
import 'package:voice_trainer/features/practice_sessions/session_repository.dart';

import 'practice_session_test.dart' show FakeSessionPlayer, metadata, tone;
import 'test_doubles.dart';

void main() {
  testWidgets(
    'Rainbow asset preserves complete wording with paragraph formatting',
    (tester) async {
      final text = await rootBundle.loadString(
        'assets/practice/rainbow_passage.txt',
      );
      expect(
        text.replaceAll(RegExp(r'\s+'), ''),
        contains('nooneeverfindsit.Whenamanlooks'),
      );
      expect(text.trim(), endsWith('little or no green or blue.'));
      expect(
        sha256
            .convert(utf8.encode(text.replaceAll(RegExp(r'\s+'), '')))
            .toString(),
        '9c417df8d644c7d2b0c964997e49b6afa6893f636b200b1ca60c976db7502c76',
      );
    },
  );
  test(
    'long custom passage, preferences, restore and serialized saves persist',
    () async {
      String? encoded;
      final p = await PracticePreferences.load(
        read: () async => encoded,
        write: (s) async {
          await Future<void>.delayed(Duration.zero);
          encoded = s;
        },
      );
      p.text = List.filled(
        10000,
        'A comfortable practice paragraph.',
      ).join('\n');
      p.fontSize = 34;
      p.lineHeight = 1.8;
      p.liveMask = 5;
      p.replayMask = 2;
      p.categories = const PitchCategories(lower: 130, upper: 210);
      final first = p.save();
      p.text = 'Changed';
      final second = p.save();
      await first;
      await second;
      final loaded = await PracticePreferences.load(
        read: () async => encoded,
        write: (s) async => encoded = s,
      );
      expect(loaded.text, 'Changed');
      expect(loaded.liveMask, 5);
      expect(loaded.replayMask, 2);
      expect(loaded.categories.upper, 210);
      expect(loaded.fontSize, 34);
      loaded.text = null;
      await loaded.save();
      expect(
        (await PracticePreferences.load(read: () async => encoded)).text,
        isNull,
      );
      expect(
        PracticePreferences.load(read: () async => '{}'),
        throwsFormatException,
      );
    },
  );
  testWidgets(
    'mode switching and reader scroll never stop or restart capture',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final dir = await tester.runAsync(
        () => Directory.systemTemp.createTemp('session-ui-test-'),
      );
      final capture = FakeCapture(),
          c = PracticeSessionController(
            capture,
            SessionRepository(dir!),
            processorFactory: (_) async => FakeProcessor(),
          )..consent = true;
      final prefs = PracticePreferences(
        text: List.filled(100, 'Read at your own pace.').join('\n'),
        write: (_) async {},
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: VoiceLabTheme.dark,
          home: PracticeSessionScreen(
            controller: c,
            preferences: const VoicePreferences().withAudioConsent(
              DateTime.utc(2026, 10, 19),
            ),
            practicePreferences: prefs,
            defaultText: 'Rainbow',
          ),
        ),
      );
      await tester.runAsync(c.start);
      await tester.pump();
      expect(capture.streams.length, 1);
      Future<void> choose(String value) async {
        await tester.tap(find.byType(LabSelect<SessionDisplay>));
        await tester.pumpAndSettle();
        await tester.tap(find.text(value).last);
        await tester.pumpAndSettle();
      }

      for (final mode in ['Pitch', 'Resonance', 'Spectrogram', 'Reading']) {
        await choose(mode);
        expect(capture.capturing, true);
        expect(capture.streams.length, 1);
      }
      // Reading tools are tucked away from the transport; adjusting them never
      // restarts capture or changes the selected view.
      await tester.tap(find.byTooltip('Reading text options'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(LabSelect<double>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Large').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Increase line spacing'));
      await tester.pump();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(prefs.fontSize, 28);
      expect(prefs.lineHeight, closeTo(1.7, .0001));
      expect(capture.streams.length, 1);
      expect(capture.capturing, true);
      await tester.drag(
        find.byKey(const PageStorageKey('practice-reader')),
        const Offset(0, -350),
      );
      await tester.pumpAndSettle();
      final before = tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byKey(const PageStorageKey('practice-reader')),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position
          .pixels;
      expect(before, greaterThan(0));
      await choose('All graphs');
      await choose('Reading');
      final after = tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byKey(const PageStorageKey('practice-reader')),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position
          .pixels;
      expect(after, closeTo(before, 1));
      expect(capture.streams.length, 1);
      await choose('Custom');
      await tester.tap(find.widgetWithText(FilterChip, 'Pitch'));
      await tester.pump();
      expect(prefs.liveMask, 6);
      expect(capture.capturing, true);
      await tester.runAsync(() async {
        capture.stream.add(tone(9600));
        await c.pause();
      });
      await tester.pump();
      expect(c.durationUs, 200000);
      expect(capture.capturing, false);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        await c.discard();
        await c.shutdown();
        c.dispose();
        await dir.delete(recursive: true);
      });
    },
  );
  for (final size in [
    const Size(320, 640),
    const Size(640, 360),
    const Size(1440, 900),
  ]) {
    testWidgets('reading and recorded results fit $size with large text', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final c = PracticeSessionController(
        FakeCapture(),
        SessionRepository(Directory('/private/tmp/unused-results-ui')),
        processorFactory: (_) async => FakeProcessor(),
      );
      final distribution = PitchDistribution(const PitchCategories())
        ..add(testFrame(), 0, 1000000);
      c.session = metadata(
        segments: const [SessionSegment('part-000000.wav', 48000)],
      ).copy(summary: distribution.summary(1000000));
      c.state = PracticeState.results;
      final player = FakeSessionPlayer();
      SessionReplayController? replay;
      await tester.pumpWidget(
        MaterialApp(
          theme: VoiceLabTheme.light,
          home: MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: const TextScaler.linear(2),
            ),
            child: PracticeSessionScreen(
              controller: c,
              preferences: const VoicePreferences().withAudioConsent(
                DateTime.utc(2026, 10, 19),
              ),
              practicePreferences: PracticePreferences(write: (_) async {}),
              defaultText: 'Rainbow',
              replayFactory: (path, s) => replay = SessionReplayController(
                path,
                s,
                player: player,
                reader: (p, at, d, v) async =>
                    ReplayWindow([testFrame()], null, const [.1, .5, .3], 0, d),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Practice session results'), findsOneWidget);
      expect(find.text('Pitch range distribution'), findsOneWidget);
      await tester.tap(find.text('Play'));
      await tester.pumpAndSettle();
      expect(player.resumes, 1);
      await tester.ensureVisible(find.byTooltip('Playback options'));
      await tester.tap(find.byTooltip('Playback options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Playback volume'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      tester.widget<Slider>(find.byType(Slider).last).onChanged!(.35);
      await tester.pumpAndSettle();
      expect(replay!.volume, .35);
      await tester.ensureVisible(find.text('Done'));
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Playback options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stop playback'));
      await tester.pumpAndSettle();
      expect(replay!.playing, false);
      expect(player.pauses, greaterThan(0));
      await tester.ensureVisible(find.text('Save or discard'));
      await tester.tap(find.text('Save or discard'));
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.text('Keep this session')).top,
        inInclusiveRange(0, size.height - 80),
      );
      expect(tester.takeException(), isNull);
      final semantics = tester.ensureSemantics();
      expect(find.byTooltip('Rewind 15 seconds'), findsOneWidget);
      semantics.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(c.shutdown);
      c.dispose();
    });
  }
  testWidgets('history empty, damaged entry and explicit saved-session open', (
    tester,
  ) async {
    final repo = _MemorySessionRepository();
    SessionEntry? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: HistoryScreen(
          repository: repo,
          onAnalyse: () {},
          onOpen: (e) async => opened = e,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No saved sessions'), findsOneWidget);
    repo.entries = [
      SessionEntry(
        'saved',
        true,
        metadata(id: 'saved').copy(name: 'A real saved fixture'),
        null,
      ),
      const SessionEntry('broken', false, null, 'Missing metadata'),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: HistoryScreen(
          key: const ValueKey('reload'),
          repository: repo,
          onAnalyse: () {},
          onOpen: (e) async => opened = e,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Damaged local session'));
    expect(find.text('Damaged local session'), findsOneWidget);
    await tester.ensureVisible(find.text('A real saved fixture'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('A real saved fixture'));
    await tester.pumpAndSettle();
    expect(opened!.id, 'saved');
  });
}

class _MemorySessionRepository extends SessionRepository {
  _MemorySessionRepository()
    : super(Directory('/private/tmp/unused-history-ui'));
  List<SessionEntry> entries = [];
  @override
  Future<List<SessionEntry>> list() async => entries;
}
