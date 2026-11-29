import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/features/live_analysis/pitch_trace.dart';
import 'package:voice_trainer/features/live_analysis/pitch_trace_path.dart';

/// Native frames arrive every 20 ms.
const hop = 20000;

PitchTrace voiced(double hz, int count, {PitchTrace? into, int start = 0}) {
  final trace = into ?? PitchTrace();
  for (var i = 0; i < count; i++) {
    trace.add(start + i * hop, hz);
  }
  return trace;
}

int segments(List<PitchTracePoint> points) =>
    pitchTracePath(points, (t) => t / 1000, (hz) => hz).computeMetrics().length;

void main() {
  test('a segment starts once two frames agree, never on one onset frame', () {
    final trace = PitchTrace()..add(0, 180);
    expect(trace.points.last.hz, isNull);
    trace.add(hop, 181);
    expect(trace.points.last.hz, closeTo(180.5, 1));
    // A lone unstable onset frame followed by a different pitch is withheld.
    final unstable = PitchTrace()
      ..add(0, 300)
      ..add(hop, 180);
    expect(unstable.points.every((p) => p.hz == null), isTrue);
    unstable.add(2 * hop, 180);
    expect(unstable.points.last.hz, closeTo(180, 1e-9));
  });

  test('steady pitch is exact and alternating jitter is reduced', () {
    final steady = voiced(180, 60);
    expect(steady.points.last.hz, closeTo(180, 1e-9));
    final jitter = PitchTrace();
    var raw = 0.0, filtered = 0.0;
    for (var i = 0; i < 100; i++) {
      final hz = i.isEven ? 175.0 : 185.0;
      jitter.add(i * hop, hz);
      if (i >= 10) {
        raw += math.pow(hz - 180, 2);
        filtered += math.pow(jitter.points.last.hz! - 180, 2);
      }
    }
    expect(filtered, lessThan(raw * .5));
  });

  test('isolated octave spikes are never drawn or folded', () {
    final trace = voiced(180, 10);
    trace.add(10 * hop, 360);
    trace.add(11 * hop, 362);
    expect(trace.points[10].hz, isNull);
    expect(trace.points[11].hz, isNull);
    trace.add(12 * hop, 181);
    expect(trace.points.last.hz, closeTo(180, 2));
    expect(
      trace.points.where((p) => p.hz != null).every((p) => p.hz! < 190),
      isTrue,
    );
  });

  test('sustained large changes reacquire at the real new pitch', () {
    final trace = voiced(180, 5);
    trace.add(5 * hop, 360);
    trace.add(6 * hop, 359);
    trace.add(7 * hop, 361);
    expect(trace.points[5].hz, isNull);
    expect(trace.points[6].hz, isNull);
    expect(trace.points.last.hz, closeTo(360, 2));
  });

  test('different large candidates cannot confirm one another', () {
    final trace = voiced(180, 5);
    trace.add(5 * hop, 360);
    trace.add(6 * hop, 100);
    trace.add(7 * hop, 355);
    expect(trace.points.skip(5).every((p) => p.hz == null), isTrue);
    trace.add(8 * hop, 180);
    expect(trace.points.last.hz, closeTo(180, 1));
  });

  test('real modest changes are followed within ~100 ms, no overshoot', () {
    final trace = voiced(180, 10);
    voiced(225, 10, into: trace, start: 10 * hop);
    final transition = trace.points.skip(10).map((p) => p.hz!).toList();
    expect(transition[5], greaterThan(222)); // <3 Hz error after 100 ms.
    for (var i = 1; i < transition.length; i++) {
      expect(transition[i], greaterThanOrEqualTo(transition[i - 1] - 1e-9));
      expect(transition[i], lessThanOrEqualTo(225 + 1e-9));
    }
  });

  test('silence and invalid pitch reset without stale values', () {
    for (final unavailable in [null, double.nan, double.infinity, 0.0, 601.0]) {
      final trace = voiced(180, 5);
      trace.add(5 * hop, unavailable);
      expect(trace.points.last.hz, isNull);
      trace.add(6 * hop, 240);
      trace.add(7 * hop, 240);
      expect(trace.points.last.hz, closeTo(240, 1e-9));
    }
    final trace = voiced(180, 3)..reset();
    expect(trace.points, isEmpty);
  });

  test('duplicate/backward timestamps and bounded history', () {
    final trace = PitchTrace()
      ..add(100000, 180)
      ..add(100000, 360);
    expect(trace.points.length, 1);
    trace.add(50000, 240);
    expect(trace.points.length, 1);
    for (var i = 0; i < 2000; i++) {
      trace.add(100000 + i * hop, 240);
    }
    expect(trace.points.length, lessThanOrEqualTo(450));
    expect(
      trace.points.last.timestampUs - trace.points.first.timestampUs,
      lessThanOrEqualTo(8000000),
    );
    expect(() => trace.points.clear(), throwsUnsupportedError);
  });

  test('replay filtering matches live filtering', () {
    final raw = [
      for (var i = 0; i < 50; i++)
        PitchTracePoint(i * hop, i == 20 ? 400 : 180 + i.toDouble()),
    ];
    final live = PitchTrace();
    for (final p in raw) {
      live.add(p.timestampUs, p.hz);
    }
    expect(
      PitchTrace.filterAll(raw).map((p) => p.hz),
      live.points.map((p) => p.hz),
    );
  });

  test('curve is monotone between samples: no overshoot, x increasing', () {
    final path = pitchTracePath(
      [
        const PitchTracePoint(0, 180),
        const PitchTracePoint(20000, 210),
        const PitchTracePoint(40000, 190),
        const PitchTracePoint(60000, 191),
        const PitchTracePoint(80000, 240),
      ],
      (time) => time / 1000,
      (hz) => hz,
    );
    final metric = path.computeMetrics().single;
    var lastX = -1.0;
    for (var i = 0; i <= 400; i++) {
      final at = metric.getTangentForOffset(metric.length * i / 400)!.position;
      expect(at.dx, greaterThanOrEqualTo(lastX - 1e-6));
      expect(at.dy, inInclusiveRange(180 - 1e-6, 240 + 1e-6));
      // Within each sample interval the curve stays between its endpoints.
      if (at.dx > 20 && at.dx < 40) {
        expect(at.dy, inInclusiveRange(190 - 1e-6, 210 + 1e-6));
      }
      lastX = at.dx;
    }
  });

  test('short consonant gaps are bridged, real pauses break the line', () {
    expect(
      segments([
        const PitchTracePoint(0, 180),
        const PitchTracePoint(20000, 181),
        const PitchTracePoint(40000, null),
        const PitchTracePoint(60000, null),
        const PitchTracePoint(160000, 185), // 140 ms gap: bridged.
        const PitchTracePoint(180000, 186),
      ]),
      1,
    );
    // A quick breath or a comma (here 380 ms) keeps the line going.
    expect(
      segments([
        const PitchTracePoint(0, 180),
        const PitchTracePoint(20000, 181),
        const PitchTracePoint(400000, 185),
        const PitchTracePoint(420000, 186),
      ]),
      1,
    );
    // Half a second still keeps it going.
    expect(
      segments([
        const PitchTracePoint(0, 180),
        const PitchTracePoint(20000, 181),
        const PitchTracePoint(560000, 185),
        const PitchTracePoint(580000, 186),
      ]),
      1,
    );
    // A real pause (900 ms, like the end of a sentence) starts a new segment.
    expect(
      segments([
        const PitchTracePoint(0, 180),
        const PitchTracePoint(20000, 181),
        const PitchTracePoint(920000, 185),
        const PitchTracePoint(940000, 186),
      ]),
      2,
    );
  });

  test('dots stay on the same moments however the graph scrolls', () {
    // Speech, a pause, then speech again, sampled every 20 ms.
    final trace = [
      for (var i = 0; i < 300; i++)
        PitchTracePoint(
          107950 + i * 20000,
          i >= 120 && i < 140 ? null : 180 + 10 * (i % 7),
        ),
    ];
    Set<int> dotsVisibleFrom(int first) => {
      for (final p in pitchDotPoints(
        trace.sublist(first),
        pxPerHop: 1.2,
        minGapPx: 6.3,
      ))
        p.timestampUs,
    };
    final a = dotsVisibleFrom(0),
        b = dotsVisibleFrom(37),
        c = dotsVisibleFrom(141);
    // Moments still on screen keep exactly the same dots as it scrolls.
    expect(a.where((t) => t >= trace[37].timestampUs).toSet(), b);
    expect(a.where((t) => t >= trace[141].timestampUs).toSet(), c);
    // Thinned to every 6th frame (6.3 px / 1.2 px), evenly.
    final sorted = a.toList()..sort();
    expect(sorted[1] - sorted[0], 6 * 20000);
    // Every frame gets a dot when there's room.
    expect(
      pitchDotPoints(trace, pxPerHop: 8, minGapPx: 6.3).length,
      trace.where((p) => p.hz != null).length,
    );
  });

  test('clipping is a hard boundary and lone samples still draw', () {
    expect(
      segments([
        const PitchTracePoint(0, 180),
        const PitchTracePoint(20000, 181),
        const PitchTracePoint(40000, 182, breakBefore: true),
        const PitchTracePoint(60000, 183),
      ]),
      2,
    );
    expect(segments([const PitchTracePoint(0, 180)]), 1);
  });

  test('spectrogram columns use the same scroll-proof selection', () {
    // 8 s across 320 px: one frame is 0.8 px, so every 3rd frame (2 px).
    const pxPerHop = 20000 / 8000000 * 320;
    final stride = frameStride(pxPerHop, 2);
    expect(stride, 3);
    final times = [for (var i = 0; i < 400; i++) 107950 + i * 20000];
    Set<int> columns(int first) => {
      for (final t in times.skip(first))
        if (isStrideFrame(t, stride)) t,
    };
    final all = columns(0);
    for (final shift in [1, 2, 17, 150]) {
      expect(
        all.where((t) => t >= times[shift]).toSet(),
        columns(shift),
        reason: 'scrolled by $shift frames',
      );
    }
  });
}
