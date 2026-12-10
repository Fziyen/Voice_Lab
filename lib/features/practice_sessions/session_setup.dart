import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../core/audio/capture_diagnostics.dart';

/// How a session was recorded, so comparisons can point out sessions that
/// were recorded differently. Microphone names and your own passage are kept
/// only as short fingerprints, because exported sessions include this record.
class SessionSetup {
  const SessionSetup({
    required this.platform,
    this.input,
    this.inputs,
    this.passage,
  });

  /// From what the capture reported when the recording started.
  factory SessionSetup.capture(String platform, CaptureDiagnostics? d) {
    final connected = d?.connectedInputs;
    return SessionSetup(
      platform: platform,
      input: connected == null && d?.requestedInput == null
          ? null
          : d?.requestedInput == null
          ? defaultInput
          : fingerprint(d!.requestedInput!.label),
      inputs: connected == null
          ? null
          : fingerprint((List.of(connected)..sort()).join('\n')),
    );
  }

  /// 'android', 'ios', 'macos', 'windows' or 'linux'.
  final String platform;

  /// The microphone chosen in the app: [defaultInput] for the system's
  /// choice, or a fingerprint of its name. Null where the app can't tell.
  final String? input;

  /// Fingerprint of the microphones connected at the start; null where the
  /// system doesn't list them (iPhone and iPad).
  final String? inputs;

  /// The text on screen while recording: [defaultPassage] for the Rainbow
  /// Passage, `builtin:<id>` for another built-in one or a fingerprint of
  /// your own; null if no passage was shown.
  final String? passage;

  static const defaultInput = 'default', defaultPassage = 'default';

  static String fingerprint(String value) =>
      sha256.convert(utf8.encode(value.trim())).toString().substring(0, 12);

  /// The passage shown, as stored. [id] is the passage's (`rainbow`, a
  /// built-in id or `own:…`); your own are kept only as a fingerprint of
  /// [text]. The Rainbow Passage keeps the name it had before 1.4.0, so
  /// older sessions still match it.
  static String passageOf(String id, String text) => switch (id) {
    'rainbow' => defaultPassage,
    _ when id.startsWith('own:') => fingerprint(text),
    _ => 'builtin:$id',
  };

  SessionSetup withPassage(String passage) => SessionSetup(
    platform: platform,
    input: input,
    inputs: inputs,
    passage: passage,
  );

  Map<String, Object?> toJson() => {
    'version': 1,
    'platform': platform,
    'input': ?input,
    'inputs': ?inputs,
    'passage': ?passage,
  };

  /// Null for sessions recorded before setups were saved, or a record this
  /// version doesn't understand; never throws.
  static SessionSetup? fromJson(Object? json) {
    if (json is! Map || json['version'] != 1) return null;
    final platform = json['platform'];
    String? text(String key) {
      final v = json[key];
      return v is String && v.isNotEmpty && v.length <= 64 ? v : null;
    }

    if (platform is! String || platform.isEmpty || platform.length > 32) {
      return null;
    }
    return SessionSetup(
      platform: platform,
      input: text('input'),
      inputs: text('inputs'),
      passage: text('passage'),
    );
  }

  static String platformName(String platform) => switch (platform) {
    'android' => 'Android',
    'ios' => 'iPhone or iPad',
    'macos' => 'Mac',
    'windows' => 'Windows',
    'linux' => 'Linux',
    _ => platform,
  };
}

/// How two groups of sessions were recorded differently, worded for the
/// person comparing them. Empty when nothing differs that can be checked.
List<String> setupDifferences(
  Iterable<SessionSetup?> then,
  Iterable<SessionSetup?> now,
) {
  final a = then.nonNulls.toList(), b = now.nonNulls.toList();
  bool any(bool Function(SessionSetup, SessionSetup) differ) =>
      a.any((x) => b.any((y) => differ(x, y)));
  final notes = <String>[];
  final platforms = {
    for (final s in [...a, ...b]) s.platform,
  };
  if (any((x, y) => x.platform != y.platform)) {
    notes.add(
      'Recorded on different devices (${platforms.map(SessionSetup.platformName).join(' and ')}).',
    );
  } else if (any(
    (x, y) =>
        (x.input != null && y.input != null && x.input != y.input) ||
        (x.inputs != null && y.inputs != null && x.inputs != y.inputs),
  )) {
    notes.add('A different microphone was chosen or connected.');
  }
  if (any((x, y) => (x.passage == null) != (y.passage == null))) {
    notes.add(
      a.length == 1 && b.length == 1
          ? 'Only one of them was a reading.'
          : 'Some were readings and some weren’t.',
    );
  } else if (any(
    (x, y) => x.passage != null && y.passage != null && x.passage != y.passage,
  )) {
    notes.add('Different texts were read.');
  }
  return notes;
}

/// Whether some of the sessions don't say how they were recorded.
bool setupUnknown(Iterable<SessionSetup?> setups) =>
    setups.any((s) => s == null);
