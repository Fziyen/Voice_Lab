import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:voice_io/io.dart';
import 'package:voice_vault/voice_vault.dart' show isSealedFile;

import '../security/playback_files.dart';
import '../security/recording_vault.dart';
import '../security/sealed_storage.dart';
import 'playable_source.dart';
import 'screen_awake.dart';

abstract interface class LocalPlaybackService {
  Stream<void> get completed;
  Future<void> play(String absolutePath);
  Future<void> stop();
  Future<void> dispose();
}

/// Plays saved local WAVs. Sealed ones play from a temporary decrypted copy,
/// deleted on stop or dispose.
class AudioplayersLocalPlayback implements LocalPlaybackService {
  AudioPlayer? _player;
  StreamSubscription<PlayerState>? _awake;
  AudioPlayer get _audio => _player ??= _create();
  AudioPlayer _create() {
    final p = AudioPlayer();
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
    await _audio.play(playableSource(path), volume: .6);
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
