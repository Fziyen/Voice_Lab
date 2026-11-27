import 'dart:io';
import 'package:audioplayers/audioplayers.dart';

abstract interface class LocalPlaybackService {
  Stream<void> get completed;
  Future<void> play(String absolutePath);
  Future<void> stop();
  Future<void> dispose();
}

/// Saved local WAVs only. No URL/asset/bytes source, cache or temp WAV writer.
class AudioplayersLocalPlayback implements LocalPlaybackService {
  AudioPlayer? _player;
  AudioPlayer get _audio => _player ??= AudioPlayer();
  @override
  Stream<void> get completed => _audio.onPlayerComplete;
  @override
  Future<void> play(String absolutePath) async {
    if (!File(absolutePath).isAbsolute) {
      throw ArgumentError('Expected a local absolute path');
    }
    await _audio.setReleaseMode(ReleaseMode.release);
    await _audio.play(DeviceFileSource(absolutePath), volume: .6);
  }

  @override
  Future<void> stop() async {
    await _player?.stop();
  }

  @override
  Future<void> dispose() async {
    await _player?.dispose();
    _player = null;
  }
}
