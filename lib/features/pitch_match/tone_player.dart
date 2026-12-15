import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';
import 'package:voice_io/io.dart';

import '../../core/audio/playable_source.dart';
import 'pitch_match_logic.dart';

/// Plays synthesized reference tones. Tones are generated, never recorded,
/// so a temporary WAV contains no user audio.
abstract interface class TonePlayer {
  Stream<void> get completed;
  Future<void> play(double hz);
  Future<void> stop();
  Future<void> dispose();
}

class AudioplayersTonePlayer implements TonePlayer {
  AudioPlayer? _player;
  AudioPlayer get _audio => _player ??= AudioPlayer();
  final _cache = <int, String>{};
  @override
  Stream<void> get completed => _audio.onPlayerComplete;

  @override
  Future<void> play(double hz) async {
    final key = (hz * 100).round();
    var path = _cache[key];
    if (path == null || !File(path).existsSync()) {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/voice_lab_tone_$key.wav');
      await file.writeAsBytes(synthesizeToneWav(hz), flush: true);
      path = _cache[key] = file.path;
    }
    await _audio.stop();
    await _audio.setReleaseMode(ReleaseMode.release);
    await _audio.play(playableSource(path), volume: .7);
  }

  @override
  Future<void> stop() async => _player?.stop();

  @override
  Future<void> dispose() async {
    await _player?.dispose();
    _player = null;
    for (final path in _cache.values) {
      try {
        await File(path).delete();
      } catch (_) {}
    }
    _cache.clear();
  }
}
