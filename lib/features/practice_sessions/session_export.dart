import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import '../../core/security/recording_vault.dart';
import '../../core/security/sealed_storage.dart';
import 'session_models.dart';
import 'streaming_session_writer.dart' show waveHeader;

/// Writes export bytes to a user-chosen destination. Nothing is uploaded.
abstract interface class SessionExportService {
  Future<bool> saveZip(String suggestedName, Uint8List bytes);
}

class PickerSessionExport implements SessionExportService {
  @override
  Future<bool> saveZip(String suggestedName, Uint8List bytes) async =>
      await FilePicker.saveFile(
        fileName: suggestedName,
        bytes: bytes,
        mimeType: 'application/zip',
        dialogTitle: 'Export practice session',
      ) !=
      null;
}

String exportFileName(PracticeSession s) {
  final safe = s.name
      .replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '')
      .trim()
      .replaceAll(RegExp(r'\s+'), '-');
  final d = s.created.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  final stamp =
      '${d.year}${two(d.month)}${two(d.day)}-${two(d.hour)}${two(d.minute)}';
  return '${safe.isEmpty ? 'practice-session' : safe}-$stamp.zip';
}

/// Builds a zip with one merged `recording.wav`, `session.json` (name, notes,
/// time, engine, stored summary) and a short README. Segment files are read
/// (and decrypted) from [directory]; each segment's declared frame count
/// bounds what is read. The export itself is not encrypted: the user chose
/// to take a copy out of the app.
Future<Uint8List> buildSessionExport(
  PracticeSession session,
  String directory, {
  VaultKey? key,
}) {
  final json = jsonEncode({
    'export_version': 1,
    'name': session.name,
    'notes': session.notes,
    'created': session.created.toUtc().toIso8601String(),
    'duration_seconds': session.durationUs / 1e6,
    'sample_rate': session.rate,
    'channels': session.channels,
    'analysis_engine': session.engine,
    'pitch_categories_hz': {
      'lower': session.categories.lower,
      'upper': session.categories.upper,
    },
    'summary': session.summary,
  });
  final segments = [for (final s in session.segments) (s.file, s.frames)];
  final rate = session.rate, channels = session.channels;
  final keyBytes = Uint8List.fromList((key ?? RecordingVault.key).bytes);
  return Isolate.run(() {
    // Stored audio is decrypted only here, into the export the user asked for.
    final pcm = BytesBuilder(copy: false);
    for (final (file, frames) in segments) {
      final audio = SegmentAudio.open(
        '$directory/$file',
        VaultKey(keyBytes),
        channels: channels,
      );
      try {
        pcm.add(audio.readPcm(0, frames));
      } finally {
        audio.close();
      }
    }
    final audio = pcm.takeBytes();
    final wav = BytesBuilder(copy: false)
      ..add(waveHeader(rate, channels, audio.length))
      ..add(audio);
    final wavBytes = wav.takeBytes();
    final readme = utf8.encode(
      'Voice Lab practice session export.\n\n'
      'recording.wav  16-bit PCM audio of the full session.\n'
      'session.json   name, notes, time and the stored on-device summary.\n\n'
      'Pitch and resonance statistics describe this recording only.\n'
      'This file contains your voice: share it with care.\n',
    );
    final archive = Archive()
      ..addFile(ArchiveFile('recording.wav', wavBytes.length, wavBytes))
      ..addFile(
        ArchiveFile(
          'session.json',
          utf8.encode(json).length,
          utf8.encode(json),
        ),
      )
      ..addFile(ArchiveFile('README.txt', readme.length, readme));
    return Uint8List.fromList(ZipEncoder().encodeBytes(archive));
  });
}
