import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'session_models.dart';

class PracticePreferences {
  PracticePreferences({
    this.text,
    this.fontSize = 22,
    this.lineHeight = 1.6,
    this.liveMask = graphBits,
    this.replayMask = graphBits,
    this.liveDisplay = SessionDisplay.all,
    this.replayDisplay = SessionDisplay.all,
    this.categories = const PitchCategories(),
    this.goalMinutes = 0,
    this.keepAwake = true,
    this.splitRatio = .5,
    this.splitPanes = defaultSplit,
    this.write,
  });

  /// Allowed session goal lengths; 0 means no goal. Reaching a goal never
  /// stops a recording.
  static const goalChoices = [0, 5, 10, 15, 20, 30];

  /// Pitch (1) | Resonance (2) | Spectrogram (4). Bit 8 belonged to the
  /// removed Vocal Weight graph and is dropped when older data loads.
  static const graphBits = 7;
  final Future<void> Function(String)? write;
  static Future<void> _pending = Future.value();
  String? text;
  double fontSize, lineHeight;
  int liveMask, replayMask;
  PitchCategories categories;
  SessionDisplay liveDisplay, replayDisplay;
  int goalMinutes;

  /// The first pane's share of the split view; the second gets the rest.
  double splitRatio;

  /// What the split view shows, top (or left) first.
  SplitPair splitPanes;

  /// Whether the split view shows [pane].
  bool splitShows(SplitPane pane) =>
      splitPanes.$1 == pane || splitPanes.$2 == pane;

  /// Legacy setting, kept so older saves load. The screen now always stays
  /// on while the microphone or playback is in use (see ScreenAwake).
  bool keepAwake;
  static Future<String> defaultText() =>
      rootBundle.loadString('assets/practice/rainbow_passage.txt');
  static Future<PracticePreferences> load({
    Future<String?> Function()? read,
    Future<void> Function(String)? write,
  }) async {
    final encoded = await (read == null
        ? SharedPreferencesAsync().getString('voice_lab.practice.v1')
        : read());
    if (encoded == null) return PracticePreferences(write: write);
    final j = jsonDecode(encoded) as Map<String, dynamic>;
    if (j['version'] != 1 && j['version'] != 2) {
      throw const FormatException('Unknown practice preferences');
    }
    SessionDisplay display(String key, {bool replay = false}) {
      // Unknown names (including the removed "weight" view) fall back to
      // all graphs instead of making every session fail to open.
      final value = SessionDisplay.values
          .where((d) => d.name == j[key])
          .firstOrNull;
      if (value == null || (replay && value.showsPassage)) {
        return SessionDisplay.all;
      }
      return value;
    }

    final p = PracticePreferences(
      write: write,
      text: j['text'],
      fontSize: (j['font'] as num).toDouble(),
      lineHeight: (j['line'] as num).toDouble(),
      liveMask: (j['live'] as int) & graphBits,
      replayMask: (j['replay'] as int) & graphBits,
      liveDisplay: display('liveDisplay'),
      replayDisplay: display('replayDisplay', replay: true),
      categories: PitchCategories.fromJson(
        Map<String, dynamic>.from(j['categories']),
      ),
      goalMinutes: j['goalMinutes'] is int ? j['goalMinutes'] as int : 0,
      keepAwake: j['keepAwake'] is bool ? j['keepAwake'] as bool : true,
      splitRatio: switch (j['split']) {
        final num v when v >= .2 && v <= .8 => v.toDouble(),
        _ => .5,
      },
      splitPanes: switch (j['panes']) {
        [final String a, final String b] when a != b => switch ((
          SplitPane.values.where((v) => v.name == a).firstOrNull,
          SplitPane.values.where((v) => v.name == b).firstOrNull,
        )) {
          (final SplitPane first?, final SplitPane second?) => (first, second),
          _ => defaultSplit,
        },
        _ => defaultSplit,
      },
    );
    if (!goalChoices.contains(p.goalMinutes)) p.goalMinutes = 0;
    if (![18.0, 22.0, 28.0, 34.0].contains(p.fontSize) ||
        !p.lineHeight.isFinite ||
        p.lineHeight < 1.2 ||
        p.lineHeight > 2 ||
        (j['live'] as int) < 0 ||
        (j['live'] as int) > 15 ||
        (j['replay'] as int) < 0 ||
        (j['replay'] as int) > 15) {
      throw const FormatException('Invalid practice preferences');
    }
    return p;
  }

  // Snapshot before awaiting platform IO so later edits cannot change this save.
  Future<void> save() {
    final encoded = jsonEncode({
      'version': 2,
      'text': text,
      'font': fontSize,
      'line': lineHeight,
      'live': liveMask,
      'replay': replayMask,
      'liveDisplay': liveDisplay.name,
      'replayDisplay': replayDisplay.name,
      'categories': categories.toJson(),
      'goalMinutes': goalMinutes,
      'keepAwake': keepAwake,
      'split': splitRatio,
      'panes': [splitPanes.$1.name, splitPanes.$2.name],
    });
    final pending = _pending
        .catchError((Object _) {})
        .then(
          (_) => write == null
              ? SharedPreferencesAsync().setString(
                  'voice_lab.practice.v1',
                  encoded,
                )
              : write!(encoded),
        );
    _pending = pending;
    return pending;
  }
}
