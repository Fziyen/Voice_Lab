import 'dart:math' as math;

/// How bright or dark a voice's resonance is, from F1–F3, compared fairly
/// across vowels.
///
/// Each vowel has its own formant pattern, so raw formants mostly tell you
/// which vowel was said. Here every measurement is matched to the closest of
/// twelve vowel templates (the average adult formants of the Hillenbrand et
/// al. 1995 corpus), and the result is how far all three formants sit above
/// or below that template on a log scale: a uniform shift of the whole
/// pattern. A shorter or more forward vocal tract (or a raised larynx,
/// spread lips) shifts formants up and sounds brighter; the opposite sounds
/// darker. This is the classic log-mean formant normalisation used to
/// compare speakers, and it describes sound, not gender or identity.
///
/// Validated on 1,668 recordings (docs/FORMANT_VALIDATION.md): the vowel
/// effect largely cancels, one speaker's single vowels vary by about ±7%,
/// so readings are a median over several seconds of speech.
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

  /// Median shifts measured on the corpus with this app's analysis: adult
  /// men and adult women (American English). Shown as reference marks only.
  static const typicalMasculine = -0.078, typicalFeminine = 0.076;

  /// Meter ends, log units (about −18% to +28% formant shift).
  static const darkest = -0.20, brightest = 0.25;

  /// Minimum number of formant frames before a reading is shown.
  static const minFrames = 8;

  /// Log-scale shift of [formants] (F1, F2, F3 in Hz) from the closest vowel
  /// template; null for anything that isn't an ordered, plausible triple.
  static double? shift(List<double>? formants) {
    if (formants == null || formants.length != 3) return null;
    final f1 = formants[0], f2 = formants[1], f3 = formants[2];
    if (!(f1 > 100 && f1 < f2 && f2 < f3 && f3 < 5000)) return null;
    final logs = [math.log(f1), math.log(f2), math.log(f3)];
    double? best, bestResidual;
    for (final t in _logTemplates) {
      final d0 = logs[0] - t[0], d1 = logs[1] - t[1], d2 = logs[2] - t[2];
      final mean = (d0 + d1 + d2) / 3;
      final residual =
          (d0 - mean) * (d0 - mean) +
          (d1 - mean) * (d1 - mean) +
          (d2 - mean) * (d2 - mean);
      if (bestResidual == null || residual < bestResidual) {
        bestResidual = residual;
        best = mean;
      }
    }
    return best;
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
