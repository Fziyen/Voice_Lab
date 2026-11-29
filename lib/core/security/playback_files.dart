import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'package:voice_vault/voice_vault.dart';
import '../../features/practice_sessions/streaming_session_writer.dart'
    show waveHeader;
import 'recording_vault.dart';
import 'sealed_storage.dart';

/// Temporary decrypted copies for the OS audio player, which can only play
/// files. They live in the app's private cache, exist only while something
/// is being listened to, are deleted when released, and the whole folder is
/// cleared at every launch.
class PlaybackFiles {
  PlaybackFiles({VaultKey? key, Future<Directory> Function()? directory})
    : _key = key,
      _directory = directory ?? defaultDirectory;
  final VaultKey? _key;
  final Future<Directory> Function() _directory;
  final _made = <String>{};

  static Future<Directory> defaultDirectory() async {
    Directory base;
    try {
      base = await getTemporaryDirectory();
    } catch (_) {
      base = Directory.systemTemp; // No platform plugin (tests, tools).
    }
    return Directory('${base.path}/voice_lab_playback');
  }

  /// Deletes every leftover temporary copy (call at launch).
  static Future<void> sweep([Future<Directory> Function()? directory]) async {
    final dir = await (directory ?? defaultDirectory)();
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  Future<String> _newPath() async {
    final dir = await _directory();
    await dir.create(recursive: true);
    final random = Random.secure();
    final name = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final path = '${dir.path}/$name.wav';
    _made.add(path);
    return path;
  }

  /// A playable WAV for a stored segment: the legacy plain file itself, or a
  /// temporary decrypted copy of a sealed one.
  Future<String> segment(
    String storedPath, {
    required int rate,
    required int channels,
  }) async {
    if (!isSealedFile(storedPath)) return storedPath;
    final out = await _newPath();
    final keyBytes = Uint8List.fromList((_key ?? RecordingVault.key).bytes);
    await Isolate.run(() {
      final audio = SegmentAudio.open(
        storedPath,
        VaultKey(keyBytes),
        channels: channels,
      );
      final file = File(out).openSync(mode: FileMode.write);
      try {
        file.writeFromSync(
          waveHeader(rate, channels, audio.frameCount * channels * 2),
        );
        const step = 1 << 18;
        for (var frame = 0; frame < audio.frameCount; frame += step) {
          file.writeFromSync(audio.readPcm(frame, step));
        }
        file.flushSync();
      } finally {
        file.closeSync();
        audio.close();
      }
    });
    return out;
  }

  /// A playable file for audio already decrypted in memory.
  Future<String> bytes(Uint8List wav) async {
    final out = await _newPath();
    await File(out).writeAsBytes(wav, flush: true);
    return out;
  }

  /// Deletes the copies made so far, except [keep].
  Future<void> release({String? keep}) async {
    for (final path in _made.toList()) {
      if (path == keep) continue;
      _made.remove(path);
      try {
        await File(path).delete();
      } on FileSystemException {
        // Already gone.
      }
    }
  }
}
