// Recordings, their analysis and their details are stored encrypted; the
// app still records, analyses, replays and exports exactly as before.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/core/security/playback_files.dart';
import 'package:voice_trainer/core/security/recording_migration.dart';
import 'package:voice_trainer/core/security/recording_vault.dart';
import 'package:voice_trainer/core/security/sealed_storage.dart';
import 'package:voice_trainer/features/practice_sessions/session_analysis.dart';
import 'package:voice_trainer/features/practice_sessions/session_export.dart';
import 'package:voice_trainer/features/practice_sessions/session_models.dart';
import 'package:voice_trainer/features/practice_sessions/session_replay_controller.dart';
import 'package:voice_trainer/features/practice_sessions/session_repository.dart';
import 'package:voice_trainer/features/practice_sessions/streaming_session_writer.dart';
import 'package:voice_vault/voice_vault.dart'
    show looksSealed, SealedFileWriter;
import 'practice_session_test.dart' show tone, FakeSessionPlayer, containsRun;

/// Records [audio] into a saved session with a name and notes, analysed.
Future<(SessionRepository, PracticeSession, Directory)> recordedSession(
  Directory root,
  Uint8List audio,
) async {
  final repo = SessionRepository(root);
  final dir = repo.directory('enc');
  await dir.create(recursive: true);
  final w = StreamingSessionWriter(dir, 48000, 1);
  w.add(audio);
  await w.pause(); // Two segments, as after Pause/Resume.
  w.add(tone(24000, hz: 240));
  await w.close();
  var s = PracticeSession(
    id: 'enc',
    created: DateTime.utc(2026, 11, 29),
    rate: 48000,
    channels: 1,
    segments: w.segments,
    categories: const PitchCategories(),
    name: 'Morning warm-up',
    notes: 'felt strained on high notes',
  );
  await repo.write(s);
  s = await analyzeSession(dir.path, s);
  await repo.write(s);
  return (repo, s, dir);
}

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('enc-'));
  tearDown(() => root.deleteSync(recursive: true));

  test('every stored file is encrypted and leaks nothing readable', () async {
    final audio = tone(48000);
    final (_, _, dir) = await recordedSession(root, audio);
    final files = dir.listSync().whereType<File>().toList();
    expect(
      files.map((f) => f.uri.pathSegments.last).toSet(),
      containsAll([
        'part-000000.wav',
        'part-000001.wav',
        'session.json',
        'acoustics.bin',
        'waveform.bin',
      ]),
    );
    for (final f in files) {
      final bytes = f.readAsBytesSync();
      final name = f.uri.pathSegments.last;
      expect(looksSealed(bytes), isTrue, reason: '$name is encrypted');
      expect(containsRun(bytes, audio.sublist(2000, 2064)), isFalse);
      for (final secret in ['Morning warm-up', 'strained', 'summary']) {
        expect(
          containsRun(bytes, utf8.encode(secret)),
          isFalse,
          reason: '$name reveals "$secret"',
        );
      }
      expect(containsRun(bytes, utf8.encode('RIFF')), isFalse);
    }
  });

  test(
    'the app reads, replays and exports encrypted sessions as before',
    () async {
      final audio = tone(48000);
      final (repo, s, dir) = await recordedSession(root, audio);
      final loaded = await repo.load('enc');
      expect(loaded.name, 'Morning warm-up');
      expect(loaded.notes, 'felt strained on high notes');
      expect(loaded.summary!['mean_hz'], isNotNull);
      expect((await repo.list()).single.session!.name, 'Morning warm-up');

      final window = await readReplayWindow(dir.path, 500000, s.durationUs, 30);
      expect(window.frames, isNotEmpty);
      expect(window.current!.f0, closeTo(180, 5));
      expect(window.waveform, isNotEmpty);

      // Export: the same plain zip as before, with the audio intact.
      final zip = ZipDecoder().decodeBytes(
        await buildSessionExport(s, dir.path),
      );
      final wav = zip.findFile('recording.wav')!.content as List<int>;
      expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
      expect(wav.sublist(44, 44 + audio.length), audio);
      expect(wav.length, 44 + (48000 + 24000) * 2);
      final json = jsonDecode(
        utf8.decode(zip.findFile('session.json')!.content as List<int>),
      );
      expect(json['notes'], 'felt strained on high notes');
    },
  );

  test(
    'playback uses a temporary decrypted copy that is then deleted',
    () async {
      final audio = tone(48000);
      final (_, s, dir) = await recordedSession(root, audio);
      final player = FakeSessionPlayer();
      final r = SessionReplayController(
        dir.path,
        s,
        player: player,
        reader: (p, at, d, v) async => ReplayWindow([], null, const [], 0, d),
      );
      await r.play();
      final first = player.path!;
      expect(first, isNot(startsWith(dir.path)));
      final copy = File(first).readAsBytesSync();
      expect(String.fromCharCodes(copy.sublist(0, 4)), 'RIFF');
      expect(copy.sublist(44), audio);
      // Moving to the second segment replaces (and deletes) the first copy.
      await r.seek(1500000);
      expect(player.path, isNot(first));
      expect(File(first).existsSync(), isFalse);
      final second = player.path!;
      await r.close();
      r.dispose();
      expect(File(second).existsSync(), isFalse);
    },
  );

  test('leftover playback copies are cleared at launch', () async {
    final dir = Directory('${root.path}/playback');
    final files = PlaybackFiles(directory: () async => dir);
    final path = await files.bytes(Uint8List.fromList([1, 2, 3]));
    expect(File(path).existsSync(), isTrue);
    await PlaybackFiles.sweep(() async => dir);
    expect(File(path).existsSync(), isFalse);
  });

  test(
    'a recording interrupted by a crash recovers its complete audio',
    () async {
      final repo = SessionRepository(root);
      final dir = repo.directory('crash');
      await dir.create(recursive: true);
      await repo.write(
        PracticeSession(
          id: 'crash',
          created: DateTime.utc(2026, 11, 29),
          rate: 48000,
          channels: 1,
          segments: const [],
          categories: const PitchCategories(),
        ),
      );
      // The app dies mid-recording: complete chunks are on disk, the segment
      // was never finished.
      final audio = tone(48000);
      final w = SealedFileWriter(
        '${dir.path}/part-000000.wav',
        RecordingVault.key,
      )..add(audio);
      w.abandon();
      final recovered = await repo.recover('crash');
      final frames = recovered.segments.single.frames;
      expect(frames, greaterThan(48000 - 16384));
      final read = SegmentAudio.open(
        '${dir.path}/part-000000.wav',
        RecordingVault.key,
        channels: 1,
      );
      expect(read.readPcm(0, frames), audio.sublist(0, frames * 2));
      read.close();
    },
  );

  test('recordings from older versions are encrypted without loss', () async {
    final audio = tone(48000);
    final (repo, s, dir) = await recordedSession(root, audio);
    final expected = {
      for (final f in dir.listSync().whereType<File>())
        f.uri.pathSegments.last: readStoredBytesSync(
          f.path,
          RecordingVault.key,
        ),
    };
    // Recreate what an older version stored: plain files, WAV segments.
    for (final entry in expected.entries) {
      final path = '${dir.path}/${entry.key}';
      if (entry.key.startsWith('part-')) {
        File(path).writeAsBytesSync([
          ...waveHeader(48000, 1, entry.value.length),
          ...entry.value,
        ]);
      } else {
        File(path).writeAsBytesSync(entry.value);
      }
    }
    // An unfinished temporary copy from an interrupted migration.
    File('${dir.path}/acoustics.bin.migrating').writeAsBytesSync([1, 2, 3]);
    // Old plain files still read fine before migrating.
    expect((await repo.load('enc')).name, 'Morning warm-up');

    final report = await migrateRecordings(RecordingVault.key, [root]);
    expect(report.converted, expected.length);
    expect(report.failed, 0);
    expect(File('${dir.path}/acoustics.bin.migrating').existsSync(), isFalse);
    for (final entry in expected.entries) {
      final path = '${dir.path}/${entry.key}';
      expect(isSealed(path), isTrue, reason: entry.key);
      expect(
        readStoredBytesSync(path, RecordingVault.key),
        entry.value,
        reason: '${entry.key} content unchanged',
      );
    }
    // Everything still works, and a second run changes nothing.
    final window = await readReplayWindow(dir.path, 500000, s.durationUs, 30);
    expect(window.current!.f0, closeTo(180, 5));
    final again = await migrateRecordings(RecordingVault.key, [root]);
    expect(again.converted, 0);
  });

  test('a file that cannot be migrated is left exactly as it was', () async {
    final dir = Directory('${root.path}/saved/broken')
      ..createSync(recursive: true);
    final bad = File('${dir.path}/part-000000.wav')
      ..writeAsBytesSync(List.filled(100, 7)); // Not a WAV.
    final good = File('${dir.path}/session.json')..writeAsStringSync('{}');
    final report = await migrateRecordings(RecordingVault.key, [root]);
    expect(report.failed, 1);
    expect(report.converted, 1);
    expect(bad.readAsBytesSync(), List.filled(100, 7));
    expect(isSealed(good.path), isTrue);
    expect(File('${bad.path}.migrating').existsSync(), isFalse);
  });

  test(
    'a recording sealed with another key is reported, not misread',
    () async {
      await recordedSession(root, tone(48000));
      final other = SessionRepository(root, key: VaultKey.random());
      final entry = (await other.list()).single;
      expect(entry.session, isNull);
      expect(entry.problem, contains('can’t be decrypted'));
    },
  );

  group('recording key', () {
    final saved = RecordingVault.isLoaded ? RecordingVault.key : null;
    tearDown(() => RecordingVault.useKey(saved));

    test('is created once and reused across launches', () async {
      RecordingVault.useKey(null);
      expect(() => RecordingVault.key, throwsStateError);
      final store = MemoryRecordingKeyStore();
      final first = await RecordingVault.load(store);
      expect(store.value, first.bytes);
      RecordingVault.useKey(null); // Next launch.
      final second = await RecordingVault.load(store);
      expect(second.bytes, first.bytes);
    });

    test('a failing key store never replaces the key', () async {
      RecordingVault.useKey(null);
      final store = FailingKeyStore();
      await expectLater(RecordingVault.load(store), throwsStateError);
      expect(store.writes, 0);
      expect(RecordingVault.isLoaded, isFalse);
      // Without a key nothing can be written unencrypted.
      expect(() => StreamingSessionWriter(root, 48000, 1), throwsStateError);
    });
  });
}

bool isSealed(String path) => looksSealed(File(path).readAsBytesSync());

class FailingKeyStore implements RecordingKeyStore {
  int writes = 0;
  @override
  Future<Uint8List?> read() async => throw StateError('Keystore unavailable');
  @override
  Future<void> write(Uint8List key) async => writes++;
}
