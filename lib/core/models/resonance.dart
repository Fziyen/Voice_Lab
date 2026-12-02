import 'dart:math' as math;

/// How bright or dark a voice's resonance is, from F1–F3, compared fairly
/// across vowels.
///
/// Each measurement is matched to one of twelve vowel templates (Hillenbrand
/// et al. 1995) and scored as the weighted log-mean shift of the formants
/// from it: higher is brighter. It describes sound, not gender. A reading
/// combines several seconds of frames (see docs/FORMANT_VALIDATION.md):
///
/// - F1 counts half as much as F2 and F3. It is the formant most tangled up
///   with pitch (it sits among the lowest harmonics), so this keeps raising
///   or lowering pitch from moving the meter.
/// - Frames that fit no vowel (transitions, consonant edges, a missed
///   formant) are left out instead of being forced onto the nearest vowel.
/// - When two vowels fit about equally well at very different vocal-tract
///   scales, the more typical scale wins, and a second pass re-chooses each
///   frame's vowel near the window's first estimate, so one consistent scale
///   is found. This only picks the vowel; the shift itself is always the
///   measured difference.
abstract final class Resonance {
  /// Average adult (men and women) F1/F2/F3 in Hz per vowel, Hillenbrand et
  /// al. (1995) steady-state measurements, geometric mean.
  static const templates = <String, List<double>>{
    'had': [631, 2125, 2777],
    'hod': [834, 1411, 2679],
    'hawed': [727, 1100, 2666],
    'head': [654, 1928, 2774],
    'hayed': [503, 2300, 2861],
    'heard': [498, 1480, 1813],
    'hid': [456, 2197, 2868],
    'heed': [387, 2536, 3178],
    'hoed': [523, 967, 2638],
    'hood': [493, 1170, 2627],
    'hud': [688, 1293, 2720],
    "who'd": [417, 1038, 2541],
  };

  static final List<List<double>> _logTemplates = [
    for (final t in templates.values) [for (final f in t) math.log(f)],
  ];

  /// Weights of F1, F2, F3 in the vowel match and the shift (sum 1).
  static const weights = [0.2, 0.4, 0.4];

  /// Frames whose best vowel fit is worse than this (weighted RMS, log units)
  /// fit no vowel and are left out.
  static const maxMisfit = 0.10;

  /// Spread of a frame's fit to its vowel, log units: how much a worse fit
  /// counts against a more plausible scale when choosing the vowel.
  static const fitSpread = 0.045;

  /// Plausible scales when choosing a vowel: first around the adult average,
  /// then around the window's own first estimate.
  static const populationSpread = 0.2, windowSpread = 0.1;

  /// Median readings of adult men and women (American English) with this
  /// app's analysis, one reading per speaker over all their words. Shown as
  /// reference marks only.
  static const typicalMasculine = -0.081, typicalFeminine = 0.059;

  /// Meter ends, log units (about −18% to +28% formant shift).
  static const darkest = -0.20, brightest = 0.25;

  /// Minimum number of formant frames before a reading is shown.
  static const minFrames = 8;

  /// Per-template weighted shift and misfit of one frame, or null for
  /// anything that isn't an ordered, plausible triple or fits no vowel.
  static ({List<double> shift, List<double> misfit})? _fit(
    List<double>? formants,
  ) {
    if (formants == null || formants.length != 3) return null;
    final f1 = formants[0], f2 = formants[1], f3 = formants[2];
    if (!(f1 > 100 && f1 < f2 && f2 < f3 && f3 < 5000)) return null;
    final logs = [math.log(f1), math.log(f2), math.log(f3)];
    final shift = List<double>.filled(_logTemplates.length, 0);
    final misfit = List<double>.filled(_logTemplates.length, 0);
    var best = double.infinity;
    for (var v = 0; v < _logTemplates.length; v++) {
      final t = _logTemplates[v];
      var s = 0.0;
      for (var i = 0; i < 3; i++) {
        s += weights[i] * (logs[i] - t[i]);
      }
      var m = 0.0;
      for (var i = 0; i < 3; i++) {
        final d = logs[i] - t[i] - s;
        m += weights[i] * d * d;
      }
      shift[v] = s;
      misfit[v] = m;
      if (m < best) best = m;
    }
    if (math.sqrt(best) > maxMisfit) return null;
    return (shift: shift, misfit: misfit);
  }

  static double _choose(
    ({List<double> shift, List<double> misfit}) fit,
    double centre,
    double spread,
  ) {
    var bestCost = double.infinity, best = 0.0;
    for (var v = 0; v < fit.shift.length; v++) {
      final z = (fit.shift[v] - centre) / spread;
      final cost = fit.misfit[v] / (fitSpread * fitSpread) + z * z;
      if (cost < bestCost) {
        bestCost = cost;
        best = fit.shift[v];
      }
    }
    return best;
  }

  /// Log-scale shift of one frame's [formants] (F1, F2, F3 in Hz) from its
  /// vowel; null for anything that isn't a plausible triple. Use [reading]
  /// to combine frames: it also settles ambiguous frames on the window's
  /// scale.
  static double? shift(List<double>? formants) {
    final fit = _fit(formants);
    return fit == null ? null : _choose(fit, 0, populationSpread);
  }

  /// The reading for a window of frames (F1, F2, F3 each), or null below
  /// [minFrames] usable frames.
  static double? reading(Iterable<List<double>?> frames) {
    final fits = [for (final f in frames) ?_fit(f)];
    if (fits.length < minFrames) return null;
    final first = median([
      for (final fit in fits) _choose(fit, 0, populationSpread),
    ]);
    if (first == null) return null;
    return median([for (final fit in fits) _choose(fit, first, windowSpread)]);
  }

  /// Median of [shifts], or null below [minFrames] values.
  static double? median(Iterable<double> shifts) {
    final s = shifts.toList()..sort();
    if (s.length < minFrames) return null;
    final n = s.length;
    return n.isOdd ? s[n ~/ 2] : (s[n ~/ 2 - 1] + s[n ~/ 2]) / 2;
  }

  /// 0–100 position on the darker → brighter meter.
  static double score(double shift) =>
      ((shift - darkest) / (brightest - darkest) * 100).clamp(0, 100);

  /// Percent difference of the formants from the average adult pattern.
  static int percent(double shift) => ((math.exp(shift) - 1) * 100).round();

  static String word(double shift) {
    final s = score(shift);
    return s < 40
        ? 'Darker'
        : s <= 55
        ? 'In between'
        : 'Brighter';
  }
}
