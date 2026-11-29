import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'package:voice_vault/voice_vault.dart';
import 'sealed_storage.dart';

/// Result of encrypting the recordings an older version left unencrypted.
class MigrationReport {
  const MigrationReport(this.converted, this.failed);
  final int converted, failed;
}

/// Encrypts every remaining plain recording file under [roots] (practice
/// sessions and reference samples). Each file is sealed to a temporary copy,
/// verified byte for byte, and only then replaces the original, so a failure
/// or crash never loses a recording; failed files stay as they were and are
/// retried on the next launch. Old WAV segments become sealed raw PCM16.
Future<MigrationReport> migrateRecordings(VaultKey key, List<Directory> roots) {
  final keyBytes = Uint8List.fromList(key.bytes);
  final paths = [for (final r in roots) r.path];
  return Isolate.run(() => migrateRecordingsSync(VaultKey(keyBytes), paths));
}

final _segment = RegExp(r'^part-\d{6,}\.wav$');
const _piece = 1 << 20;

MigrationReport migrateRecordingsSync(VaultKey key, List<String> roots) {
  var converted = 0, failed = 0;
  for (final root in roots) {
    final dir = Directory(root);
    if (!dir.existsSync()) continue;
    final files = dir
        .listSync(recursive: true, followLinks: false)
        .whereType<File>()
        .toList();
    // First remove temporaries left by an interrupted earlier migration.
    for (final file in files) {
      if (file.path.endsWith('.migrating') && file.existsSync()) {
        file.deleteSync();
      }
    }
    for (final entity in files) {
      final path = entity.path, name = entity.uri.pathSegments.last;
      // Temporaries and unfinished reference staging folders.
      if (name.endsWith('.migrating') ||
          name.endsWith('.pending') ||
          entity.uri.pathSegments.any((s) => s.startsWith('.pending_'))) {
        continue;
      }
      if (isSealedFile(path)) continue;
      try {
        _migrateFile(path, key, segment: _segment.hasMatch(name));
        converted++;
      } catch (_) {
        failed++;
        final temp = File('$path.migrating');
        if (temp.existsSync()) temp.deleteSync();
      }
    }
  }
  return MigrationReport(converted, failed);
}

void _migrateFile(String path, VaultKey key, {required bool segment}) {
  final source = File(path).openSync();
  final tempPath = '$path.migrating';
  int start, end;
  try {
    final length = source.lengthSync();
    if (segment) {
      // A legacy WAV segment: keep only whole PCM frames after the header.
      final header = source.readSync(wavHeaderBytes);
      final channels = ByteData.sublistView(
        header,
      ).getUint16(22, Endian.little);
      if (channels < 1 || channels > 8) {
        throw const FormatException('Unsupported segment');
      }
      final (offset, frames) = legacySegmentLayout(header, length, channels);
      start = offset;
      end = offset + frames * channels * 2;
    } else {
      start = 0;
      end = length;
    }
    final writer = SealedFileWriter(tempPath, key);
    try {
      for (var at = start; at < end; at += _piece) {
        source.setPositionSync(at);
        writer.add(source.readSync(min(_piece, end - at)));
      }
      writer.close();
    } catch (_) {
      writer.abandon();
      rethrow;
    }
    // Verify the sealed copy against the original before replacing it.
    final reader = SealedFileReader.open(tempPath, key);
    try {
      if (reader.length != end - start) {
        throw const FormatException('Migration length mismatch');
      }
      for (var at = 0; at < reader.length; at += _piece) {
        source.setPositionSync(start + at);
        final want = source.readSync(min(_piece, reader.length - at));
        final got = reader.read(at, want.length);
        for (var i = 0; i < want.length; i++) {
          if (want[i] != got[i]) {
            throw const FormatException('Migration verification failed');
          }
        }
      }
    } finally {
      reader.close();
    }
  } finally {
    source.closeSync();
  }
  File(tempPath).renameSync(path);
}
