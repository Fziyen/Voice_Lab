import 'dart:ui';
import 'pitch_trace.dart';

/// Builds the drawn pitch line.
///
/// Points are grouped into runs: a run breaks at explicit capture/clipping
/// boundaries and at unvoiced gaps longer than [PitchTrace.connectionGapUs]
/// (real pauses are shown as pauses, never bridged with invented pitch).
/// Each run is drawn with monotone cubic (Fritsch–Carlson) interpolation:
/// smooth through every sample, with no overshoot above or below neighbours.
/// A lone sample is drawn as a short dot (zero-length segment, round cap).
/// Analysis frames are 20 ms apart.
const frameHopUs = 20000;

/// How many frames apart drawn marks must be to sit at least [minGapPx]
/// apart when one frame spans [pxPerHop] pixels.
int frameStride(double pxPerHop, double minGapPx) =>
    pxPerHop <= 0 ? 1 : (minGapPx / pxPerHop).ceil().clamp(1, 1000);

/// Whether the frame at [timestampUs] is one of the drawn ones. Chosen by
/// time, not by screen position, so the same moments keep their marks as a
/// graph scrolls (choosing by position made dots and spectrogram columns
/// hop around).
bool isStrideFrame(int timestampUs, int stride) =>
    (timestampUs ~/ frameHopUs) % stride == 0;

/// Which trace points get a dot: every frame if there's room, otherwise
/// every Nth frame by time.
Iterable<PitchTracePoint> pitchDotPoints(
  List<PitchTracePoint> points, {
  required double pxPerHop,
  required double minGapPx,
}) sync* {
  final stride = frameStride(pxPerHop, minGapPx);
  for (final p in points) {
    if (p.hz != null && isStrideFrame(p.timestampUs, stride)) yield p;
  }
}

Path pitchTracePath(
  List<PitchTracePoint> points,
  double Function(int) x,
  double Function(double) y,
) {
  final path = Path();
  final run = <Offset>[];
  PitchTracePoint? previous;
  void flush() {
    _drawRun(path, run);
    run.clear();
  }

  for (final point in points) {
    if (point.breakBefore) {
      flush();
      previous = null;
    }
    if (point.hz == null) continue;
    if (previous != null &&
        (point.timestampUs <= previous.timestampUs ||
            point.timestampUs - previous.timestampUs >
                PitchTrace.connectionGapUs)) {
      flush();
    }
    run.add(Offset(x(point.timestampUs), y(point.hz!)));
    previous = point;
  }
  flush();
  return path;
}

void _drawRun(Path path, List<Offset> p) {
  if (p.isEmpty) return;
  path.moveTo(p.first.dx, p.first.dy);
  if (p.length == 1) {
    path.lineTo(p.first.dx + .01, p.first.dy);
    return;
  }
  if (p.length == 2) {
    path.lineTo(p[1].dx, p[1].dy);
    return;
  }
  final n = p.length;
  final h = List<double>.generate(n - 1, (i) => p[i + 1].dx - p[i].dx);
  final d = List<double>.generate(
    n - 1,
    (i) => h[i] == 0 ? 0 : (p[i + 1].dy - p[i].dy) / h[i],
  );
  final m = List<double>.filled(n, 0);
  m[0] = d[0];
  m[n - 1] = d[n - 2];
  for (var i = 1; i < n - 1; i++) {
    if (d[i - 1] * d[i] <= 0) {
      m[i] = 0;
    } else {
      // Weighted harmonic mean (Fritsch–Butland) keeps the curve monotone.
      final w1 = 2 * h[i] + h[i - 1], w2 = h[i] + 2 * h[i - 1];
      m[i] = (w1 + w2) / (w1 / d[i - 1] + w2 / d[i]);
    }
  }
  for (var i = 0; i < n - 1; i++) {
    final dx = h[i] / 3;
    path.cubicTo(
      p[i].dx + dx,
      p[i].dy + m[i] * dx,
      p[i + 1].dx - dx,
      p[i + 1].dy - m[i + 1] * dx,
      p[i + 1].dx,
      p[i + 1].dy,
    );
  }
}
