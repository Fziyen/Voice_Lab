import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:voice_io/io.dart';
import 'package:voice_io/isolate.dart';
import 'package:voice_vault/voice_vault.dart';

import '../../core/security/recording_vault.dart';
import '../../core/security/sealed_storage.dart';

const referenceFileNames = [
  'sample.wav',
  'consent.json',
  'sample.json',
  'corpus.draft.json',
];

class ReferenceFiles {
  const ReferenceFiles(this.wavePath, this.bytes);
  final String wavePath;
  final Map<String, Uint8List> bytes;
  Future<Uint8List> zip() {
    final entries = bytes;
    return Isolate.run(() {
      final archive = Archive();
      for (final name in referenceFileNames) {
        final data = entries[name]!;
        archive.addFile(ArchiveFile(name, data.length, data));
      }
      return ZipEncoder().encodeBytes(archive);
    });
  }
}

/// Only an owned, non-symlink sample folder reaches this function. File sizes
/// are bounded before reading; hashing, header inspection and ZIP use isolates.
Future<ReferenceFiles> readReferenceFiles(String directory, String id) {
  final keyBytes = Uint8List.fromList(RecordingVault.key.bytes);
  return Isolate.run(() {
    final key = VaultKey(keyBytes);
    final bytes = <String, Uint8List>{};
    for (final name in referenceFileNames) {
      final path = '$directory/$name';
      final file = File(path);
      final limit = name == 'sample.wav' ? 44 + 96000 * 8 * 2 * 6 : 65536;
      // Sealed files are slightly larger than their contents.
      final stored = limit + limit ~/ 500 + 1024;
      if (FileSystemEntity.typeSync(path, followLinks: false) !=
              FileSystemEntityType.file ||
          file.lengthSync() > stored) {
        throw const FormatException('Incomplete/unsupported reference files');
      }
      final handle = file.openSync();
      Uint8List data;
      try {
        data = handle.readSync(stored + 1);
        if (data.length > stored) {
          throw const FormatException('Reference changed during reading');
        }
      } finally {
        handle.closeSync();
      }
      if (looksSealed(data)) data = openBytes(key, data);
      if (data.length > limit) {
        throw const FormatException('Incomplete/unsupported reference files');
      }
      bytes[name] = data.asUnmodifiableView();
    }
    Map<String, dynamic> json(String name) =>
        jsonDecode(utf8.decode(bytes[name]!)) as Map<String, dynamic>;
    final receipt = json('consent.json'),
        metadata = json('sample.json'),
        draft = json('corpus.draft.json');
    final hash = sha256.convert(bytes['sample.wav']!).toString();
    if (receipt['recording_id'] != id ||
        receipt['audio_sha256'] != hash ||
        receipt['local_analysis_allowed'] != true ||
        receipt['derived_export_allowed'] != true ||
        receipt['redistribution_allowed'] != false ||
        metadata['id'] != id ||
        !['a', 'i', 'u'].contains(metadata['vowel']) ||
        metadata['reviewed'] != false ||
        metadata['baseline_eligible'] != false ||
        draft['kind'] != 'human' ||
        draft['corpus_id'] != id) {
      throw const FormatException(
        'Reference identity/consent/integrity mismatch',
      );
    }
    final recordings = draft['recordings'] as List,
        sources = draft['sources'] as List;
    if (recordings.length != 1 ||
        sources.length != 1 ||
        recordings.single['id'] != id ||
        recordings.single['file'] != 'sample.wav' ||
        recordings.single['sha256'] != hash ||
        recordings.single['speaker_id'] != receipt['participant_id'] ||
        recordings.single['session_id'] != receipt['session_id'] ||
        recordings.single['source_id'] != sources.single['id'] ||
        sources.single['local_analysis_allowed'] != true ||
        sources.single['derived_export_allowed'] != true ||
        (recordings.single['intervals'] as List).isNotEmpty ||
        sources.single['evidence_file'] != 'consent.json' ||
        sources.single['evidence_sha256'] !=
            sha256.convert(bytes['consent.json']!).toString()) {
      throw const FormatException('Unsupported/changed reference draft');
    }
    final (rate, channels, frames) = wavInfo(bytes['sample.wav']!);
    final duration = frames / rate;
    if (rate != metadata['sample_rate'] ||
        channels != metadata['channels'] ||
        duration < 2.2 ||
        duration > 6 ||
        metadata['duration_seconds'] is! num ||
        (duration - (metadata['duration_seconds'] as num)).abs() > 1e-9) {
      throw const FormatException('Reference PCM metadata mismatch');
    }
    return ReferenceFiles('$directory/sample.wav', Map.unmodifiable(bytes));
  });
}
