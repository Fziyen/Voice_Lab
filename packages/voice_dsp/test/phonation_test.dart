import 'dart:math';
import 'dart:typed_data';
import 'package:test/test.dart';
import 'package:voice_dsp/voice_dsp.dart';

void main() {
  test('real FFI phonation is copied, timestamp aligned, reset and owned', () {
    final engine = NativeDsp(48000);
    expect(engine.phonation, isNull);
    AnalysisFrame? f;
    for (var start = 0; start < 48000; start += 480) {
      f =
          engine.process(
            Float32List.fromList(
              List.generate(
                480,
                (i) => [
                  for (var k = 1; k <= 7; k++)
                    .15 / k * sin(2 * pi * k * 200 * (start + i) / 48000),
                ].reduce((a, b) => a + b),
              ),
            ),
            (start + 480) * 1000000 ~/ 48000,
          ) ??
          f;
    }
    final p = f!.phonation!;
    expect(p.complete, isTrue);
    expect(p.timestampUs, f.timestampUs);
    expect(p.h1H2Db, closeTo(6.0206, .25));
    expect(p.tiltDbOctave, closeTo(-6.0206, .35));
    expect(p.cppDb, greaterThan(0));
    engine.reset();
    expect(engine.phonation, isNull);
    for (var start = 0; start < 48000; start += 480) {
      f =
          engine.process(Float32List(480), (start + 480) * 1000000 ~/ 48000) ??
          f;
    }
    expect(f!.phonation!.h1H2Db, isNull);
    expect(f.phonation!.tiltDbOctave, isNull);
    expect(f.phonation!.cppDb, isNull);
    expect(p.h1H2Db, closeTo(6.0206, .25));
    engine.dispose();
    engine.dispose();
    expect(() => engine.phonation, throwsStateError);
  });
}
