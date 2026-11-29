import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/features/history/progress_chart.dart';
import 'package:voice_trainer/features/pitch_match/pitch_match_logic.dart';
import 'package:voice_trainer/features/home/home_screen.dart';
import 'package:voice_trainer/features/practice_sessions/practice_settings_screen.dart';
import 'package:voice_trainer/features/practice_sessions/practice_preferences.dart';
import 'package:voice_trainer/features/practice_sessions/session_export.dart';
import 'package:voice_trainer/features/practice_sessions/session_models.dart';
import 'package:voice_trainer/features/practice_sessions/session_repository.dart';
import 'package:voice_trainer/features/practice_sessions/streaming_session_writer.dart'
    show waveHeader;

PracticeSession _session(
  String id, {
  DateTime? created,
  Map<String, dynamic>? summary,
  List<SessionSegment> segments = const [],
  String name = 'Practice session',
}) => PracticeSession(
  id: id,
  created: created ?? DateTime.utc(2026, 11, 1),
  rate: 8000,
  channels: 1,
  segments: segments,
  categories: const PitchCategories(),
  name: name,
  summary: summary,
);

void main() {
  group('pitch notes', () {
    test('A4 is 440 Hz and cents are signed', () {
      expect(PitchNotes.hz(69), closeTo(440, 1e-9));
      expect(PitchNotes.name(69), 'A4');
      expect(PitchNotes.name(60), 'C4');
      expect(
        PitchNotes.cents(440 * 1.0594630943592953, 440),
        closeTo(100, .01),
      );
      expect(PitchNotes.cents(415.3, 440), lessThan(-99));
    });
    test('supported notes stay inside the analysis range', () {
      for (final m in PitchNotes.supported) {
        expect(PitchNotes.hz(m), inInclusiveRange(65, 600));
      }
      expect(PitchNotes.nearest(10), PitchNotes.supported.first);
      expect(PitchNotes.nearest(5000), PitchNotes.supported.last);
      expect(PitchNotes.name(PitchNotes.nearest(196)), 'G3');
    });
  });

  group('match tracker', () {
    test('a continuous one-second hold counts exactly one match', () {
      final t = PitchMatchTracker();
      var matches = 0;
      for (var us = 0; us <= 1200000; us += 20000) {
        if (t.add(us, 221, 220)) matches++;
      }
      expect(matches, 1);
      expect(t.matches, 1);
    });
    test('out-of-tolerance pitch resets the hold', () {
      final t = PitchMatchTracker();
      for (var us = 0; us < 800000; us += 20000) {
        t.add(us, 220, 220);
      }
      t.add(800000, 260, 220); // ~290 cents sharp.
      expect(t.heldUs(800000), 0);
      for (var us = 820000; us < 1600000; us += 20000) {
        expect(t.add(us, 220, 220), isFalse);
      }
      expect(t.matches, 0);
    });
    test('short unvoiced gaps are bridged, long gaps are not', () {
      final t = PitchMatchTracker();
      for (var us = 0; us < 500000; us += 20000) {
        t.add(us, 220, 220);
      }
      t.add(600000, null, 220);
      t.add(650000, 220, 220); // 170 ms gap: bridged.
      expect(t.heldUs(650000), greaterThan(600000));
      t.add(1100000, 220, 220); // 450 ms gap: new hold.
      expect(t.heldUs(1100000), 0);
    });
    test('repeated or out-of-order timestamps are ignored', () {
      final t = PitchMatchTracker();
      t.add(1000, 220, 220);
      expect(t.add(1000, 300, 220), isFalse);
      expect(t.lastCents, closeTo(0, 1e-9));
    });
  });

  test('synthesized tone is a valid mono 16-bit WAV without clipping', () {
    final wav = synthesizeToneWav(220, rate: 8000, seconds: .5);
    final d = ByteData.sublistView(wav);
    expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
    expect(d.getUint16(22, Endian.little), 1);
    expect(d.getUint32(24, Endian.little), 8000);
    expect(d.getUint32(40, Endian.little), 8000);
    var peak = 0;
    for (var i = 44; i < wav.length; i += 2) {
      peak = peak < d.getInt16(i, Endian.little).abs()
          ? d.getInt16(i, Endian.little).abs()
          : peak;
    }
    expect(peak, inInclusiveRange(1000, 32000));
    expect(d.getInt16(44, Endian.little), 0); // Faded in.
    expect(() => synthesizeToneWav(5000, rate: 8000), throwsArgumentError);
  });

  test('progress uses saved analysed sessions only, oldest first', () {
    final points = ProgressPoint.from([
      SessionEntry(
        'b',
        true,
        _session(
          'b',
          created: DateTime.utc(2026, 11, 5),
          summary: {'median_hz': 190.0, 'minimum_hz': 150, 'maximum_hz': 230},
        ),
        null,
      ),
      SessionEntry(
        'a',
        true,
        _session(
          'a',
          created: DateTime.utc(2026, 11, 1),
          summary: {'median_hz': null, 'mean_hz': 170.0},
        ),
        null,
      ),
      SessionEntry(
        'draft',
        false,
        _session('draft', summary: {'median_hz': 200.0}),
        null,
      ),
      SessionEntry('pending', true, _session('pending'), null),
      SessionEntry(
        'bad',
        true,
        _session('bad', summary: {'median_hz': double.nan}),
        null,
      ),
      const SessionEntry('broken', true, null, 'Missing'),
    ]);
    expect(points.map((p) => p.median), [170.0, 190.0]);
    expect(points.last.minimum, 150);
  });

  testWidgets('progress overview renders stats and a selectable trend', (
    tester,
  ) async {
    final points = [
      for (var i = 0; i < 4; i++)
        ProgressPoint(
          created: DateTime.utc(2026, 11, 1 + i),
          median: 160.0 + i * 10,
          minimum: 140.0 + i * 10,
          maximum: 200.0 + i * 10,
          durationUs: 60000000,
          name: 'Session $i',
        ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: VoiceLabTheme.dark,
        home: Scaffold(
          body: SingleChildScrollView(
            child: ProgressOverview(
              points: points,
              goal: const RangeValues(180, 220),
            ),
          ),
        ),
      ),
    );
    expect(find.text('4'), findsOneWidget);
    expect(find.text('190 Hz'), findsOneWidget);
    expect(find.text('+30 Hz'), findsOneWidget);
    final chart = find.byType(CustomPaint).last;
    final box = tester.getRect(chart);
    await tester.tapAt(Offset(box.right - 10, box.center.dy));
    await tester.pump();
    expect(find.textContaining('Session 3'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('export merges segments into one WAV with session metadata', () async {
    final dir = await Directory.systemTemp.createTemp('voice_lab_export');
    addTearDown(() => dir.delete(recursive: true));
    Future<void> part(String name, List<int> samples) async {
      final pcm = Int16List.fromList(samples).buffer.asUint8List();
      await File('${dir.path}/$name').writeAsBytes([
        ...waveHeader(8000, 1, pcm.length),
        ...pcm,
        9, 9, // Torn tail beyond the declared frame count is excluded.
      ]);
    }

    await part('part-000001.wav', [1, 2, 3]);
    await part('part-000002.wav', [4, 5]);
    final session = _session(
      'x',
      name: 'Morning / warm-up',
      segments: const [
        SessionSegment('part-000001.wav', 3),
        SessionSegment('part-000002.wav', 2),
      ],
      summary: {'median_hz': 180.0},
    );
    final bytes = await buildSessionExport(session, dir.path);
    final archive = ZipDecoder().decodeBytes(bytes);
    final wav = archive.findFile('recording.wav')!.content;
    final d = ByteData.sublistView(Uint8List.fromList(wav));
    expect(d.getUint32(40, Endian.little), 10);
    expect(
      [for (var i = 0; i < 5; i++) d.getInt16(44 + i * 2, Endian.little)],
      [1, 2, 3, 4, 5],
    );
    final meta = jsonDecode(
      utf8.decode(archive.findFile('session.json')!.content),
    );
    expect(meta['name'], 'Morning / warm-up');
    expect(meta['summary']['median_hz'], 180.0);
    expect(archive.findFile('README.txt'), isNotNull);
    expect(
      exportFileName(session),
      matches(RegExp(r'^Morning-warm-up-202(6110[12]|61031)-\d{4}\.zip$')),
    );
  });

  test(
    'goal and keep-awake preferences round-trip and tolerate old data',
    () async {
      String? stored;
      final p = PracticePreferences(write: (v) async => stored = v)
        ..goalMinutes = 10
        ..keepAwake = false;
      await p.save();
      final loaded = await PracticePreferences.load(read: () async => stored);
      expect(loaded.goalMinutes, 10);
      expect(loaded.keepAwake, isFalse);
      final legacy = jsonDecode(stored!) as Map<String, dynamic>
        ..remove('goalMinutes')
        ..remove('keepAwake');
      final old = await PracticePreferences.load(
        read: () async => jsonEncode(legacy),
      );
      expect(old.goalMinutes, 0);
      expect(old.keepAwake, isTrue);
      final invalid = Map<String, dynamic>.from(legacy)..['goalMinutes'] = 7;
      expect(
        (await PracticePreferences.load(
          read: () async => jsonEncode(invalid),
        )).goalMinutes,
        0,
      );
    },
  );

  testWidgets('Home tools include reference recordings', (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final calls = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: VoiceLabTheme.light,
        home: Scaffold(
          body: HomeScreen(
            onAnalyse: () => calls.add('live'),
            onVowels: () => calls.add('vowels'),
            onPitchMatch: () => calls.add('match'),
            onReading: () => calls.add('reading'),
            onSpectrogram: () => calls.add('spectrogram'),
            onReferences: () => calls.add('refs'),
            repository: _EmptyRepository(),
            loadPracticeLog: () async => const [],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final title in [
      'Live analysis',
      'Pitch match',
      'Guided vowels',
      'Reading practice',
      'Spectrogram',
      'Reference recordings',
    ]) {
      await tester.ensureVisible(find.text(title));
      await tester.tap(find.text(title));
      await tester.pump();
    }
    expect(calls, [
      'live',
      'match',
      'vowels',
      'reading',
      'spectrogram',
      'refs',
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the session goal is set in Practice sessions settings', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    String? stored;
    await tester.pumpWidget(
      MaterialApp(
        theme: VoiceLabTheme.light,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => PracticeSettingsScreen(
                      loadPreferences: () async =>
                          PracticePreferences(write: (v) async => stored = v),
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Session goal'), findsOneWidget);
    await tester.tap(find.text('10 min'));
    await tester.pump();
    await tester.ensureVisible(find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(jsonDecode(stored!)['goalMinutes'], 10);
  });
}

class _EmptyRepository extends SessionRepository {
  _EmptyRepository() : super(Directory.systemTemp);
  @override
  Future<List<SessionEntry>> list() async => const [];
}
