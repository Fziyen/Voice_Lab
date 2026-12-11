import 'dart:math' as math;

import '../pitch_match/pitch_match_logic.dart';

/// One phrase of a target line: keyframes of (seconds from the phrase's
/// start, semitones above the start note), joined by straight slides. Two
/// keyframes at the same time make a step to the next note.
class MelodyPhrase {
  const MelodyPhrase(this.points);
  final List<(double, double)> points;
  double get seconds => points.last.$1;
}

/// A line to follow with your voice: phrases with a rest between them, in
/// semitones above the start note, so it fits any voice.
class MelodyExercise {
  const MelodyExercise({
    required this.id,
    required this.title,
    required this.prompt,
    required this.phrases,
    this.restSeconds = 1.2,
  });
  final String id, title;

  /// What to sing or say, shown under the picker.
  final String prompt;
  final List<MelodyPhrase> phrases;
  final double restSeconds;

  /// When each phrase starts, in seconds from the exercise's start.
  List<double> get starts {
    final out = <double>[];
    var t = 0.0;
    for (final p in phrases) {
      out.add(t);
      t += p.seconds + restSeconds;
    }
    return out;
  }

  double get seconds =>
      phrases.fold(0.0, (sum, p) => sum + p.seconds) +
      restSeconds * (phrases.length - 1);

  double get low =>
      phrases.expand((p) => p.points).map((k) => k.$2).reduce(math.min);
  double get high =>
      phrases.expand((p) => p.points).map((k) => k.$2).reduce(math.max);

  /// The target in semitones above the start note at [t] seconds, or null
  /// in a rest or outside the exercise.
  double? semitonesAt(double t) {
    var begin = 0.0;
    for (var i = 0; i < phrases.length; i++) {
      final local = t - begin;
      final points = phrases[i].points;
      begin += points.last.$1 + restSeconds;
      if (local < 0 || local > points.last.$1) continue;
      for (var k = points.length - 1; k > 0; k--) {
        final (t0, s0) = points[k - 1];
        final (t1, s1) = points[k];
        if (local >= t0 && local <= t1) {
          return t1 == t0 ? s1 : s0 + (s1 - s0) * (local - t0) / (t1 - t0);
        }
      }
      return points.first.$2;
    }
    return null;
  }
}

/// The built-in exercises. Slides use "ng" or "oo"; the questions and
/// statements are spoken, so their lines are speech melodies.
abstract final class MelodyExercises {
  static MelodyPhrase _slide(double from, double to) =>
      MelodyPhrase([(0, from), (0.6, from), (3.4, to), (4.0, to)]);

  static MelodyPhrase _steps(List<double> notes, double each) => MelodyPhrase([
    for (var i = 0; i < notes.length; i++) ...[
      (i * each, notes[i]),
      ((i + 1) * each, notes[i]),
    ],
  ]);

  static final rising = MelodyExercise(
    id: 'rising',
    title: 'Rising slide',
    prompt: 'Slide up smoothly on “ng” or “oo”, then hold the top.',
    phrases: [_slide(0, 7), _slide(0, 7)],
  );
  static final falling = MelodyExercise(
    id: 'falling',
    title: 'Falling slide',
    prompt: 'Start at the top on “ng” or “oo” and slide down smoothly.',
    phrases: [_slide(7, 0), _slide(7, 0)],
  );
  static const siren = MelodyExercise(
    id: 'siren',
    title: 'Siren',
    prompt: 'Slide up and back down on “ng” or “oo”, like a slow siren.',
    phrases: [
      MelodyPhrase([(0, 0), (0.4, 0), (2.8, 7), (3.2, 7), (5.6, 0), (6.0, 0)]),
      MelodyPhrase([(0, 0), (0.4, 0), (2.8, 7), (3.2, 7), (5.6, 0), (6.0, 0)]),
    ],
  );
  static final steps = MelodyExercise(
    id: 'steps',
    title: 'Steps',
    prompt: 'Sing “la” on each step, moving cleanly to the next note.',
    phrases: [
      _steps(const [0, 2, 4, 5, 7, 5, 4, 2, 0], .65),
      _steps(const [0, 2, 4, 5, 7, 5, 4, 2, 0], .65),
    ],
  );
  static const question = MelodyExercise(
    id: 'question',
    title: 'Question',
    prompt:
        'Say “Are you coming?”, then “Is it ready?”, rising at the end of each.',
    restSeconds: 1.4,
    phrases: [
      MelodyPhrase([(0, 1), (0.7, 0), (1.0, 0), (1.7, 6)]),
      MelodyPhrase([(0, 1), (0.7, 0), (1.0, 0), (1.7, 6)]),
    ],
  );
  static const statement = MelodyExercise(
    id: 'statement',
    title: 'Statement',
    prompt:
        'Say “I’m on my way.”, then “See you soon.”, falling at the end of each.',
    restSeconds: 1.4,
    phrases: [
      MelodyPhrase([(0, 5), (0.9, 4), (1.7, 0)]),
      MelodyPhrase([(0, 5), (0.9, 4), (1.7, 0)]),
    ],
  );

  static final all = [rising, falling, siren, steps, question, statement];

  /// The slides, for the routine's Pitch glides step.
  static final glides = [rising, falling, siren];

  /// Start note at the low end of your range (or about 147 Hz without one),
  /// moved so the whole line stays inside the analysis range.
  static int startNote(MelodyExercise exercise, double? rangeLowHz) =>
      fitStart(exercise, PitchNotes.nearest(rangeLowHz ?? 147));

  /// [note] moved, if needed, so the whole line fits the analysis range.
  static int fitStart(MelodyExercise exercise, int note) {
    final notes = PitchNotes.supported;
    final lowest = notes.first - exercise.low.floor();
    final highest = notes.last - exercise.high.ceil();
    return note.clamp(lowest, highest);
  }
}

/// Scores one take: the share of the line's time your pitch was on it, and
/// whether you tended to be high or low.
///
/// High or low comes from where the line is flat (holds and steps), where
/// timing can't hide an offset; without enough of those, from all of it.
/// A frame is on the line when its pitch is within [toleranceSemitones] of
/// the target at any moment within [slackUs], which forgives reaction time
/// and analysis delay. Pauses up to [gapUs] (consonants, breaths) aren't
/// counted; longer ones count as off the line. Rests aren't counted.
class MelodyTake {
  MelodyTake({
    required this.exercise,
    required this.startHz,
    required this.startUs,
    this.toleranceSemitones = 1,
    this.slackUs = 200000,
    this.gapUs = 250000,
  });
  final MelodyExercise exercise;
  final double startHz, toleranceSemitones;
  final int startUs, slackUs, gapUs;

  int _countedUs = 0, _onUs = 0, _gapRunUs = 0;
  int? _lastUs;
  final _offsets = <double>[], _flatOffsets = <double>[];

  /// The latest frame's offset from the line in semitones (positive is
  /// high), or null without a pitch.
  double? lastOffset;

  /// Whether any pitch was heard on the line's time.
  bool get heard => _offsets.isNotEmpty;

  /// 0–1: the share of the line's time spent on it.
  double get onShare => _countedUs == 0 ? 0 : _onUs / _countedUs;

  /// Median offset of the voiced frames in semitones, or null.
  double? get typicalOffset {
    if (_offsets.isEmpty) return null;
    // A quarter of a second of flat line is enough.
    final source = _flatOffsets.length >= 12 ? _flatOffsets : _offsets;
    final sorted = [...source]..sort();
    final m = sorted.length ~/ 2;
    return sorted.length.isOdd ? sorted[m] : (sorted[m - 1] + sorted[m]) / 2;
  }

  double seconds(int timestampUs) => (timestampUs - startUs) / 1e6;

  /// The signed offset from the nearest target within the slack, or null
  /// when there's no target there.
  double? offset(double t, double semitones) {
    double? best;
    const stepS = .02;
    final slack = slackUs / 1e6;
    for (var dt = -slack; dt <= slack + 1e-9; dt += stepS) {
      final target = exercise.semitonesAt(t + dt);
      if (target == null) continue;
      final d = semitones - target;
      if (best == null || d.abs() < best.abs()) best = d;
    }
    return best;
  }

  void add(int timestampUs, double? f0) {
    final previous = _lastUs;
    if (previous != null && timestampUs <= previous) return;
    _lastUs = timestampUs;
    final t = seconds(timestampUs);
    if (exercise.semitonesAt(t) == null) {
      _closeGap();
      lastOffset = null;
      return;
    }
    final stepUs = previous == null
        ? 20000
        : math.min(timestampUs - previous, 50000);
    if (f0 == null || !f0.isFinite || f0 <= 0) {
      lastOffset = null;
      _gapRunUs += stepUs;
      return;
    }
    _closeGap();
    final semitones = 12 * math.log(f0 / startHz) / math.ln2;
    final d = offset(t, semitones)!;
    lastOffset = d;
    _offsets.add(d);
    final before = exercise.semitonesAt(t - .06);
    final after = exercise.semitonesAt(t + .06);
    if (before != null && after != null && (after - before).abs() < .1) {
      _flatOffsets.add(semitones - exercise.semitonesAt(t)!);
    }
    _countedUs += stepUs;
    if (d.abs() <= toleranceSemitones) _onUs += stepUs;
  }

  /// A long pause on the line counts as off it; a short one isn't counted.
  void _closeGap() {
    if (_gapRunUs > gapUs) _countedUs += _gapRunUs;
    _gapRunUs = 0;
  }

  /// Counts a pause that ran to the end of the line.
  void finish() => _closeGap();
}
