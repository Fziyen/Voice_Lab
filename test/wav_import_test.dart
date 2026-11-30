// Importing WAV files as analysed practice sessions.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/voice_lab_shell.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/core/models/voice_preferences.dart';
import 'package:voice_trainer/core/security/recording_vault.dart';
import 'package:voice_trainer/core/security/sealed_storage.dart';
import 'package:voice_trainer/features/history/progress_chart.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_controller.dart';
import 'package:voice_trainer/features/practice_sessions/practice_session_controller.dart';
import 'package:voice_trainer/features/practice_sessions/session_analysis.dart';
import 'package:voice_trainer/features/practice_sessions/session_models.dart';
import 'package:voice_trainer/features/practice_sessions/session_replay_controller.dart';
import 'package:voice_trainer/features/practice_sessions/session_repository.dart';
import 'package:voice_trainer/features/practice_sessions/wav_import.dart';
import 'package:voice_trainer/features/practice_sessions/wav_picker.dart';
import 'package:voice_vault/voice_vault.dart' show looksSealed;

import 'practice_session_test.dart' show FakeSessionPlayer;
import 'test_doubles.dart';

/// Interleaved test signal: a 180 Hz tone (channel c phase-shifted), -1..1.
List<double> signal(int frames, int channels, int rate, {double hz = 180}) => [
  for (var i = 0; i < frames; i++)
    for (var c = 0; c < channels; c++)
      .5 * math.sin(2 * math.pi * hz * i / rate + c),
];

/// Builds a WAV file in one of many encodings.
Uint8List wav(
  List<double> samples, {
  int rate = 48000,
  int channels = 1,
  int bits = 16,
  bool float = false,
  bool extensible = false,
  bool dataFirst = false,
  bool streamed = false,
  int? formatCode,
}) {
  final bytesPer = bits ~/ 8;
  final data = ByteData(samples.length * bytesPer);
  for (var i = 0; i < samples.length; i++) {
    final v = samples[i];
    switch ((float, bits)) {
      case (false, 8):
        data.setUint8(i, (v * 127).round() + 128);
      case (false, 16):
        data.setInt16(i * 2, (v * 32767).round(), Endian.little);
      case (false, 24):
        final x = (v * 8388607).round();
        data.setUint8(i * 3, x & 0xff);
        data.setUint8(i * 3 + 1, (x >> 8) & 0xff);
        data.setUint8(i * 3 + 2, (x >> 16) & 0xff);
      case (false, 32):
        data.setInt32(i * 4, (v * 2147483647).round(), Endian.little);
      case (true, 32):
        data.setFloat32(i * 4, v, Endian.little);
      default:
        data.setFloat64(i * 8, v, Endian.little);
    }
  }
  final code = formatCode ?? (float ? 3 : 1);
  final fmt = BytesBuilder();
  final f = ByteData(extensible ? 40 : 16)
    ..setUint16(0, extensible ? 0xfffe : code, Endian.little)
    ..setUint16(2, channels, Endian.little)
    ..setUint32(4, rate, Endian.little)
    ..setUint32(8, rate * channels * bytesPer, Endian.little)
    ..setUint16(12, channels * bytesPer, Endian.little)
    ..setUint16(14, bits, Endian.little);
  if (extensible) {
    f
      ..setUint16(16, 22, Endian.little)
      ..setUint16(18, bits, Endian.little)
      ..setUint16(24, code, Endian.little); // Sub-format GUID start.
  }
  fmt.add(f.buffer.asUint8List());
  Uint8List chunk(String id, List<int> body) {
    final b = BytesBuilder()
      ..add(id.codeUnits)
      ..add(
        (ByteData(4)..setUint32(
              0,
              id == 'data' && streamed ? 0xffffffff : body.length,
              Endian.little,
            ))
            .buffer
            .asUint8List(),
      )
      ..add(body);
    if (body.length.isOdd) b.addByte(0);
    return b.toBytes();
  }

  final list = chunk('LIST', 'INFOISFT odd!'.codeUnits); // Odd: padded.
  final fmtChunk = chunk('fmt ', fmt.toBytes());
  final dataChunk = chunk('data', data.buffer.asUint8List());
  final body = BytesBuilder()..add('WAVE'.codeUnits);
  for (final c
      in dataFirst
          ? [list, dataChunk, fmtChunk]
          : [list, fmtChunk, dataChunk]) {
    body.add(c);
  }
  final b = body.toBytes();
  return Uint8List.fromList([
    ...'RIFF'.codeUnits,
    ...(ByteData(
      4,
    )..setUint32(0, b.length, Endian.little)).buffer.asUint8List(),
    ...b,
  ]);
}

Int16List readBack(Directory dir, ImportedAudio a) {
  final out = BytesBuilder();
  for (final s in a.segments) {
    final audio = SegmentAudio.open(
      '${dir.path}/${s.file}',
      RecordingVault.key,
      channels: a.channels,
    );
    out.add(audio.readPcm(0, s.frames));
    audio.close();
  }
  return out.toBytes().buffer.asInt16List();
}

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('wav-import-'));
  tearDown(() => root.deleteSync(recursive: true));

  Future<(ImportedAudio, Directory)> import(
    Uint8List bytes, {
    int? segmentBytes,
  }) async {
    final source = File('${root.path}/in.wav')..writeAsBytesSync(bytes);
    final dir = Directory('${root.path}/out')..createSync();
    final a = await importWavFile(
      source.path,
      dir.path,
      RecordingVault.key,
      segmentBytes: segmentBytes ?? 256 * 1024 * 1024,
    );
    return (a, dir);
  }

  test('every common WAV encoding imports as the same audio', () async {
    const frames = 4800;
    for (final (bits, float, extensible, channels, tolerance) in [
      (16, false, false, 1, 1),
      (8, false, false, 1, 260),
      (24, false, false, 1, 2),
      (32, false, false, 1, 2),
      (32, true, false, 1, 2),
      (64, true, false, 1, 2),
      (16, false, true, 1, 1),
      (24, false, true, 2, 2),
      (32, true, false, 2, 2),
    ]) {
      final samples = signal(frames, channels, 48000);
      final (a, dir) = await import(
        wav(
          samples,
          bits: bits,
          float: float,
          extensible: extensible,
          channels: channels,
        ),
      );
      final what =
          '$bits-bit${float ? ' float' : ''}${extensible ? ' ext' : ''} ×$channels';
      expect(a.rate, 48000, reason: what);
      expect(a.channels, channels, reason: what);
      expect(a.segments.single.frames, frames, reason: what);
      final pcm = readBack(dir, a);
      for (var i = 0; i < samples.length; i += 97) {
        expect(
          pcm[i],
          closeTo(samples[i] * 32767, tolerance),
          reason: '$what sample $i',
        );
      }
      for (final f in dir.listSync().whereType<File>()) {
        expect(looksSealed(f.readAsBytesSync()), isTrue, reason: what);
      }
      dir.deleteSync(recursive: true);
    }
  });

  test('unusual but valid layouts are read', () async {
    final samples = signal(2400, 1, 44100);
    for (final layout in [
      wav(samples, rate: 44100, dataFirst: true),
      wav(samples, rate: 44100, streamed: true),
    ]) {
      final (a, dir) = await import(layout);
      expect(a.rate, 44100);
      expect(a.segments.single.frames, 2400);
      expect(readBack(dir, a)[100], closeTo(samples[100] * 32767, 1));
      dir.deleteSync(recursive: true);
    }
  });

  test('unsupported files are refused with a clear reason', () async {
    final samples = signal(480, 1, 48000);
    final cases = <(Uint8List, String)>[
      (Uint8List.fromList('not audio at all'.codeUnits), 'isn’t a WAV'),
      (wav(samples, formatCode: 0x55), 'compressed'),
      (wav(samples, formatCode: 2), 'compressed'),
      (wav(samples, rate: 4000), '4000 Hz'),
      (wav(signal(48, 9, 48000), channels: 9), '9-channel'),
      (wav(const []), 'empty'),
      (
        Uint8List.fromList([
          ...'RF64'.codeUnits,
          0,
          0,
          0,
          0,
          ...'WAVE'.codeUnits,
        ]),
        'RF64',
      ),
    ];
    for (final (bytes, reason) in cases) {
      await expectLater(
        import(bytes),
        throwsA(
          isA<WavImportException>().having(
            (e) => e.message,
            'message',
            contains(reason),
          ),
        ),
      );
    }
  });

  test('8 kHz audio is upsampled so it can be analysed', () async {
    final (a, dir) = await import(wav(signal(8000, 1, 8000), rate: 8000));
    expect(a.sourceRate, 8000);
    expect(a.rate, 16000);
    expect(a.segments.single.frames, closeTo(16000, 2));
    final s = PracticeSession(
      id: 'up',
      created: DateTime.utc(2026),
      rate: a.rate,
      channels: 1,
      segments: a.segments,
      categories: const PitchCategories(),
    );
    final analysed = await analyzeSession(dir.path, s);
    expect(analysed.summary!['mean_hz'], closeTo(180, 5));
  });

  test(
    'long files roll into several segments without losing samples',
    () async {
      final samples = signal(10000, 1, 48000);
      final (a, dir) = await import(wav(samples), segmentBytes: 4096);
      expect(a.segments.length, greaterThan(4));
      expect(a.segments.first.reset, isTrue);
      expect(a.segments.skip(1).every((s) => !s.reset), isTrue);
      expect(a.segments.fold(0, (n, s) => n + s.frames), 10000);
      final pcm = readBack(dir, a);
      expect(pcm[9999], closeTo(samples[9999] * 32767, 1));
    },
  );

  test('cancelling stops the import', () async {
    final source = File('${root.path}/long.wav')
      ..writeAsBytesSync(wav(signal(48000 * 30, 1, 48000)));
    final cancel = AnalysisCancellation();
    final job = importWavFile(
      source.path,
      root.path,
      RecordingVault.key,
      cancellation: cancel,
      onProgress: (_) => cancel.cancel(),
    );
    await expectLater(job, throwsA(isA<AnalysisCancelled>()));
  });

  group('importing as a session', () {
    PracticeSessionController controller(SessionRepository repo) =>
        PracticeSessionController(
          FakeCapture(),
          repo,
          processorFactory: (_) async => FakeProcessor(),
        )..categories = const PitchCategories(lower: 140, upper: 190);

    test('opens analysed and encrypted, like a finished recording', () async {
      final repo = SessionRepository(Directory('${root.path}/repo'));
      final source = File('${root.path}/Voice memo.wav')
        ..writeAsBytesSync(wav(signal(96000, 2, 48000), channels: 2, bits: 24));
      final c = controller(repo);
      final progress = <double>[];
      c.addListener(() => progress.add(c.progress));
      await c.importWav(source.path, name: 'Voice memo');
      expect(c.state, PracticeState.results, reason: c.error);
      final s = c.session!;
      expect(s.imported, isTrue);
      expect(s.name, 'Voice memo');
      expect(s.channels, 2);
      expect(s.durationUs, 2000000);
      expect(s.categories.lower, 140);
      expect(s.summary!['mean_hz'], closeTo(180, 5));
      expect(c.saved, isFalse); // Save or discard, as after recording.
      // Progress went through both phases and ends complete.
      expect(progress.where((p) => p > 0 && p < .25), isNotEmpty);
      expect(progress.where((p) => p > .25 && p < 1), isNotEmpty);
      // Stored encrypted, reloadable, and marked as imported.
      final dir = repo.directory(s.id);
      for (final f in dir.listSync().whereType<File>()) {
        expect(looksSealed(f.readAsBytesSync()), isTrue);
      }
      expect((await repo.load(s.id)).imported, isTrue);
      // The source file is untouched.
      expect(source.readAsBytesSync().sublist(0, 4), 'RIFF'.codeUnits);
      await c.save('Voice memo', '');
      expect((await repo.list()).single.saved, isTrue);
      await c.shutdown();
    });

    test('a failed import keeps nothing and explains why', () async {
      final repo = SessionRepository(Directory('${root.path}/repo'));
      final source = File('${root.path}/bad.wav')
        ..writeAsBytesSync(wav(signal(480, 1, 48000), formatCode: 0x55));
      final c = controller(repo);
      await c.importWav(source.path, name: 'bad');
      expect(c.state, PracticeState.error);
      expect(c.error, contains('compressed'));
      expect(c.session, isNull);
      expect(await repo.list(), isEmpty);
      await c.shutdown();
    });
  });

  test('imported sessions are not counted as progress', () {
    PracticeSession s(String id, {bool imported = false}) => PracticeSession(
      id: id,
      created: DateTime.utc(2026, 11, 29),
      rate: 48000,
      channels: 1,
      segments: const [SessionSegment('part-000000.wav', 48000)],
      categories: const PitchCategories(),
      summary: const {'median_hz': 180.0, 'mean_hz': 180.0},
      imported: imported,
    );
    final points = ProgressPoint.from([
      SessionEntry('a', true, s('a'), null),
      SessionEntry('b', true, s('b', imported: true), null),
    ]);
    expect(points, hasLength(1));
    // The flag survives storage.
    expect(
      PracticeSession.decode(s('c', imported: true).encode()).imported,
      isTrue,
    );
    expect(PracticeSession.decode(s('d').encode()).imported, isFalse);
  });

  test('session names come from the file name', () {
    expect(const PickedWav('/x/a.wav', 'Lesson 3.WAV').sessionName, 'Lesson 3');
    expect(
      const PickedWav('/x/b.wave', '.wav').sessionName,
      'Imported recording',
    );
  });

  testWidgets('History → Import WAV file opens the analysed review', (
    tester,
  ) async {
    // The real recorder is created but never started here.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.llfbandit.record/messages'),
      (call) async => null,
    );
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = SessionRepository(Directory('${root.path}/shell'));
    final source = File('${root.path}/Lesson 3.wav')
      ..writeAsBytesSync(wav(signal(48000, 1, 48000)));
    final live = LiveAnalysisController(FakeCapture());
    await tester.pumpWidget(
      MaterialApp(
        theme: VoiceLabTheme.light,
        home: VoiceLabShell(
          controller: live,
          sessionRepository: repo,
          preferences: const VoicePreferences(
            onboardingComplete: true,
          ).withAudioConsent(DateTime.utc(2026, 10, 19)),
          onPreferencesChanged: (_) async {},
          pickWav: () async => PickedWav(source.path, 'Lesson 3.wav'),
          replayFactory: (path, session) => SessionReplayController(
            path,
            session,
            player: FakeSessionPlayer(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('History').last);
    // History reads its folder (real file access) before showing the button.
    for (
      var i = 0;
      i < 100 && find.text('Import WAV file').evaluate().isEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    await tester.ensureVisible(find.text('Import WAV file'));
    await tester.tap(find.text('Import WAV file'));
    for (
      var i = 0;
      i < 200 && find.text('Recording review').evaluate().isEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    await tester.pump();
    expect(find.text('Recording review'), findsWidgets);
    expect(find.text('Imported file'), findsWidgets);
    expect(find.text('Lesson 3'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(live.shutdown);
  });
}
