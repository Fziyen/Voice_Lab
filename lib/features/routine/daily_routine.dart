import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/models/voice_preferences.dart';

/// What a routine step shows while you practise.
enum RoutineView {
  /// Live pitch line.
  pitch,

  /// Live pitch line plus how much of your voice is in your range.
  target,

  /// Live resonance (the meter, or the formant graph if it's hidden).
  resonance,

  /// No microphone: a recorded reading, saved to History.
  reading,
}

class RoutineStep {
  const RoutineStep({
    required this.title,
    required this.seconds,
    required this.view,
    required this.steps,
  });
  final String title;
  final int seconds;
  final RoutineView view;

  /// What to do, in order.
  final List<String> steps;
}

/// The guided daily routine: about eight minutes from warm-up to a recorded
/// reading, worded for the user's voice direction and range.
abstract final class DailyRoutine {
  static List<RoutineStep> steps(VoiceGoal goal, RangeValues? range) {
    final rangeText = range == null
        ? null
        : '${range.start.toStringAsFixed(0)}–${range.end.toStringAsFixed(0)} Hz';
    return [
      const RoutineStep(
        title: 'Warm up',
        seconds: 60,
        view: RoutineView.pitch,
        steps: [
          'Breathe in low and slow, then hum on “mm” at an easy pitch.',
          'Do gentle lip trills or a soft “brr”, sliding up and down.',
          'Keep it light. Nothing should hurt or feel strained.',
        ],
      ),
      RoutineStep(
        title: 'Pitch glides',
        seconds: 90,
        view: RoutineView.pitch,
        steps: [
          'Slide on “ng” or “oo” from low to high and back, like a slow siren.',
          'Go only as far as is comfortable, and watch the line rise and fall.',
          rangeText == null
              ? 'Finish with small slides around the middle of your voice.'
              : 'Finish with small slides in and around your range ($rangeText).',
        ],
      ),
      RoutineStep(
        title: 'Find your pitch',
        seconds: 90,
        view: RoutineView.target,
        steps: [
          rangeText == null
              ? 'Say “mm-hmm”, then count from one to ten at a pitch that feels easy and natural.'
              : 'Say “mm-hmm”, then count from one to ten, aiming for your range ($rangeText).',
          'Say a few short phrases: “Hello, how are you?”, “See you soon.”',
          'Stay relaxed. Drifting out and coming back is part of practice.',
        ],
      ),
      RoutineStep(
        title: 'Resonance',
        seconds: 120,
        view: RoutineView.resonance,
        steps: switch (goal) {
          VoiceGoal.feminize => const [
            'Hold “ee”, then say “ee… ah… oo” slowly.',
            'For a brighter sound, smile slightly and keep your tongue high and forward, as if the space in your mouth were smaller.',
            'Hold the brighter sound on a few words, then rest.',
          ],
          VoiceGoal.masculinize => const [
            'Hold “ah”, then say “ah… oh… oo” slowly.',
            'For a darker sound, relax your jaw and open the back of your mouth, as if starting a yawn, with lips slightly rounded.',
            'Hold the darker sound on a few words, then rest.',
          ],
          _ => const [
            'Hold “ee”, then “ah”.',
            'Move slowly between a brighter sound (slight smile, tongue forward) and a darker one (yawn-like space, rounded lips).',
            'Notice where your voice feels most like you.',
          ],
        },
      ),
      const RoutineStep(
        title: 'Read aloud',
        seconds: 120,
        view: RoutineView.reading,
        steps: [
          'Read your practice passage with the voice you’ve just warmed up.',
          'It’s recorded and saved to History, so you can compare it with other days.',
        ],
      ),
    ];
  }

  /// Rounded minutes for the whole routine.
  static int minutes(List<RoutineStep> steps) =>
      (steps.fold(0, (sum, s) => sum + s.seconds) / 60).round();
}

/// Which days the routine was finished, for the "Done today" mark.
class RoutineLog {
  RoutineLog({this.read, this.write});
  final Future<String?> Function()? read;
  final Future<void> Function(String)? write;
  static const key = 'voice_lab.routine.last_done';

  static String _day(DateTime t) {
    final l = t.toLocal();
    return '${l.year}-${l.month.toString().padLeft(2, '0')}-${l.day.toString().padLeft(2, '0')}';
  }

  /// Never throws: an unreadable value counts as not done.
  Future<bool> doneOn(DateTime day) async {
    try {
      final v = read != null
          ? await read!()
          : await SharedPreferencesAsync().getString(key);
      return v == _day(day);
    } catch (_) {
      return false;
    }
  }

  Future<void> markDone(DateTime day) async {
    try {
      final v = _day(day);
      await (write != null
          ? write!(v)
          : SharedPreferencesAsync().setString(key, v));
    } catch (_) {
      // Only the mark is lost; the practice itself is logged separately.
    }
  }
}
