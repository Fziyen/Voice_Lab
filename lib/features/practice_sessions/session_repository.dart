import 'dart:convert';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:voice_io/io.dart';
import 'package:voice_vault/voice_vault.dart';

import '../../core/security/playback_files.dart';
import '../../core/security/recording_migration.dart';
import '../../core/security/recording_vault.dart';
import '../../core/security/sealed_storage.dart';
import 'session_models.dart';
import 'streaming_session_writer.dart';

class SessionEntry {
  const SessionEntry(this.id, this.saved, this.session, this.problem);
  final String id;
  final bool saved;
  final PracticeSession? session;
  final String? problem;
}

/// Practice recordings on this device. Every file is sealed (encrypted) with
/// the recording key; see `core/security`.
class SessionRepository {
  SessionRepository(this.root, {VaultKey? key})
    : key = key ?? RecordingVault.key;
  final Directory root;
  final VaultKey key;
  static Future<SessionRepository>? _local;

  /// The app's repository: loads the recording key and encrypts any
  /// recordings left unencrypted by an older version first (once per launch).
  static Future<SessionRepository> local() => _local ??= () async {
    try {
      final key = await RecordingVault.load();
      final support = await getApplicationSupportDirectory();
      final root = Directory('${support.path}/practice_sessions');
      await PlaybackFiles.sweep();
      await migrateRecordings(key, [
        root,
        Directory('${support.path}/voice_lab_reference_samples'),
      ]);
      return SessionRepository(root, key: key);
    } catch (_) {
      _local = null; // Retry on the next request.
      rethrow;
    }
  }();
  Directory directory(String id, {bool saved = false}) {
    if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id)) {
      throw ArgumentError('Invalid session ID');
    }
    return Directory('${root.path}/${saved ? 'saved' : 'drafts'}/$id');
  }

  Future<void> write(PracticeSession session, {bool saved = false}) async {
    final dir = directory(session.id, saved: saved);
    await dir.create(recursive: true);
    await writeSealed(
      '${dir.path}/session.json',
      key,
      utf8.encode(session.encode()),
    );
  }

  Future<PracticeSession> load(String id, {bool saved = false}) async =>
      PracticeSession.decode(
        utf8.decode(
          await readStoredBytes(
            '${directory(id, saved: saved).path}/session.json',
            key,
          ),
        ),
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
        } on SealedFileException {
          entries.add(
            SessionEntry(
              id,
              saved,
              null,
              'This recording can’t be decrypted on this device: its key is '
              'missing or the files are damaged. Delete locally.',
            ),
          );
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

  /// Explicit recovery only, never auto-saved: keeps every complete frame and
  /// repairs interrupted segments.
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
      final name = part.uri.pathSegments.last;
      final previous = original.segments
          .where((s) => s.file == name)
          .firstOrNull;
      if (isSealedFile(part.path)) {
        // Keep every complete encrypted chunk; drop a torn tail.
        final bytes = recoverSealedFile(part.path, key);
        segments.add(
          SessionSegment(
            name,
            bytes ~/ (original.channels * 2),
            reset: previous?.reset ?? true,
          ),
        );
        continue;
      }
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
        // Known finalized boundaries retain pause mapping; unknown final part
        // resets conservatively after an abrupt process termination.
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
      setup: original.setup,
      interruption:
          'Recovered after interruption; final incomplete channel frame excluded.',
    );
    await write(repaired);
    return repaired;
  }

  /// Stars or unstars a session; the star is kept in its own file.
  Future<PracticeSession> setStarred(
    PracticeSession session, {
    required bool saved,
    required bool value,
  }) async {
    final next = session.copy(starred: value);
    await write(next, saved: saved);
    return next;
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
