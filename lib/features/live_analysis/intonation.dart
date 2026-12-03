import 'dart:math' as math;

import 'pitch_trace.dart';

/// How much pitch moves within speech, independent of how high it is.
///
/// Works on the cleaned pitch line ([PitchTrace]: octave errors and frame
/// jitter already removed), in semitones relative to the speaker's own median
/// over the measured stretch, so the same melody gives the same numbers at
/// any pitch level.
class IntonationStats {
  const IntonationStats({
    required this.rangeSemitones,
    required this.movement,
    required this.rises,
    required this.falls,
    required this.level,
    required this.phrases,
    required this.voicedSeconds,
  });

  /// Spread between the 10th and 90th percentile of pitch, in semitones.
  final double rangeSemitones;

  /// Semitones travelled per second of speech, on a 100 ms contour (so
  /// syllable-scale melody counts, frame jitter and vibrato don't).
  final double movement;

  /// Endings of phrases long enough to judge (at least 0.5 s).
  final int rises, falls, level;
  final int phrases;
  final double voicedSeconds;

  int get endings => rises + falls + level;

  Map<String, Object> toJson() => {
    'range_st': rangeSemitones,
    'movement_st_s': movement,
    'rises': rises,
    'falls': falls,
    'level': level,
    'phrases': phrases,
    'voiced_s': voicedSeconds,
  };

  /// Null for anything missing or implausible.
  static IntonationStats? fromJson(Object? value) {
    if (value is! Map) return null;
    final range = value['range_st'], movement = value['movement_st_s'];
    final voiced = value['voiced_s'];
    int? count(Object? v) => v is int && v >= 0 ? v : null;
    final rises = count(value['rises']), falls = count(value['falls']);
    final level = count(value['level']), phrases = count(value['phrases']);
    if (range is! num ||
        movement is! num ||
        voiced is! num ||
        !range.isFinite ||
        !movement.isFinite ||
        range < 0 ||
        movement < 0 ||
        rises == null ||
        falls == null ||
        level == null ||
        phrases == null) {
      return null;
    }
    return IntonationStats(
      rangeSemitones: range.toDouble(),
      movement: movement.toDouble(),
      rises: rises,
      falls: falls,
      level: level,
      phrases: phrases,
      voicedSeconds: voiced.toDouble(),
    );
  }
}

abstract final class Intonation {
  /// Voiced speech needed before anything is measured.
  static const minVoicedSeconds = 2.0;

  /// A pause longer than this ends a phrase.
  static const phraseGapUs = 250000;

  /// Contour resolution for [IntonationStats.movement].
  static const binUs = 100000;

  /// Phrases shorter than this have no judged ending; the ending is the
  /// pitch change over the last [endingUs].
  static const minEndingPhraseUs = 500000, endingUs = 300000;

  /// A change of at least this many semitones over the ending is a rise or
  /// fall; smaller is level.
  static const endingThreshold = 1.0;

  static double _semitones(double hz, double reference) =>
      12 * math.log(hz / reference) / math.ln2;

  static double _percentile(List<double> sorted, double p) {
    final at = p * (sorted.length - 1);
    final lo = at.floor(), hi = at.ceil();
    return sorted[lo] + (sorted[hi] - sorted[lo]) * (at - lo);
  }

  /// Measures [points] (any order-preserving stretch of a cleaned pitch
  /// line), or null with under [minVoicedSeconds] of voice.
  static IntonationStats? measure(Iterable<PitchTracePoint> points) {
    // Split into phrases of voiced points.
    final phrases = <List<(int, double)>>[];
    List<(int, double)>? current;
    int? lastVoicedUs;
    for (final p in points) {
      final hz = p.hz;
      if (p.breakBefore) current = null;
      if (hz == null || !hz.isFinite || hz <= 0) continue;
      if (current == null ||
          lastVoicedUs == null ||
          p.timestampUs - lastVoicedUs > phraseGapUs) {
        current = <(int, double)>[];
        phrases.add(current);
      }
      current.add((p.timestampUs, hz));
      lastVoicedUs = p.timestampUs;
    }
    if (phrases.isEmpty) return null;

    // Frame spacing (20 ms for the engine), for voiced time.
    final gaps = <int>[
      for (final ph in phrases)
        for (var i = 1; i < ph.length; i++) ph[i].$1 - ph[i - 1].$1,
    ]..sort();
    final frameUs = gaps.isEmpty ? 20000 : gaps[gaps.length ~/ 2];
    var voicedUs = 0;
    for (final ph in phrases) {
      voicedUs += ph.last.$1 - ph.first.$1 + frameUs;
    }
    if (voicedUs < minVoicedSeconds * 1e6) return null;

    final allHz = [
      for (final ph in phrases)
        for (final p in ph) p.$2,
    ]..sort();
    final reference = allHz[allHz.length ~/ 2];
    final st = [for (final hz in allHz) _semitones(hz, reference)];
    final range = _percentile(st, .9) - _percentile(st, .1);

    var travelled = 0.0, spanUs = 0;
    var rises = 0, falls = 0, level = 0;
    for (final ph in phrases) {
      // 100 ms contour: mean semitones per bin from the phrase start.
      final start = ph.first.$1;
      final sums = <int, double>{}, counts = <int, int>{};
      for (final (t, hz) in ph) {
        final bin = (t - start) ~/ binUs;
        sums[bin] = (sums[bin] ?? 0) + _semitones(hz, reference);
        counts[bin] = (counts[bin] ?? 0) + 1;
      }
      final bins = sums.keys.toList()..sort();
      for (var i = 1; i < bins.length; i++) {
        if (bins[i] != bins[i - 1] + 1) continue; // no movement across holes
        final a = sums[bins[i - 1]]! / counts[bins[i - 1]]!;
        final b = sums[bins[i]]! / counts[bins[i]]!;
        travelled += (b - a).abs();
        spanUs += binUs;
      }
      // Ending: least-squares slope over the last 300 ms.
      if (ph.last.$1 - start >= minEndingPhraseUs) {
        final from = ph.last.$1 - endingUs;
        final tail = [
          for (final p in ph)
            if (p.$1 >= from) p,
        ];
        if (tail.length >= 3) {
          var sx = 0.0, sy = 0.0, sxx = 0.0, sxy = 0.0;
          for (final (t, hz) in tail) {
            final x = (t - from) / 1e6, y = _semitones(hz, reference);
            sx += x;
            sy += y;
            sxx += x * x;
            sxy += x * y;
          }
          final n = tail.length, den = n * sxx - sx * sx;
          if (den > 1e-12) {
            final change = (n * sxy - sx * sy) / den * endingUs / 1e6;
            if (change >= endingThreshold) {
              rises++;
            } else if (change <= -endingThreshold) {
              falls++;
            } else {
              level++;
            }
          }
        }
      }
    }
    return IntonationStats(
      rangeSemitones: range,
      movement: spanUs == 0 ? 0 : travelled / (spanUs / 1e6),
      rises: rises,
      falls: falls,
      level: level,
      phrases: phrases.length,
      voicedSeconds: voicedUs / 1e6,
    );
  }

  /// Measures raw native frames (timestamp µs, pitch Hz or null) by first
  /// cleaning them like the drawn pitch line.
  static IntonationStats? measureFrames(Iterable<(int, double?)> frames) =>
      measure(
        PitchTrace.filterAll([
          for (final (t, hz) in frames) PitchTracePoint(t, hz),
        ]),
      );
}
