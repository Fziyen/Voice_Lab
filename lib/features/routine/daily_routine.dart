import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/models/voice_preferences.dart';

/// What a routine step shows while you practise.
enum RoutineView {
  /// Live pitch line.
  pitch,

  /// Live pitch line plus how much of your voice is in your range.
  target,

  /// A reference note to match, with live feedback.
  pitchMatch,

  /// Slides along a target line (the Melody exercises' slides).
  glides,

  /// Live formants on held vowels.
  vowels,

  /// Live resonance (the meter, or the formant graph if it's hidden).
  resonance,

  /// No microphone: a recorded reading, saved to History.
  reading,
}

/// A step's length for display: "45 s", "1 min", "1.5 min", "1 min 15 s".
String routineDuration(int seconds) {
  if (seconds < 60) return '$seconds s';
  final m = seconds ~/ 60, s = seconds % 60;
  return s == 0
      ? '$m min'
      : s == 30
      ? '$m.5 min'
      : '$m min $s s';
}

/// How long the routine takes.
enum RoutineLength {
  short('Short', 5),
  standard('Standard', 8),
  long('Long', 12);

  const RoutineLength(this.label, this.minutes);
  final String label;

  /// Rounded minutes with the usual steps.
  final int minutes;
}

/// A step that can be turned on or off, in the order the routine runs.
enum RoutinePart {
  warmUp('Warm up', [45, 60, 90]),
  glides('Pitch glides', [60, 90, 120]),
  pitchMatch('Pitch match', [60, 90, 120], extra: true),
  findPitch('Find your pitch', [60, 90, 150]),
  vowels('Vowels', [60, 90, 120], extra: true),
  resonance('Resonance', [75, 120, 180]),
  reading('Read aloud', [60, 120, 180]);

  const RoutinePart(this.title, this._seconds, {this.extra = false});
  final String title;
  final List<int> _seconds;

  /// Off unless you add it.
  final bool extra;
  int seconds(RoutineLength length) => _seconds[length.index];
}

/// Your choices for the routine: whether it's on, its length and which
/// steps it has; also the weekly listen-back suggestion on Home.
class RoutineSettings {
  const RoutineSettings({
    this.enabled = true,
    this.length = RoutineLength.standard,
    this.parts = usual,
    this.listenBack = true,
  });

  /// Off hides the routine from Home and reminders.
  final bool enabled;

  /// The steps a new routine has.
  static const usual = {
    RoutinePart.warmUp,
    RoutinePart.glides,
    RoutinePart.findPitch,
    RoutinePart.resonance,
    RoutinePart.reading,
  };
  final RoutineLength length;

  /// Never empty.
  final Set<RoutinePart> parts;

  /// Independent of [enabled]: it suggests sessions, not the routine.
  final bool listenBack;

  /// The chosen steps in routine order.
  List<RoutinePart> get ordered => [
    for (final p in RoutinePart.values)
      if (parts.contains(p)) p,
  ];

  int get minutes =>
      (ordered.fold(0, (sum, p) => sum + p.seconds(length)) / 60).round();

  /// For Home: "About 8 minutes: warm-up, pitch glides, … and a recorded
  /// reading".
  String get description {
    final names = [
      for (final p in ordered)
        switch (p) {
          RoutinePart.warmUp => 'warm-up',
          RoutinePart.reading => 'a recorded reading',
          RoutinePart.findPitch => 'finding your pitch',
          _ => p.title.toLowerCase(),
        },
    ];
    final list = names.length == 1
        ? names.single
        : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
    return 'About $minutes ${minutes == 1 ? 'minute' : 'minutes'}: $list';
  }

  RoutineSettings copyWith({
    bool? enabled,
    RoutineLength? length,
    Set<RoutinePart>? parts,
    bool? listenBack,
  }) => RoutineSettings(
    enabled: enabled ?? this.enabled,
    length: length ?? this.length,
    parts: parts == null || parts.isEmpty
        ? this.parts
        : Set.unmodifiable(parts),
    listenBack: listenBack ?? this.listenBack,
  );

  /// Turns a step on or off; the last step left can't be turned off.
  RoutineSettings withPart(RoutinePart part, bool on) =>
      copyWith(parts: on ? {...parts, part} : ({...parts}..remove(part)));

  Map<String, Object?> toJson() => {
    'version': 1,
    'enabled': enabled,
    'length': length.name,
    'parts': [for (final p in ordered) p.name],
    'listenBack': listenBack,
  };

  /// Unknown or damaged values fall back to the defaults, one by one.
  factory RoutineSettings.fromJson(Object? json) {
    if (json is! Map || json['version'] != 1) return const RoutineSettings();
    final length = RoutineLength.values
        .where((l) => l.name == json['length'])
        .firstOrNull;
    final names = json['parts'];
    final parts = names is List
        ? {
            for (final p in RoutinePart.values)
              if (names.contains(p.name)) p,
          }
        : <RoutinePart>{};
    final listenBack = json['listenBack'], enabled = json['enabled'];
    return RoutineSettings(
      enabled: enabled is bool ? enabled : true,
      length: length ?? RoutineLength.standard,
      parts: parts.isEmpty ? usual : Set.unmodifiable(parts),
      listenBack: listenBack is bool ? listenBack : true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RoutineSettings &&
      other.length == length &&
      other.enabled == enabled &&
      other.listenBack == listenBack &&
      other.parts.length == parts.length &&
      other.parts.containsAll(parts);

  @override
  int get hashCode =>
      Object.hash(enabled, length, listenBack, Object.hashAllUnordered(parts));
}

/// Saves [RoutineSettings] on this device.
class RoutineSettingsStore {
  RoutineSettingsStore({this.read, this.write});
  final Future<String?> Function()? read;
  final Future<void> Function(String)? write;
  static const key = 'voice_lab.routine.settings';

  /// Changes whenever settings are saved, so Home can follow them.
  static final saved = ValueNotifier<int>(0);

  /// Never throws: unreadable settings are the defaults.
  Future<RoutineSettings> load() async {
    try {
      final v = read != null
          ? await read!()
          : await SharedPreferencesAsync().getString(key);
      return v == null
          ? const RoutineSettings()
          : RoutineSettings.fromJson(jsonDecode(v));
    } catch (_) {
      return const RoutineSettings();
    }
  }

  Future<void> save(RoutineSettings settings) async {
    final v = jsonEncode(settings.toJson());
    await (write != null
        ? write!(v)
        : SharedPreferencesAsync().setString(key, v));
    saved.value++;
  }
}

class RoutineStep {
  const RoutineStep({
    required this.part,
    required this.title,
    required this.seconds,
    required this.view,
    required this.steps,
  });
  final RoutinePart part;
  final String title;
  final int seconds;
  final RoutineView view;

  /// What to do, in order.
  final List<String> steps;
}

/// The guided daily routine: from warm-up to a recorded reading, worded for
/// the user's voice direction and range, in the length and steps they chose.
abstract final class DailyRoutine {
  static List<RoutineStep> steps(
    VoiceGoal goal,
    RangeValues? range, {
    RoutineSettings settings = const RoutineSettings(),
  }) {
    final rangeText = range == null
        ? null
        : '${range.start.toStringAsFixed(0)}–${range.end.toStringAsFixed(0)} Hz';
    RoutineStep step(RoutinePart part, RoutineView view, List<String> steps) =>
        RoutineStep(
          part: part,
          title: part.title,
          seconds: part.seconds(settings.length),
          view: view,
          steps: steps,
        );
    return [
      for (final part in settings.ordered)
        switch (part) {
          RoutinePart.warmUp => step(part, RoutineView.pitch, const [
            'Breathe in low and slow, then hum on “mm” at an easy pitch.',
            'Do gentle lip trills or a soft “brr”, sliding up and down.',
            'Keep it light. Nothing should hurt or feel strained.',
          ]),
          RoutinePart.glides => step(part, RoutineView.glides, [
            'Choose a slide and press Begin, then follow the line on “ng” or “oo”, smoothly, like a slow siren.',
            'Go only as far as is comfortable. If the top feels like a reach, lower the start note.',
            rangeText == null
                ? 'Try each slide once or twice, resting in between.'
                : 'The line starts near the bottom of your range ($rangeText). Try each slide once or twice, resting in between.',
          ]),
          RoutinePart.pitchMatch => step(part, RoutineView.pitchMatch, [
            rangeText == null
                ? 'Choose a comfortable note and press Play tone.'
                : 'Choose a note in or near your range ($rangeText) and press Play tone.',
            'Listen, then hum or sing it back on “mm” or “ah” and hold it steady.',
            'Try a few notes, and rest between them.',
          ]),
          RoutinePart.findPitch => step(part, RoutineView.target, [
            rangeText == null
                ? 'Say “mm-hmm”, then count from one to ten at a pitch that feels easy and natural.'
                : 'Say “mm-hmm”, then count from one to ten, aiming for your range ($rangeText).',
            'Say a few short phrases: “Hello, how are you?”, “See you soon.”',
            'Stay relaxed. Drifting out and coming back is part of practice.',
          ]),
          RoutinePart.vowels => step(part, RoutineView.vowels, [
            'Choose a vowel and hold it for a few seconds at an easy pitch.',
            'Watch the formants settle, then move on to the next vowel.',
            switch (goal) {
              VoiceGoal.feminize =>
                'Try to keep the sound bright as you move between vowels.',
              VoiceGoal.masculinize =>
                'Try to keep the sound dark and open as you move between vowels.',
              _ => 'Compare a vowel only with the same vowel on other days.',
            },
          ]),
          RoutinePart.resonance => step(part, RoutineView.resonance, switch (goal) {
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
          }),
          RoutinePart.reading => step(part, RoutineView.reading, const [
            'Read your practice passage with the voice you’ve just warmed up.',
            'It’s recorded and saved to History, so you can compare it with other days.',
          ]),
        },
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
