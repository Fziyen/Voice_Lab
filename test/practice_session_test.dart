import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_dsp/pcm_wave_reader.dart';
import 'package:voice_trainer/core/models/analysis_frame.dart';
import 'package:voice_trainer/features/practice_sessions/session_models.dart';
import 'package:voice_trainer/features/practice_sessions/session_repository.dart';
import 'package:voice_trainer/features/practice_sessions/streaming_session_writer.dart';
import 'package:voice_trainer/features/practice_sessions/session_analysis.dart';
import 'package:voice_trainer/features/practice_sessions/practice_session_controller.dart';
import 'package:voice_trainer/features/practice_sessions/session_replay_controller.dart';
import 'test_doubles.dart';
import 'package:voice_trainer/core/security/recording_vault.dart';
import 'package:voice_trainer/core/security/sealed_storage.dart';
import 'package:voice_vault/voice_vault.dart' show looksSealed;

Uint8List tone(int frames, {double hz = 180, int rate = 48000}) {
  final bytes = Uint8List(frames * 2), data = ByteData.sublistView(bytes);
  for (var i = 0; i < frames; i++) {
    data.setInt16(
      i * 2,
      (10000 * math.sin(2 * math.pi * hz * i / rate)).round(),
      Endian.little,
    );
  }
  return bytes;
}

PracticeSession metadata({
  String id = 'test',
  List<SessionSegment> segments = const [],
  PitchCategories categories = const PitchCategories(),
}) => PracticeSession(
  id: id,
  created: DateTime.utc(2026, 10, 11),
  rate: 48000,
  channels: 1,
  segments: segments,
  categories: categories,
);

class FakeSessionPlayer implements SessionAudioPlayer {
  FakeSessionPlayer() {
    ticks.stream.listen((value) => at = value);
  }
  final ticks = StreamController<Duration>.broadcast(sync: true),
      ends = StreamController<void>.broadcast(sync: true);
  int sources = 0, resumes = 0, pauses = 0, seeks = 0;
  String? path;
  Duration? at;
  Completer<void>? delay;
  bool disposed = false;
  @override
  Stream<Duration> get positions => ticks.stream;
  @override
  Stream<void> get completed => ends.stream;
  @override
  Future<void> source(String p) async {
    sources++;
    path = p;
  }

  @override
  Future<void> resume() async {
    resumes++;
  }

  @override
  Future<void> pause() async {
    pauses++;
  }

  @override
  Future<void> seek(Duration d) async {
    seeks++;
    await delay?.future;
    at = d;
  }

  @override
  Future<void> volume(double v) async {}
  @override
  Future<Duration?> position() async => at;
  @override
  Future<void> dispose() async {
    disposed = true;
    await ticks.close();
    await ends.close();
  }
}

/// Whether [needle] occurs anywhere in [haystack].
bool containsRun(List<int> haystack, List<int> needle) {
  outer:
  for (var i = 0; i + needle.length <= haystack.length; i++) {
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) continue outer;
    }
    return true;
  }
  return false;
}

void main() {
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('voice-session-test-');
  });
  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });
  test('category boundaries partition exactly and invalid configs fail', () {
    const c = PitchCategories();
    expect(
      [
        c.category(144.999),
        c.category(145),
        c.category(174.999),
        c.category(175),
      ],
      [0, 1, 1, 2],
    );
    expect(const PitchCategories(lower: 175, upper: 145).valid, false);
    expect(
      () => PitchCategories.fromJson({
        'version': 1,
        'lower_hz': 180,
        'upper_hz': 100,
      }),
      throwsFormatException,
    );
  });
  test('duration weighting, overlaps, invalid cells and rounded totals', () {
    final d = PitchDistribution(const PitchCategories());
    d.add(testFrame(f0: 100), 0, 400000);
    d.add(testFrame(f0: 150), 300000, 600000); // only 200 ms unique
    d.add(testFrame(f0: 220), 600000, 900000);
    d.add(testFrame(f0: null), 900000, 1000000);
    d.add(testFrame(f0: double.nan), 1000000, 1100000);
    d.add(testFrame(f0: 610), 1100000, 1200000);
    expect(d.durations, [400000, 200000, 300000]);
    expect(d.voicedUs, 900000);
    expect(d.percentages, [45, 22, 33]);
    expect(d.percentages!.reduce((a, b) => a + b), 100);
    expect(d.summary(1200000)['excluded_us'], 300000);
    expect(d.summary(1200000)['mean_hz'], closeTo(151.1111, .001));
  });
  test(
    'zero voiced duration gives unavailable distribution and statistics',
    () {
      final d = PitchDistribution(const PitchCategories());
      d.add(testFrame(f0: null), 0, 1000000);
      expect(d.percentages, isNull);
      expect(d.median, isNull);
      expect(d.summary(1000000)['mean_hz'], isNull);
    },
  );
  test(
    'lossless fragmented streaming rolls valid small WAV segments',
    () async {
      final bytes = tone(4800),
          writer = StreamingSessionWriter(root, 48000, 1, segmentBytes: 2048);
      for (var offset = 0; offset < bytes.length; offset += 137) {
        writer.add(
          Uint8List.sublistView(
            bytes,
            offset,
            math.min(offset + 137, bytes.length),
          ),
        );
      }
      await writer.close();
      expect(writer.frames, 4800);
      expect(writer.pendingBytes, 0);
      expect(writer.failure, isNull);
      expect(writer.segments.length, 5);
      expect(writer.segments.first.reset, true);
      expect(writer.segments[1].reset, false);
      final reconstructed = BytesBuilder();
      for (final s in writer.segments) {
        final path = '${root.path}/${s.file}';
        // Stored encrypted: no audio is readable from the file itself.
        final stored = await File(path).readAsBytes();
        expect(looksSealed(stored), isTrue);
        expect(containsRun(stored, bytes.sublist(0, 64)), isFalse);
        final audio = SegmentAudio.open(path, RecordingVault.key, channels: 1);
        expect(audio.frameCount, s.frames);
        reconstructed.add(audio.readPcm(0, s.frames));
        audio.close();
      }
      expect(reconstructed.takeBytes(), bytes);
    },
  );
  test(
    'pause excludes wall time and declares DSP boundary without losing audio',
    () async {
      final w = StreamingSessionWriter(root, 48000, 1);
      w.add(tone(4800));
      await w.pause();
      w.add(tone(2400, hz: 240));
      await w.close();
      expect(w.frames, 7200);
      expect(w.segments.map((s) => s.reset), [true, true]);
    },
  );
  test(
    'bounded writer fails on overload without accepting a dropped chunk',
    () async {
      Object? failure;
      final w = StreamingSessionWriter(
        root,
        48000,
        1,
        queueBytes: 200,
        onFailure: (e) => failure = e,
      );
      w.add(Uint8List(202));
      await w.close();
      expect(failure, isA<StateError>());
      expect(w.frames, 0);
      expect(w.pendingBytes, 0);
    },
  );
  test('disk failure is surfaced and releases queued byte ownership', () async {
    final w = StreamingSessionWriter(
      Directory('${root.path}/missing'),
      48000,
      1,
    );
    w.add(tone(100));
    await w.close();
    expect(w.failure, isA<FileSystemException>());
    expect(w.pendingBytes, 0);
  });
  test(
    'partial channel frame at finalization is flagged, not fabricated',
    () async {
      final w = StreamingSessionWriter(root, 48000, 2);
      w.add(Uint8List(9));
      await w.close();
      expect(w.frames, 2);
      expect(w.failure, isA<FormatException>());
    },
  );
  test(
    'explicit interrupted draft recovery repairs WAV sizes and excludes torn frame',
    () async {
      final repo = SessionRepository(root), session = metadata();
      await repo.write(session);
      final dir = repo.directory(session.id),
          f = File('${dir.path}/part-000000.wav');
      await f.writeAsBytes([...waveHeader(48000, 1, 0), ...tone(2400), 1]);
      final recovered = await repo.recover(session.id);
      expect(recovered.frames, 2400);
      expect(recovered.summary, isNull);
      final reader = PcmWaveReader.open(f.path);
      expect(reader.frameCount, 2400);
      reader.close();
      expect(await f.length(), 4844);
    },
  );
  test(
    'atomic save reload preserves frozen thresholds, notes and deletes sidecars',
    () async {
      final repo = SessionRepository(root),
          s = metadata(
            categories: const PitchCategories(lower: 130, upper: 200),
          ).copy(name: 'My practice', notes: 'Local note');
      await repo.write(s);
      await File(
        '${repo.directory(s.id).path}/acoustics.bin',
      ).writeAsBytes([1]);
      await repo.save(s);
      final loaded = await repo.load(s.id, saved: true);
      expect(loaded.categories.lower, 130);
      expect(loaded.categories.upper, 200);
      expect(loaded.notes, 'Local note');
      expect(await repo.directory(s.id).exists(), false);
      expect((await repo.list()).single.saved, true);
      await repo.delete(s.id, saved: true);
      expect(await repo.list(), isEmpty);
      expect(() => repo.directory('../outside'), throwsArgumentError);
    },
  );
  test(
    'recorded audio analysis ignores live view, streams rows and bounded replay',
    () async {
      final w = StreamingSessionWriter(root, 48000, 1, segmentBytes: 48000);
      w.add(tone(96000));
      await w.close();
      final s = metadata(segments: w.segments), progress = <double>[];
      final analyzed = await analyzeSession(
        root.path,
        s,
        onProgress: progress.add,
      );
      expect(analyzed.summary!['mean_hz'], closeTo(180, 5));
      expect(analyzed.summary!['voiced_us'], greaterThan(1900000));
      expect(progress.last, 1);
      final replay = await readReplayWindow(
        root.path,
        1000000,
        s.durationUs,
        30,
      );
      expect(replay.current!.f0, closeTo(180, 5));
      expect(replay.frames.length, lessThanOrEqualTo(500));
      expect(replay.waveform.length, lessThanOrEqualTo(400));
      final start = await readReplayWindow(root.path, 0, s.durationUs, 1);
      expect(start.current, isNull);
      final end = await readReplayWindow(
        root.path,
        s.durationUs,
        s.durationUs,
        1,
      );
      expect(end.current, isNull);
    },
  );
  test(
    'pause sample mapping and silence keep replay values unavailable',
    () async {
      final w = StreamingSessionWriter(root, 48000, 1);
      w.add(tone(48000, hz: 100));
      await w.pause();
      w.add(Uint8List(96000));
      await w.close();
      final analyzed = await analyzeSession(
        root.path,
        metadata(segments: w.segments),
      );
      expect(analyzed.durationUs, 2000000);
      expect(analyzed.summary!['voiced_us'], lessThan(1000000));
      final replay = await readReplayWindow(root.path, 1500000, 2000000, 2);
      expect(replay.current?.f0, isNull);
      expect(replay.current?.formants, isNull);
    },
  );
  test('truncated acoustic sidecar fails honestly', () async {
    await File('${root.path}/acoustics.bin').writeAsBytes([1]);
    expect(readReplayWindow(root.path, 0, 1000000, 1), throwsFormatException);
  });
  test(
    'single capture supports start pause resume stop and sampled duration',
    () async {
      final capture = FakeCapture(), repo = SessionRepository(root);
      final c = PracticeSessionController(
        capture,
        repo,
        processorFactory: (_) async => FakeProcessor(),
      );
      await c.start();
      expect(capture.streams, isEmpty);
      c.consent = true;
      await c.start();
      capture.stream.add(tone(24000));
      await c.pause();
      expect(c.durationUs, 500000);
      expect(capture.streams.length, 1);
      await c.start();
      capture.stream.add(tone(24000, hz: 240));
      await c.stop();
      expect(c.state, PracticeState.results);
      expect(c.durationUs, 1000000);
      expect(capture.streams.length, 2);
      expect(capture.capturing, false);
      expect(c.session!.segments.map((s) => s.reset), [true, true]);
      await c.discard();
      expect(await repo.list(), isEmpty);
      await c.shutdown();
      c.dispose();
    },
  );
  test('permission denial never creates or saves an audio session', () async {
    final capture = FakeCapture()..denied = true,
        c = PracticeSessionController(
          capture,
          SessionRepository(root),
          processorFactory: (_) async => FakeProcessor(),
        )..consent = true;
    await c.start();
    expect(c.state, PracticeState.error);
    expect(c.session, isNull);
    expect(await c.repository.list(), isEmpty);
    await c.shutdown();
    c.dispose();
  });
  test(
    'stop during delayed permission waits then releases before results',
    () async {
      final capture = FakeCapture()..permission = Completer<void>(),
          c = PracticeSessionController(
            capture,
            SessionRepository(root),
            processorFactory: (_) async => FakeProcessor(),
          )..consent = true;
      final start = c.start(), stop = c.stop(interruption: 'Foreground lost');
      capture.permission!.complete();
      await start;
      await stop;
      expect(capture.capturing, false);
      expect(c.live.current, isNull);
      await c.discard();
      await c.shutdown();
      c.dispose();
    },
  );
  test(
    'player timestamps drive all graphs; pause ignores further position ticks',
    () async {
      final player = FakeSessionPlayer(),
          s = metadata(
            segments: const [
              SessionSegment('part-000000.wav', 48000),
              SessionSegment('part-000001.wav', 48000, reset: true),
            ],
          );
      final readPositions = <int>[];
      final r = SessionReplayController(
        root.path,
        s,
        player: player,
        reader: (p, at, d, v) async {
          readPositions.add(at);
          return ReplayWindow(
            [testFrame(time: at)],
            testFrame(time: at),
            const [],
            0,
            d,
          );
        },
      );
      await r.initialize();
      await r.play();
      player.ticks.add(const Duration(milliseconds: 500));
      await Future<void>.delayed(Duration.zero);
      expect(r.positionUs, 500000);
      expect(r.current!.timestampUs, 500000);
      await r.pause();
      player.ticks.add(const Duration(milliseconds: 800));
      expect(r.positionUs, 500000);
      await r.seek(1500000);
      expect(player.at, const Duration(milliseconds: 500));
      expect(player.path, endsWith('part-000001.wav'));
      expect(r.current!.timestampUs, 1500000);
      await r.play();
      final count = player.sources;
      await r.zoom(4);
      expect(player.sources, count); // graph-only changes never reload audio
      player.ends.add(null);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(r.playing, false);
      expect(r.positionUs, 2000000);
      await r.close();
      r.dispose();
      expect(player.disposed, true);
    },
  );
  test(
    'replay keeps showing analysis when reading is slower than playback',
    () async {
      // On a phone a window read takes longer than the 100 ms position tick.
      // Every read used to go stale before it finished, so the graphs stayed
      // blank for most of the recording.
      final player = FakeSessionPlayer(),
          s = metadata(
            segments: const [SessionSegment('part-000000.wav', 480000)],
          );
      var reads = 0;
      final r = SessionReplayController(
        root.path,
        s,
        player: player,
        reader: (p, at, d, v) async {
          reads++;
          await Future<void>.delayed(const Duration(milliseconds: 250));
          final frames = [
            for (
              var t = (at - 8000000).clamp(10000, d) ~/ 20000 * 20000 + 10000;
              t < at + replayLookaheadUs && t < d;
              t += 20000
            )
              testFrame(time: t),
          ];
          return ReplayWindow(frames, null, const [], 0, d);
        },
      );
      await r.initialize();
      await r.play();
      var shown = 0, ticks = 0;
      for (var ms = 100; ms <= 6000; ms += 100) {
        player.ticks.add(Duration(milliseconds: ms));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        ticks++;
        if (r.current != null &&
            r.history.isNotEmpty &&
            r.history.last.timestampUs <= r.positionUs) {
          shown++;
        }
      }
      expect(shown, greaterThanOrEqualTo(ticks - 3));
      // Reads happen about once a second, not on every tick.
      expect(reads, lessThan(ticks ~/ 3));
      await r.close();
      r.dispose();
    },
  );
  test('late replay window cannot overwrite a newer seek', () async {
    final player = FakeSessionPlayer(),
        s = metadata(
          segments: const [SessionSegment('part-000000.wav', 96000)],
        );
    final delayed = Completer<ReplayWindow>();
    var first = true;
    final r = SessionReplayController(
      root.path,
      s,
      player: player,
      reader: (p, at, d, v) async {
        if (first) {
          first = false;
          return delayed.future;
        }
        return ReplayWindow([], testFrame(time: at), const [], 0, d);
      },
    );
    final initialize = r.initialize();
    final seek = r.seek(1000000);
    delayed.complete(
      ReplayWindow([], testFrame(time: 0), const [], 0, 2000000),
    );
    await initialize;
    await seek;
    expect(r.positionUs, 1000000);
    expect(r.current!.timestampUs, 1000000);
    await r.close();
    r.dispose();
  });
  test(
    'every one-byte eight-channel fragment is retained across alignment',
    () async {
      final bytes = Uint8List.fromList(List.generate(160, (i) => i));
      final w = StreamingSessionWriter(root, 48000, 8, segmentBytes: 64);
      for (final b in bytes) {
        w.add(Uint8List.fromList([b]));
      }
      final first = w.close(), second = w.close();
      expect(identical(first, second), true);
      await first;
      expect(w.frames, 10);
      expect(w.failure, isNull);
      final reconstructed = BytesBuilder();
      for (final s in w.segments) {
        final audio = SegmentAudio.open(
          '${root.path}/${s.file}',
          RecordingVault.key,
          channels: 8,
        );
        reconstructed.add(audio.readPcm(0, s.frames));
        audio.close();
      }
      expect(reconstructed.takeBytes(), bytes);
    },
  );
  test(
    'cancelled analysis keeps original audio and can retry cleanly',
    () async {
      final w = StreamingSessionWriter(root, 48000, 1);
      w.add(tone(96000));
      await w.close();
      final s = metadata(segments: w.segments), cancel = AnalysisCancellation();
      final job = analyzeSession(
        root.path,
        s,
        cancellation: cancel,
        onProgress: (_) => cancel.cancel(),
      );
      await expectLater(job, throwsA(isA<AnalysisCancelled>()));
      // The recording is untouched: still one second of sealed audio.
      final audio = SegmentAudio.open(
        '${root.path}/${w.segments.first.file}',
        RecordingVault.key,
        channels: 1,
      );
      expect(audio.frameCount, 96000);
      audio.close();
      final retry = await analyzeSession(root.path, s);
      expect(retry.summary!['mean_hz'], closeTo(180, 5));
    },
  );
  test(
    'hundreds of seeks coalesce to one pending target and EOF stays paused',
    () async {
      final player = FakeSessionPlayer()..delay = Completer<void>();
      final r = SessionReplayController(
        root.path,
        metadata(segments: const [SessionSegment('part-000000.wav', 48000)]),
        player: player,
        reader: (p, at, d, v) async => ReplayWindow([], null, const [], 0, d),
      );
      final first = r.seek(100000);
      await Future<void>.delayed(Duration.zero);
      for (var i = 0; i < 500; i++) {
        expect(identical(r.seek(200000 + i * 1000), first), true);
      }
      expect(r.positionUs, 699000);
      player.delay!.complete();
      await first;
      expect(r.positionUs, 699000);
      expect(player.seeks, 2);
      await r.play();
      await r.seek(1000000);
      expect(r.playing, false);
      expect(r.current, isNull);
      await r.close();
      r.dispose();
    },
  );
  test(
    'analysis errors survive player commands and never substitute live metrics',
    () async {
      final player = FakeSessionPlayer();
      final r = SessionReplayController(
        root.path,
        metadata(segments: const [SessionSegment('part-000000.wav', 48000)]),
        player: player,
        reader: (p, at, d, v) async =>
            throw const FormatException('Missing recorded sidecar'),
      );
      await r.seek(500000);
      expect(r.error, contains('Missing recorded sidecar'));
      expect(r.current, isNull);
      expect(r.history, isEmpty);
      await r.close();
      r.dispose();
    },
  );
  test(
    'silence clipping and low periodicity never enter pitch percentages',
    () {
      AnalysisFrame signal(int flags, double periodicity) {
        final f = testFrame();
        return AnalysisFrame(
          timestampUs: f.timestampUs,
          sampleRate: f.sampleRate,
          analysisRate: f.analysisRate,
          frameSize: f.frameSize,
          hopSize: f.hopSize,
          fftSize: f.fftSize,
          flags: flags,
          rmsDb: f.rmsDb,
          f0: f.f0,
          periodicity: periodicity,
          formants: f.formants,
          spectrumDb: f.spectrumDb,
        );
      }

      final d = PitchDistribution(const PitchCategories());
      d.add(signal(1, .99), 0, 100000);
      d.add(signal(4, .99), 100000, 200000);
      d.add(signal(0, .849), 200000, 300000);
      d.add(signal(0, .85), 300000, 600000);
      expect(d.voicedUs, 300000);
      expect(d.percentages, [0, 0, 100]);
      expect(d.summary(600000)['excluded_us'], 300000);
    },
  );
}
