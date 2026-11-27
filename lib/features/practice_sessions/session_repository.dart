import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'session_models.dart';
import 'streaming_session_writer.dart';

class SessionEntry {
  const SessionEntry(this.id, this.saved, this.session, this.problem);
  final String id;
  final bool saved;
  final PracticeSession? session;
  final String? problem;
}

class SessionRepository {
  SessionRepository(this.root);
  final Directory root;
  static Future<SessionRepository> local() async => SessionRepository(
    Directory(
      '${(await getApplicationSupportDirectory()).path}/practice_sessions',
    ),
  );
  Directory directory(String id, {bool saved = false}) {
    if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id)) {
      throw ArgumentError('Invalid session ID');
    }
    return Directory('${root.path}/${saved ? 'saved' : 'drafts'}/$id');
  }

  Future<void> write(PracticeSession session, {bool saved = false}) async {
    final dir = directory(session.id, saved: saved);
    await dir.create(recursive: true);
    final temp = File('${dir.path}/session.pending');
    await temp.writeAsString(session.encode(), flush: true);
    await temp.rename('${dir.path}/session.json');
  }

  Future<PracticeSession> load(String id, {bool saved = false}) async =>
      PracticeSession.decode(
        await File(
          '${directory(id, saved: saved).path}/session.json',
        ).readAsString(),
      );
  Future<void> save(PracticeSession session) async {
    await write(session);
    final destination = directory(session.id, saved: true);
    if (await destination.exists()) throw StateError('Session already saved');
    await destination.parent.create(recursive: true);
    await directory(session.id).rename(destination.path);
  }

  Future<void> delete(String id, {bool saved = false}) async {
    final dir = directory(id, saved: saved);
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  Future<List<SessionEntry>> list() async {
    final entries = <SessionEntry>[];
    for (final saved in [false, true]) {
      final parent = Directory('${root.path}/${saved ? 'saved' : 'drafts'}');
      if (!await parent.exists()) continue;
      await for (final entity in parent.list(followLinks: false)) {
        if (entity is! Directory) continue;
        final id = entity.uri.pathSegments.where((s) => s.isNotEmpty).last;
        try {
          final session = await load(id, saved: saved);
          entries.add(SessionEntry(id, saved, session, null));
        } catch (_) {
          entries.add(
            SessionEntry(
              id,
              saved,
              null,
              'Interrupted or damaged session. Delete locally.',
            ),
          );
        }
      }
    }
    entries.sort(
      (a, b) => (b.session?.created ?? DateTime(1970)).compareTo(
        a.session?.created ?? DateTime(1970),
      ),
    );
    return entries;
  }

  /// Explicit recovery only: infer complete frames from OUR canonical WAV files,
  /// truncate a torn channel frame and repair RIFF lengths. Never auto-save.
  Future<PracticeSession> recover(String id) async {
    final original = await load(id);
    final dir = directory(id), parts = <File>[];
    await for (final e in dir.list(followLinks: false)) {
      if (e is File &&
          RegExp(r'^part-\d{6,}\.wav$').hasMatch(e.uri.pathSegments.last)) {
        parts.add(e);
      }
    }
    parts.sort((a, b) => a.path.compareTo(b.path));
    final segments = <SessionSegment>[];
    for (final part in parts) {
      final f = await part.open(mode: FileMode.append);
      try {
        final length = await f.length();
        if (length < 44) {
          throw const FormatException('Truncated segment header');
        }
        await f.setPosition(0);
        final header = await f.read(44), d = ByteData.sublistView(header);
        if (String.fromCharCodes(header.sublist(0, 4)) != 'RIFF' ||
            String.fromCharCodes(header.sublist(8, 16)) != 'WAVEfmt ' ||
            String.fromCharCodes(header.sublist(36, 40)) != 'data' ||
            d.getUint16(20, Endian.little) != 1 ||
            d.getUint16(34, Endian.little) != 16 ||
            d.getUint32(24, Endian.little) != original.rate ||
            d.getUint16(22, Endian.little) != original.channels ||
            length > 0xffff0000) {
          throw const FormatException('Not a supported session segment');
        }
        final bytes =
            (length - 44) ~/ (original.channels * 2) * original.channels * 2;
        await f.truncate(44 + bytes);
        await f.setPosition(0);
        await f.writeFrom(waveHeader(original.rate, original.channels, bytes));
        await f.flush();
        final name = part.uri.pathSegments.last;
        // Known finalized boundaries retain pause mapping; unknown final part
        // resets conservatively after an abrupt process termination.
        final previous = original.segments
            .where((s) => s.file == name)
            .firstOrNull;
        segments.add(
          SessionSegment(
            name,
            bytes ~/ (original.channels * 2),
            reset: previous?.reset ?? true,
          ),
        );
      } finally {
        await f.close();
      }
    }
    if (segments.every((s) => s.frames == 0)) {
      throw StateError('No complete audio to recover');
    }
    final repaired = PracticeSession(
      id: original.id,
      created: original.created,
      rate: original.rate,
      channels: original.channels,
      segments: segments,
      categories: original.categories,
      name: original.name,
      notes: original.notes,
      interruption:
          'Recovered after interruption; final incomplete channel frame excluded.',
    );
    await write(repaired);
    return repaired;
  }

  Future<void> rename(
    PracticeSession session, {
    required bool saved,
    required String name,
    required String notes,
  }) => write(
    session.copy(name: name, notes: notes),
    saved: saved,
  );
}

// No database dependency: one atomic manifest plus fixed-width, timestamp-sorted
// acoustic and waveform sidecars per session; bounded random-access queries.
String sessionJson(Map<String, Object?> value) => jsonEncode(value);
