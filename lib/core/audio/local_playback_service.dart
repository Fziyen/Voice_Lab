import 'dart:io';
import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import '../security/playback_files.dart';
import '../security/recording_vault.dart';
import '../security/sealed_storage.dart';
import 'package:voice_vault/voice_vault.dart' show isSealedFile;
import 'screen_awake.dart';

abstract interface class LocalPlaybackService {
  Stream<void> get completed;
  Future<void> play(String absolutePath);
  Future<void> stop();
  Future<void> dispose();
}

/// Saved local WAVs only. No URL/asset source. A sealed (encrypted) WAV is
/// played from a temporary decrypted copy that is deleted on stop/dispose.
class AudioplayersLocalPlayback implements LocalPlaybackService {
  AudioPlayer? _player;
  StreamSubscription<PlayerState>? _awake;
  AudioPlayer get _audio => _player ??= _create();
  AudioPlayer _create() {
    final p = AudioPlayer();
    // Listening to a recording keeps the screen on while it plays.
    _awake = ScreenAwake.whilePlaying(p);
    return p;
  }

  @override
  Stream<void> get completed => _audio.onPlayerComplete;
  @override
  Future<void> play(String absolutePath) async {
    if (!File(absolutePath).isAbsolute) {
      throw ArgumentError('Expected a local absolute path');
    }
    var path = absolutePath;
    if (isSealedFile(absolutePath)) {
      await _copies.release();
      path = await _copies.bytes(
        await readStoredBytes(absolutePath, RecordingVault.key),
      );
    }
    await _audio.setReleaseMode(ReleaseMode.release);
    await _audio.play(DeviceFileSource(path), volume: .6);
  }

  final _copies = PlaybackFiles();

  @override
  Future<void> stop() async {
    await _player?.stop();
    await _copies.release();
  }

  @override
  Future<void> dispose() async {
    await _awake?.cancel();
    _awake = null;
    if (_player != null) ScreenAwake.release(_player!);
    await _player?.dispose();
    _player = null;
    await _copies.release();
  }
}
