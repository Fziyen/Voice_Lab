// Explicit synthetic developer benchmark. No microphone or user audio.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/features/practice_sessions/session_analysis.dart';
import 'package:voice_trainer/features/practice_sessions/session_models.dart';
import 'package:voice_trainer/features/practice_sessions/streaming_session_writer.dart';

void main() {
  test(
    'stream and reanalyse ten synthetic minutes with bounded working windows',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'voice-practice-stress-',
      );
      final watch = Stopwatch()..start();
      final writer = StreamingSessionWriter(
        root,
        48000,
        1,
        segmentBytes: 4 * 1024 * 1024,
      );
      final pcm = Uint8List(9600), d = ByteData.sublistView(pcm);
      for (var i = 0; i < 4800; i++) {
        d.setInt16(
          i * 2,
          (32768 *
                  [
                    for (var k = 1; k <= 7; k++)
                      .15 / k * math.sin(2 * math.pi * k * 180 * i / 48000),
                  ].reduce((a, b) => a + b))
              .round(),
          Endian.little,
        );
      }
      var maxQueued = 0;
      try {
        for (var i = 0; i < 6000; i++) {
          writer.add(pcm);
          maxQueued = math.max(maxQueued, writer.pendingBytes);
          if (i % 10 == 9) await writer.drain();
        }
        await writer.close();
        final writeMs = watch.elapsedMicroseconds / 1000;
        expect(writer.failure, isNull);
        expect(writer.frames, 28800000);
        final s = PracticeSession(
          id: 'synthetic_stress',
          created: DateTime.utc(2026, 10, 11),
          rate: 48000,
          channels: 1,
          segments: writer.segments,
          categories: const PitchCategories(),
        );
        watch.reset();
        final analyzed = await analyzeSession(root.path, s);
        final analysisMs = watch.elapsedMicroseconds / 1000;
        final seeks = <double>[];
        var maxFrames = 0, maxWave = 0;
        for (final time in [0, 30000000, 300000000, 590000000, 600000000]) {
          watch.reset();
          final w = await readReplayWindow(root.path, time, s.durationUs, 3600);
          seeks.add(watch.elapsedMicroseconds / 1000);
          maxFrames = math.max(maxFrames, w.frames.length);
          maxWave = math.max(maxWave, w.waveform.length);
        }
        expect(maxFrames, lessThanOrEqualTo(500));
        expect(maxWave, lessThanOrEqualTo(400));
        expect(analyzed.summary!['mean_hz'], closeTo(180, 5));
        final output = File('build/m75-session-stress.json');
        await output.parent.create(recursive: true);
        await output.writeAsString(
          const JsonEncoder.withIndent('  ').convert({
            'synthetic_only': true,
            'scope':
                'unpaced synthetic ten-minute PCM; file IO + native isolate analysis; not real capture soak or UI FPS/RSS',
            'duration_seconds': 600,
            'audio_bytes': s.bytes,
            'segments': s.segments.length,
            'write_wall_ms': writeMs,
            'analysis_wall_ms': analysisMs,
            'max_pending_pcm_bytes': maxQueued,
            'peak_source_block_bytes': pcm.length,
            'acoustic_bytes': await File('${root.path}/acoustics.bin').length(),
            'waveform_bytes': await File('${root.path}/waveform.bin').length(),
            'seek_wall_ms': seeks,
            'max_decoded_graph_rows': maxFrames,
            'max_waveform_points': maxWave,
            'summary': analyzed.summary,
          }),
        );
      } finally {
        await writer.close();
        await root.delete(recursive: true);
      }
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
