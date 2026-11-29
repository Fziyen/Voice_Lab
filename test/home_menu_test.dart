import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/features/practice_sessions/practice_log.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/core/models/voice_preferences.dart';
import 'package:voice_trainer/features/home/home_screen.dart';
import 'package:voice_trainer/features/home/home_tool_tile.dart';
import 'package:voice_trainer/features/practice_sessions/session_models.dart';
import 'package:voice_trainer/features/practice_sessions/session_repository.dart';

/// Only the Home list contract is exercised: no directory or audio is created.
class MenuSessionRepository extends SessionRepository {
  MenuSessionRepository({this.entries = const [], this.failures = 0})
    : super(Directory('/private/tmp/unused-home-menu-test'));

  final List<SessionEntry> entries;
  int failures, reads = 0;

  @override
  Future<List<SessionEntry>> list() async {
    reads++;
    if (failures > 0) {
      failures--;
      throw const FileSystemException('Test history unavailable');
    }
    return entries;
  }
}

Finder menuTile(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(HomeToolTile));

Widget menuApp({
  required HomeScreen home,
  ThemeData? theme,
  double textScale = 1,
}) => MaterialApp(
  theme: theme ?? VoiceLabTheme.dark,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(textScaler: TextScaler.linear(textScale)),
    child: child!,
  ),
  home: Scaffold(body: home),
);

PracticeSession menuSession(String id, {bool analysed = true}) =>
    PracticeSession(
      id: id,
      created: DateTime.utc(2026, 10, 19, 12),
      rate: 48000,
      channels: 1,
      segments: const [SessionSegment('part-000001.wav', 96000)],
      categories: const PitchCategories(),
      name: 'Test session $id',
      summary: analysed ? {'mean_hz': 181.2} : null,
    );

void main() {
  testWidgets(
    'all menu tools are available independently of practice interests',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final selected = <String>[];
      final repository = MenuSessionRepository();
      await tester.pumpWidget(
        menuApp(
          home: HomeScreen(
            repository: repository,
            goals: const [PracticeGoal.pitch],
            onAnalyse: () => selected.add('analysis'),
            onVowels: () => selected.add('vowels'),
            onPitchMatch: () => selected.add('pitch match'),
            onSession: () => selected.add('session'),
            onReading: () => selected.add('reading'),
            onSpectrogram: () => selected.add('spectrogram'),
            onHistory: () => selected.add('history'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      const actions = {
        'Start a practice session': 'session',
        'Live analysis': 'analysis',
        'Guided vowels': 'vowels',
        'Reading practice': 'reading',
        'Spectrogram': 'spectrogram',
        'Pitch match': 'pitch match',
      };
      for (final action in actions.entries) {
        final tile = menuTile(action.key);
        expect(tile, findsOneWidget);
        await tester.ensureVisible(tile);
        await tester.pumpAndSettle();
        // Activate the tile's surface beside its text, rather than a small label.
        final bounds = tester.getRect(tile);
        await tester.tapAt(Offset(bounds.left + 6, bounds.center.dy));
        await tester.pumpAndSettle();
        expect(selected.last, action.value);
      }
      await tester.ensureVisible(find.text('Progress & history'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Progress & history'));
      await tester.pumpAndSettle();
      expect(selected, [...actions.values, 'history']);
      expect(repository.reads, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'tool tiles expose button semantics and support keyboard activation',
    (tester) async {
      final semantics = tester.ensureSemantics();
      var activations = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: VoiceLabTheme.dark,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 300,
                child: HomeToolTile(
                  title: 'Open analysis',
                  description: 'Measured pitch and resonance',
                  icon: Icons.multiline_chart_rounded,
                  accent: VoiceLabTheme.dark.colorScheme.primary,
                  onPressed: () => activations++,
                ),
              ),
            ),
          ),
        ),
      );
      final button = find.byType(OutlinedButton);
      expect(
        tester.getSemantics(button),
        isSemantics(
          label: 'Open analysis\nMeasured pitch and resonance',
          isButton: true,
          isEnabled: true,
          isFocusable: true,
          hasTapAction: true,
        ),
      );
      final bounds = tester.getRect(button);
      expect(bounds.height, greaterThanOrEqualTo(48));
      await tester.tapAt(Offset(bounds.left + 6, bounds.center.dy));
      await tester.pumpAndSettle();
      expect(activations, 1);
      Focus.of(tester.element(find.text('Open analysis'))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(activations, 2);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      semantics.dispose();
    },
  );

  testWidgets('optional unavailable tools remain honestly disabled', (
    tester,
  ) async {
    await tester.pumpWidget(
      menuApp(
        home: HomeScreen(
          repository: MenuSessionRepository(),
          onAnalyse: () {},
          onVowels: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final title in [
      'Start a practice session',
      'Reading practice',
      'Spectrogram',
      'Pitch match',
    ]) {
      final button = find.descendant(
        of: menuTile(title),
        matching: find.byType(OutlinedButton),
      );
      expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
    }
  });

  testWidgets('menu layouts fit phone, tablet and desktop in both themes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final theme in [VoiceLabTheme.dark, VoiceLabTheme.light]) {
      for (final width in [320.0, 390.0, 768.0, 1440.0]) {
        for (final scale in [1.0, 2.0, 3.0]) {
          final description = '${theme.brightness} / $width / ${scale}x';
          tester.view.physicalSize = Size(width, 900);
          await tester.pumpWidget(
            menuApp(
              theme: theme,
              textScale: scale,
              home: HomeScreen(
                key: ValueKey(description),
                repository: MenuSessionRepository(),
                goals: const [PracticeGoal.resonance, PracticeGoal.reading],
                onAnalyse: () {},
                onVowels: () {},
                onSession: () {},
                onReading: () {},
                onSpectrogram: () {},
                onHistory: () {},
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byType(HomeToolTile), findsNWidgets(7));
          for (final element in find.byType(HomeToolTile).evaluate()) {
            final bounds = tester.getRect(find.byWidget(element.widget));
            expect(bounds.left, greaterThanOrEqualTo(0), reason: description);
            expect(bounds.right, lessThanOrEqualTo(width), reason: description);
            expect(
              bounds.height,
              greaterThanOrEqualTo(48),
              reason: description,
            );
          }
          final analysis = tester.getRect(menuTile('Live analysis'));
          final match = tester.getRect(menuTile('Pitch match'));
          final reading = tester.getRect(menuTile('Reading practice'));
          // A single grouped list on phones; two groups side by side on
          // wide windows at normal text sizes.
          expect(analysis.left, closeTo(match.left, .01), reason: description);
          expect(analysis.bottom, lessThan(match.top), reason: description);
          if (width >= 768 && scale == 1) {
            expect(reading.left, greaterThan(analysis.right));
          } else {
            expect(reading.left, closeTo(analysis.left, .01));
          }
          expect(tester.takeException(), isNull, reason: description);
        }
      }
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('recent session uses actual saved analysed entry and callback', (
    tester,
  ) async {
    final recent = SessionEntry('saved', true, menuSession('saved'), null);
    SessionEntry? opened;
    final repository = MenuSessionRepository(
      entries: [
        SessionEntry('draft', false, menuSession('draft'), null),
        SessionEntry(
          'unfinished',
          true,
          menuSession('unfinished', analysed: false),
          null,
        ),
        recent,
      ],
    );
    await tester.pumpWidget(
      menuApp(
        home: HomeScreen(
          repository: repository,
          onAnalyse: () {},
          onVowels: () {},
          onRecent: (entry) => opened = entry,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Test session saved'), findsOneWidget);
    expect(find.text('Test session draft'), findsNothing);
    expect(find.text('Test session unfinished'), findsNothing);
    expect(find.text('Mean voiced pitch: 181.2 Hz'), findsOneWidget);
    await tester.ensureVisible(find.text('Review recent session'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Review recent session'));
    await tester.pumpAndSettle();
    expect(opened, same(recent));
  });

  testWidgets('history failure can retry into the honest empty state', (
    tester,
  ) async {
    final repository = MenuSessionRepository(failures: 1);
    await tester.pumpWidget(
      menuApp(
        home: HomeScreen(
          repository: repository,
          onAnalyse: () {},
          onVowels: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Local history could not be read.'), findsOneWidget);
    await tester.ensureVisible(find.text('Retry'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(repository.reads, 2);
    expect(find.text('Local history could not be read.'), findsNothing);
    expect(
      find.text(
        'No practice yet. Every recording counts toward your streak, saved or not.',
      ),
      findsOneWidget,
    );
    expect(find.text('Mean voiced pitch: 181.2 Hz'), findsNothing);
    expect(find.text('Review recent session'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('practice log keeps unsaved recordings and prunes old ones', () async {
    String? stored;
    final log = PracticeLog(
      read: () async => stored,
      write: (v) async => stored = v,
    );
    final now = DateTime(2026, 11, 27, 12);
    await log.record('a', now, 60000000, now: now);
    await log.record('a', now, 120000000, now: now); // Replaces, no double.
    await log.record(
      'old',
      now.subtract(const Duration(days: 500)),
      1,
      now: now,
    );
    await log.record('b', now, 1, now: now); // Prunes 'old'.
    final entries = await log.load();
    expect(entries.map((e) => e.id).toSet(), {'a', 'b'});
    expect(entries.firstWhere((e) => e.id == 'a').durationUs, 120000000);
    expect(await PracticeLog(read: () async => '{bad').load(), isEmpty);
  });

  testWidgets('unsaved practice counts toward the daily streak', (
    tester,
  ) async {
    final now = DateTime(2026, 11, 27, 15);
    await tester.pumpWidget(
      menuApp(
        home: HomeScreen(
          repository: MenuSessionRepository(),
          now: () => now,
          loadPracticeLog: () async => [
            for (var d = 0; d < 3; d++)
              PracticeRecord(
                'unsaved-$d',
                now.subtract(Duration(days: d)),
                5 * 60000000,
              ),
          ],
          onAnalyse: () {},
          onVowels: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The streak isn't on the page any more; the flame shows the count.
    expect(find.textContaining('3-day streak'), findsNothing);
    expect(find.text('3'), findsOneWidget);
    await tester.tap(find.byTooltip('Practice streak'));
    await tester.pumpAndSettle();
    expect(find.textContaining('3-day streak'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'streak calendar opens from the flame and closes on tap outside',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final now = DateTime(2026, 11, 27, 15);
      await tester.pumpWidget(
        menuApp(
          home: HomeScreen(
            repository: MenuSessionRepository(),
            now: () => now,
            loadPracticeLog: () async => [
              // Today, yesterday, then a gap, then a 4-day run in October.
              PracticeRecord('a', now, 60000000),
              PracticeRecord('b', DateTime(2026, 11, 26, 9), 60000000),
              for (var d = 10; d < 14; d++)
                PracticeRecord('oct$d', DateTime(2026, 10, d, 9), 60000000),
            ],
            onAnalyse: () {},
            onVowels: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      final flame = tester.getRect(find.byTooltip('Practice streak'));
      // Top-right corner of Home.
      expect(flame.right, greaterThan(300));
      expect(flame.top, lessThan(120));
      await tester.tap(find.byTooltip('Practice streak'));
      // Mid-animation it is growing out of the button.
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.text('2-day streak'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.textContaining('best 4 days'), findsOneWidget);
      expect(find.text('November 2026'), findsOneWidget);
      expect(find.text('2 days practised'), findsOneWidget);
      // Back through the months to the October run.
      await tester.tap(find.byTooltip('Previous month'));
      await tester.pumpAndSettle();
      expect(find.text('October 2026'), findsOneWidget);
      expect(find.text('4 days practised'), findsOneWidget);
      // Tapping inside keeps it open; tapping outside closes it.
      await tester.tap(find.text('October 2026'));
      await tester.pumpAndSettle();
      expect(find.text('October 2026'), findsOneWidget);
      await tester.tapAt(const Offset(40, 780));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.text('October 2026'),
        findsOneWidget,
        reason: 'still closing',
      );
      await tester.pumpAndSettle();
      expect(find.text('October 2026'), findsNothing);
      expect(find.byTooltip('Practice streak'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('no streak shows an unlit flame and an invitation', (
    tester,
  ) async {
    await tester.pumpWidget(
      menuApp(
        home: HomeScreen(
          repository: MenuSessionRepository(),
          loadPracticeLog: () async => const [],
          onAnalyse: () {},
          onVowels: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Practice streak'));
    await tester.pumpAndSettle();
    expect(find.text('No streak yet'), findsOneWidget);
    expect(find.text('Record today to start one.'), findsOneWidget);
  });

  testWidgets('Home no longer lists the goals chosen during setup', (
    tester,
  ) async {
    await tester.pumpWidget(
      menuApp(
        home: HomeScreen(
          repository: MenuSessionRepository(),
          goals: const [PracticeGoal.resonance, PracticeGoal.reading],
          loadPracticeLog: () async => const [],
          onAnalyse: () {},
          onVowels: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('YOU SAID YOU WANT TO WORK ON'), findsNothing);
    expect(find.text('Explore resonance'), findsNothing);
  });
}
