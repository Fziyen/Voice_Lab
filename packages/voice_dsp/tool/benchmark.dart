import 'dart:math';
import 'dart:io';
import 'dart:typed_data';
import 'package:voice_dsp/voice_dsp.dart';

void main() {
  final dsp = NativeDsp(48000);
  final times = <double>[];
  for (var block = 0; block < 200; block++) {
    final pcm = Float32List.fromList(
      List.generate(
        2400,
        (i) => 0.3 * sin(2 * pi * 180 * (block * 2400 + i) / 48000),
      ),
    );
    final watch = Stopwatch()..start();
    dsp.process(pcm, (block + 1) * 50000);
    watch.stop();
    if (block > 10) times.add(watch.elapsedMicroseconds / 1000);
  }
  dsp.dispose();
  times.sort();
  stdout.writeln(
    'Synthetic 48k mono / 50ms batches; native FFI processing only.',
  );
  stdout.writeln(
    'n=${times.length}; median=${times[times.length ~/ 2].toStringAsFixed(3)}ms; p95=${times[(times.length * 0.95).floor()].toStringAsFixed(3)}ms',
  );
}
