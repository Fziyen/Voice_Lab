import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';
import 'package:voice_io/io.dart';
import 'package:voice_io/isolate.dart';

import '../../core/audio/playable_source.dart';
import 'melody_exercises.dart';

/// The line of [exercise] from [startHz] as a soft tone (fundamental plus
/// gentle 2nd and 3rd harmonics), silent in the rests, as 16-bit mono PCM
/// WAV bytes. The phase runs on through slides and steps, so they don't
/// click; phrase edges fade over 30 ms.
Uint8List synthesizeMelodyWav(
  MelodyExercise exercise,
  double startHz, {
  int rate = 22050,
  double amplitude = .35,
}) {
  if (!startHz.isFinite || startHz <= 0) {
    throw ArgumentError.value(startHz, 'startHz');
  }
  final n = (rate * exercise.seconds).round();
  final fade = rate * .03;
  final bytes = Uint8List(44 + n * 2);
  final d = ByteData.sublistView(bytes);
  void tag(int o, String s) => bytes.setRange(o, o + s.length, s.codeUnits);
  tag(0, 'RIFF');
  d.setUint32(4, 36 + n * 2, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  d.setUint32(16, 16, Endian.little);
  d.setUint16(20, 1, Endian.little);
  d.setUint16(22, 1, Endian.little);
  d.setUint32(24, rate, Endian.little);
  d.setUint32(28, rate * 2, Endian.little);
  d.setUint16(32, 2, Endian.little);
  d.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  d.setUint32(40, n * 2, Endian.little);
  final starts = exercise.starts;
  var phase = 0.0;
  for (var i = 0; i < n; i++) {
    final t = i / rate;
    final semitones = exercise.semitonesAt(t);
    var v = 0.0;
    if (semitones != null) {
      final hz = startHz * math.pow(2, semitones / 12);
      phase += 2 * math.pi * hz / rate;
      v =
          (math.sin(phase) +
              .35 * math.sin(2 * phase) +
              .12 * math.sin(3 * phase)) /
          1.47;
      // Fade in and out at the edges of the phrase this sample is in.
      for (var p = 0; p < starts.length; p++) {
        final local = (t - starts[p]) * rate;
        final end = exercise.phrases[p].seconds * rate;
        if (local < 0 || local > end) continue;
        final edge = math.min(local, end - local);
        if (edge < fade) v *= .5 - .5 * math.cos(math.pi * edge / fade);
        break;
      }
    } else {
      phase = 0;
    }
    d.setInt16(
      44 + i * 2,
      (v * amplitude * 32767).round().clamp(-32768, 32767),
      Endian.little,
    );
  }
  return bytes;
}

/// Plays an exercise's line. It's generated, never recorded, so the
/// temporary WAV holds no user audio.
abstract interface class MelodyPlayer {
  Stream<void> get completed;
  Future<void> play(MelodyExercise exercise, double startHz);
  Future<void> stop();
  Future<void> dispose();
}

class AudioplayersMelodyPlayer implements MelodyPlayer {
  AudioPlayer? _player;
  AudioPlayer get _audio => _player ??= AudioPlayer();
  final _files = <String>{};

  @override
  Stream<void> get completed => _audio.onPlayerComplete;

  @override
  Future<void> play(MelodyExercise exercise, double startHz) async {
    final dir = await getTemporaryDirectory();
    final file = File(
      '${dir.path}/voice_lab_melody_${exercise.id}_${(startHz * 100).round()}.wav',
    );
    if (!file.existsSync()) {
      final wav = await Isolate.run(
        () => synthesizeMelodyWav(exercise, startHz),
      );
      await file.writeAsBytes(wav, flush: true);
    }
    _files.add(file.path);
    await _audio.stop();
    await _audio.setReleaseMode(ReleaseMode.release);
    await _audio.play(playableSource(file.path), volume: .7);
  }

  @override
  Future<void> stop() async => _player?.stop();

  @override
  Future<void> dispose() async {
    await _player?.dispose();
    _player = null;
    for (final path in _files) {
      try {
        await File(path).delete();
      } catch (_) {}
    }
    _files.clear();
  }
}
