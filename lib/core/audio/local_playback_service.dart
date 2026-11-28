import 'dart:io';
import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'screen_awake.dart';

abstract interface class LocalPlaybackService {
  Stream<void> get completed;
  Future<void> play(String absolutePath);
  Future<void> stop();
  Future<void> dispose();
}

/// Saved local WAVs only. No URL/asset/bytes source, cache or temp WAV writer.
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
    await _audio.setReleaseMode(ReleaseMode.release);
    await _audio.play(DeviceFileSource(absolutePath), volume: .6);
  }

  @override
  Future<void> stop() async {
    await _player?.stop();
  }

  @override
  Future<void> dispose() async {
    await _awake?.cancel();
    _awake = null;
    if (_player != null) ScreenAwake.release(_player!);
    await _player?.dispose();
    _player = null;
  }
}
