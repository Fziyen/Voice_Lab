import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:voice_io/bytes.dart';
import 'package:voice_io/io.dart';
import 'package:voice_io/isolate.dart';
import 'package:voice_vault/voice_vault.dart';

import '../security/sealed_storage.dart';

/// Voice Lab backup file, version 1.
///
/// ```text
/// header  40 B   "VLBACKUP" | u32 version (1) | u32 Argon2id memory KiB |
///                u32 passes | u32 reserved (0) | 16 B salt
/// body           a sealed file (voice_vault format) keyed by
///                Argon2id(passphrase, salt), holding the archive below
/// archive        "VLARCHV1" | entries | u16 0
/// entry          u16 name length | UTF-8 name | u64 size | size bytes
/// ```
///
/// Everything after the header is encrypted and authenticated, so a wrong
/// passphrase, a damaged file or any change fails to open. The header holds
/// no secrets.
const backupMagic = 'VLBACKUP';
const backupVersion = 1;
const backupHeaderBytes = 40;
const archiveMagic = 'VLARCHV1';
const backupExtension = 'vlbackup';

/// Shortest passphrase a backup accepts.
const minPassphraseLength = 8;

enum BackupProblem { notBackup, unsupported, wrongPassphrase, damaged }

class BackupException implements Exception {
  const BackupException(this.problem);
  final BackupProblem problem;

  String get message => switch (problem) {
    BackupProblem.notBackup => 'This file isn’t a Voice Lab backup.',
    BackupProblem.unsupported =>
      'This backup was made by a newer version of Voice Lab. Update the app, then try again.',
    BackupProblem.wrongPassphrase =>
      'Wrong passphrase, or the backup file is damaged.',
    BackupProblem.damaged =>
      'The backup file is damaged. Anything restored before the damage was kept.',
  };

  @override
  String toString() => 'BackupException: $message';
}

class BackupHeader {
  const BackupHeader(this.cost, this.salt);
  final PassphraseCost cost;
  final Uint8List salt;

  factory BackupHeader.fresh({PassphraseCost cost = PassphraseCost.backup}) {
    final random = Random.secure();
    return BackupHeader(
      cost,
      Uint8List.fromList(List.generate(16, (_) => random.nextInt(256))),
    );
  }

  Uint8List encode() {
    final b = Uint8List(backupHeaderBytes), d = ByteData.sublistView(b);
    b.setAll(0, ascii.encode(backupMagic));
    d.setUint32(8, backupVersion, Endian.little);
    d.setUint32(12, cost.memoryKiB, Endian.little);
    d.setUint32(16, cost.passes, Endian.little);
    b.setAll(24, salt);
    return b;
  }

  static BackupHeader decode(List<int> bytes) {
    if (bytes.length < backupHeaderBytes ||
        ascii.decode(bytes.sublist(0, 8), allowInvalid: true) != backupMagic) {
      throw const BackupException(BackupProblem.notBackup);
    }
    final d = ByteData.sublistView(Uint8List.fromList(bytes));
    final version = d.getUint32(8, Endian.little);
    final cost = PassphraseCost(
      memoryKiB: d.getUint32(12, Endian.little),
      passes: d.getUint32(16, Endian.little),
    );
    if (version != backupVersion || d.getUint32(20, Endian.little) != 0) {
      throw const BackupException(BackupProblem.unsupported);
    }
    if (!cost.valid) throw const BackupException(BackupProblem.damaged);
    return BackupHeader(cost, Uint8List.fromList(bytes.sublist(24, 40)));
  }
}

/// Where the data to back up or restore lives on this device.
class BackupPlaces {
  const BackupPlaces({required this.sessions, required this.references});

  /// The session repository root (it holds `saved/` and `drafts/`).
  final String sessions;

  /// The reference recordings folder.
  final String references;
}

/// What a backup holds, and what a restore did.
class BackupSummary {
  const BackupSummary({
    this.sessions = 0,
    this.references = 0,
    this.skippedExisting = 0,
    this.skippedDamaged = 0,
    this.practiceLog,
    this.bytes = 0,
  });
  final int sessions, references, skippedExisting, skippedDamaged, bytes;

  /// The practice-day log carried by the backup (restore only).
  final String? practiceLog;
}

final _sessionId = RegExp(r'^[a-zA-Z0-9_-]{1,128}$');
final _referenceId = RegExp(r'^ref_[0-9a-f]{32}$');
final _sessionFile = RegExp(
  r'^(session\.json|acoustics\.bin|waveform\.bin|part-\d{6,}\.wav)$',
);
const _referenceFiles = {
  'sample.wav',
  'consent.json',
  'sample.json',
  'corpus.draft.json',
};
const _maxEntryBytes = 0x400000000; // 16 GiB
const _block = 1 << 20;

/// Writes the archive into a sealed stream with a container header.
class _ArchiveWriter {
  _ArchiveWriter(String path, String passphrase, PassphraseCost cost) {
    final header = BackupHeader.fresh(cost: cost);
    final key = deriveVaultKey(passphrase, header.salt, cost: cost);
    _out = SealedFileWriter(
      path,
      key,
      chunkBytes: 64 * 1024,
      prefix: header.encode(),
    );
    _out.add(ascii.encode(archiveMagic));
  }
  late final SealedFileWriter _out;

  void _head(String name, int size) {
    final n = utf8.encode(name);
    final b = ByteData(2 + n.length + 8);
    b.setUint16(0, n.length, Endian.little);
    b.buffer.asUint8List().setAll(2, n);
    b.writeUint64(2 + n.length, size, Endian.little);
    _out.add(b.buffer.asUint8List());
  }

  void bytes(String name, List<int> data) {
    _head(name, data.length);
    _out.add(data);
  }

  /// A stored (sealed or legacy plain) file, decrypted, in 1 MiB blocks.
  void stored(String name, StoredFile file, void Function(int) progress) {
    _head(name, file.length);
    for (var at = 0; at < file.length; at += _block) {
      final part = file.read(at, _block);
      _out.add(part);
      progress(part.length);
    }
  }

  void close() {
    _out.add([0, 0]);
    _out.close();
  }

  void abandon() => _out.abandon();
}

class _Entry {
  _Entry(this.name, this.offset, this.size);
  final String name;
  final int offset, size;
}

/// Reads archive entries in order from the sealed body.
class _ArchiveReader {
  _ArchiveReader(String path, String passphrase) {
    final file = File(path);
    final RandomAccessFile handle;
    try {
      handle = file.openSync();
    } on FileSystemException {
      throw const BackupException(BackupProblem.notBackup);
    }
    final BackupHeader header;
    try {
      header = BackupHeader.decode(handle.readSync(backupHeaderBytes));
    } finally {
      handle.closeSync();
    }
    final key = deriveVaultKey(passphrase, header.salt, cost: header.cost);
    try {
      _in = SealedFileReader.open(path, key, offset: backupHeaderBytes);
    } on SealedFileException {
      throw const BackupException(BackupProblem.wrongPassphrase);
    }
    if (ascii.decode(_read(8), allowInvalid: true) != archiveMagic) {
      _in.close();
      throw const BackupException(BackupProblem.damaged);
    }
  }
  late final SealedFileReader _in;
  int _at = 0;

  int get length => _in.length;

  Uint8List _read(int count) {
    final b = _in.read(_at, count);
    if (b.length != count) throw const BackupException(BackupProblem.damaged);
    _at += count;
    return b;
  }

  /// The next entry (its data is skipped over), or null at the end.
  _Entry? next() {
    final n = ByteData.sublistView(_read(2)).getUint16(0, Endian.little);
    if (n == 0) return null;
    final name = utf8.decode(_read(n), allowMalformed: true);
    final size = ByteData.sublistView(_read(8)).readUint64(0, Endian.little);
    if (size < 0 || size > _maxEntryBytes || _at + size > _in.length) {
      throw const BackupException(BackupProblem.damaged);
    }
    final entry = _Entry(name, _at, size);
    _at += size;
    return entry;
  }

  Uint8List data(_Entry e, int from, int count) =>
      _in.read(e.offset + from, min(count, e.size - from));

  void close() => _in.close();
}

/// Runs [work] on a background isolate, reporting progress (0–1).
Future<T> _background<T>(
  T Function(SendPort progress) work,
  void Function(double)? onProgress,
) async {
  final port = ReceivePort();
  port.listen((m) {
    if (m is double) onProgress?.call(m);
  });
  // Only the send end may cross into the isolate.
  final send = port.sendPort;
  try {
    return await Isolate.run(() => work(send));
  } finally {
    port.close();
  }
}

List<Directory> _children(String path) {
  final dir = Directory(path);
  if (!dir.existsSync()) return const [];
  return [
    for (final e in dir.listSync(followLinks: false))
      if (e is Directory) e,
  ]..sort((a, b) => a.path.compareTo(b.path));
}

String _base(FileSystemEntity e) =>
    e.uri.pathSegments.where((s) => s.isNotEmpty).last;

/// Writes every saved session, reference recording and the practice log into
/// [out], encrypted with [passphrase]. Unreadable sessions are left out and
/// counted. [deviceKey] decrypts this device's recordings.
Future<BackupSummary> createBackup({
  required String out,
  required String passphrase,
  required BackupPlaces places,
  required VaultKey deviceKey,
  String? practiceLog,
  PassphraseCost cost = PassphraseCost.backup,
  void Function(double)? onProgress,
}) {
  if (passphrase.length < minPassphraseLength) {
    throw ArgumentError('Passphrase too short');
  }
  return _background((progress) {
    // Plan: readable sessions and references, with their files.
    final sessions = <(String, List<File>)>[];
    final references = <(String, List<File>)>[];
    var damaged = 0, total = 0;
    for (final dir in _children('${places.sessions}/saved')) {
      final id = _base(dir);
      if (!_sessionId.hasMatch(id)) continue;
      final files = [
        for (final f in dir.listSync(followLinks: false))
          if (f is File && _sessionFile.hasMatch(_base(f))) f,
      ]..sort((a, b) => a.path.compareTo(b.path));
      final meta = files.where((f) => _base(f) == 'session.json').firstOrNull;
      try {
        if (meta == null) throw const FormatException('No session.json');
        jsonDecode(utf8.decode(readStoredBytesSync(meta.path, deviceKey)));
      } catch (_) {
        damaged++;
        continue;
      }
      sessions.add((id, files));
      total += files.fold(0, (s, f) => s + f.lengthSync());
    }
    for (final dir in _children(places.references)) {
      final id = _base(dir);
      if (!_referenceId.hasMatch(id)) continue;
      final files = [
        for (final f in dir.listSync(followLinks: false))
          if (f is File && _referenceFiles.contains(_base(f))) f,
      ]..sort((a, b) => a.path.compareTo(b.path));
      if (!files.any((f) => _base(f) == 'sample.wav')) continue;
      references.add((id, files));
      total += files.fold(0, (s, f) => s + f.lengthSync());
    }
    final writer = _ArchiveWriter(out, passphrase, cost);
    var done = 0;
    void advance(int n) {
      done += n;
      if (total > 0) progress.send(min(1.0, done / total));
    }

    try {
      writer.bytes(
        'manifest.json',
        utf8.encode(
          jsonEncode({
            'format': backupVersion,
            'app': 'Voice Lab',
            'created': DateTime.now().toUtc().toIso8601String(),
            'sessions': sessions.length,
            'references': references.length,
            'practice_log': practiceLog != null,
          }),
        ),
      );
      for (final (id, files) in sessions) {
        for (final f in files) {
          final stored = StoredFile.open(f.path, deviceKey);
          try {
            writer.stored('sessions/$id/${_base(f)}', stored, advance);
          } finally {
            stored.close();
          }
        }
      }
      for (final (id, files) in references) {
        for (final f in files) {
          final stored = StoredFile.open(f.path, deviceKey);
          try {
            writer.stored('references/$id/${_base(f)}', stored, advance);
          } finally {
            stored.close();
          }
        }
      }
      if (practiceLog != null) {
        writer.bytes('practice_log.json', utf8.encode(practiceLog));
      }
      writer.close();
    } catch (_) {
      writer.abandon();
      final file = File(out);
      if (file.existsSync()) file.deleteSync();
      rethrow;
    }
    progress.send(1.0);
    return BackupSummary(
      sessions: sessions.length,
      references: references.length,
      skippedDamaged: damaged,
      bytes: File(out).lengthSync(),
    );
  }, onProgress);
}

/// Restores a backup into this device: sessions and reference recordings it
/// doesn't already have, re-encrypted with [deviceKey]. Each one is staged and
/// only kept when complete and readable. The practice log is returned for the
/// caller to merge.
Future<BackupSummary> restoreBackup({
  required String path,
  required String passphrase,
  required BackupPlaces places,
  required VaultKey deviceKey,
  void Function(double)? onProgress,
}) => _background((progress) {
  final reader = _ArchiveReader(path, passphrase);
  final staging = Directory('${places.sessions}/.restore');
  if (staging.existsSync()) staging.deleteSync(recursive: true);
  var sessions = 0, references = 0, existing = 0, damaged = 0;
  String? practiceLog;
  // The folder being filled: (kind, id, staging dir, destination).
  (String, String, Directory, Directory)? open;
  final skipped = <String>{};

  void commit() {
    final o = open;
    open = null;
    if (o == null) return;
    final (kind, _, dir, destination) = o;
    var ok = false;
    try {
      if (kind == 'sessions') {
        final meta = '${dir.path}/session.json';
        final session = jsonDecode(
          utf8.decode(readStoredBytesSync(meta, deviceKey)),
        );
        final segments = (session as Map)['segments'] as List;
        ok = segments.every(
          (s) => File('${dir.path}/${(s as Map)['file']}').existsSync(),
        );
      } else {
        ok =
            File('${dir.path}/sample.wav').existsSync() &&
            File('${dir.path}/sample.json').existsSync();
      }
    } catch (_) {
      ok = false;
    }
    if (ok && !destination.existsSync()) {
      destination.parent.createSync(recursive: true);
      dir.renameSync(destination.path);
      kind == 'sessions' ? sessions++ : references++;
    } else {
      dir.deleteSync(recursive: true);
      damaged++;
    }
  }

  try {
    while (true) {
      final e = reader.next();
      if (e == null) break;
      progress.send(min(1.0, (e.offset + e.size) / max(1, reader.length)));
      final parts = e.name.split('/');
      if (e.name == 'manifest.json') {
        final m = jsonDecode(utf8.decode(reader.data(e, 0, e.size)));
        if (m is! Map || m['format'] != backupVersion) {
          throw const BackupException(BackupProblem.unsupported);
        }
        continue;
      }
      if (e.name == 'practice_log.json') {
        commit();
        if (e.size <= 1 << 20) {
          practiceLog = utf8.decode(
            reader.data(e, 0, e.size),
            allowMalformed: true,
          );
        }
        continue;
      }
      final valid =
          parts.length == 3 &&
          ((parts[0] == 'sessions' &&
                  _sessionId.hasMatch(parts[1]) &&
                  _sessionFile.hasMatch(parts[2])) ||
              (parts[0] == 'references' &&
                  _referenceId.hasMatch(parts[1]) &&
                  _referenceFiles.contains(parts[2])));
      if (!valid) continue; // Unknown or unsafe: never written.
      final (kind, id, name) = (parts[0], parts[1], parts[2]);
      final key = '$kind/$id';
      if (open == null || '${open!.$1}/${open!.$2}' != key) {
        commit();
        if (skipped.contains(key)) continue;
        final destination = Directory(
          kind == 'sessions'
              ? '${places.sessions}/saved/$id'
              : '${places.references}/$id',
        );
        if (destination.existsSync()) {
          skipped.add(key);
          existing++;
          continue;
        }
        final dir = Directory('${staging.path}/$kind-$id')
          ..createSync(recursive: true);
        open = (kind, id, dir, destination);
      }
      final writer = SealedFileWriter('${open!.$3.path}/$name', deviceKey);
      try {
        for (var at = 0; at < e.size; at += _block) {
          writer.add(reader.data(e, at, _block));
        }
        writer.close();
      } catch (_) {
        writer.abandon();
        rethrow;
      }
    }
    commit();
  } on SealedFileException {
    throw const BackupException(BackupProblem.damaged);
  } finally {
    reader.close();
    if (staging.existsSync()) staging.deleteSync(recursive: true);
  }
  progress.send(1.0);
  return BackupSummary(
    sessions: sessions,
    references: references,
    skippedExisting: existing,
    skippedDamaged: damaged,
    practiceLog: practiceLog,
  );
}, onProgress);
