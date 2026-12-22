import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'passages.dart';
import 'session_models.dart';

class PracticePreferences {
  PracticePreferences({
    this.passage = rainbowKey,
    List<OwnPassage>? own,
    this.fontSize = 22,
    this.lineHeight = 1.6,
    this.liveMask = graphBits,
    this.replayMask = graphBits,
    this.liveDisplay = SessionDisplay.split,
    this.replayDisplay = SessionDisplay.all,
    this.categories = const PitchCategories(),
    this.goalMinutes = 0,
    this.keepAwake = true,
    this.splitPanes = defaultSplit,
    SplitLayout? stackedSplit,
    SplitLayout? sideSplit,
    this.write,
  }) : own = own ?? [],
       stackedSplit = stackedSplit ?? SplitLayout(),
       sideSplit = sideSplit ?? SplitLayout();

  /// Allowed session goal lengths; 0 means no goal. Reaching a goal never
  /// stops a recording.
  static const goalChoices = [0, 5, 10, 15, 20, 30];

  /// Pitch (1) | Resonance (2) | Spectrogram (4). Bit 8 belonged to the
  /// removed Vocal Weight graph and is dropped when older data loads.
  static const graphBits = 7;
  final Future<void> Function(String)? write;
  static Future<void> _pending = Future.value();

  /// Saves still running. With none, the next save starts at once instead
  /// of waiting on a finished one.
  static int _saving = 0;

  /// Completes once every save started so far has finished (or failed).
  static Future<void> get idle =>
      _saving == 0 ? Future.value() : _pending.catchError((Object _) {});

  /// The passage to read: `rainbow`, a built-in id, `daily` (a different
  /// built-in passage each day) or `own:…`.
  String passage;

  /// Your own passages, in the order they were added.
  List<OwnPassage> own;
  double fontSize, lineHeight;
  int liveMask, replayMask;
  PitchCategories categories;
  SessionDisplay liveDisplay, replayDisplay;
  int goalMinutes;

  /// What the split view shows, in menu order. Where each pane sits is up to
  /// the orientation's own layout.
  SplitPair splitPanes;

  /// The split view's layout stacked (portrait) and side by side (landscape).
  final SplitLayout stackedSplit, sideSplit;

  SplitLayout splitLayout({required bool stacked}) =>
      stacked ? stackedSplit : sideSplit;

  /// Shows [pair] in the split view. The passage keeps its remembered place;
  /// a new pair of graphs starts in menu order.
  void chooseSplit(SplitPair pair) {
    splitPanes = sortedSplit(pair);
    if (splitShows(SplitPane.reading)) return;
    stackedSplit.graphsFlipped = sideSplit.graphsFlipped = false;
  }

  /// Whether the split view shows [pane].
  bool splitShows(SplitPane pane) =>
      splitPanes.$1 == pane || splitPanes.$2 == pane;

  /// Legacy setting, kept so older saves load. The screen now always stays
  /// on while the microphone or playback is in use (see ScreenAwake).
  bool keepAwake;
  static Future<String> defaultText() =>
      rootBundle.loadString(builtInPassages.first.asset);

  /// Whether [text] is the Rainbow Passage, ignoring spacing and line
  /// breaks (compared by fingerprint, so no asset needs loading).
  static bool _isRainbow(String text) =>
      sha256
          .convert(utf8.encode(text.replaceAll(RegExp(r'\s+'), '')))
          .toString() ==
      '9c417df8d644c7d2b0c964997e49b6afa6893f636b200b1ca60c976db7502c76';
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

    final own = <OwnPassage>[
      if (j['own'] case final List list)
        for (final item in list) ?OwnPassage.fromJson(item),
    ];
    // Before 1.4.0 there was one text of your own. It becomes "My passage",
    // unless it was the Rainbow Passage itself.
    if (j['text'] case final String text
        when j['own'] == null && text.trim().isNotEmpty && !_isRainbow(text)) {
      own.add(OwnPassage(id: 'mine', title: 'My passage', text: text));
    }
    final ids = <String>{};
    own.retainWhere((p) => ids.add(p.id));
    if (own.length > OwnPassage.maxCount) {
      own.removeRange(OwnPassage.maxCount, own.length);
    }
    final key = switch (j['passage']) {
      final String k
          when k == dailyKey ||
              builtInPassages.any((p) => p.id == k) ||
              own.any((p) => p.key == k) =>
        k,
      _ when j['passage'] == null && own.isNotEmpty => own.first.key,
      _ => rainbowKey,
    };
    final panes = switch (j['panes']) {
      [final String a, final String b] when a != b => switch ((
        SplitPane.values.where((v) => v.name == a).firstOrNull,
        SplitPane.values.where((v) => v.name == b).firstOrNull,
      )) {
        (final SplitPane first?, final SplitPane second?) => (first, second),
        _ => defaultSplit,
      },
      _ => defaultSplit,
    };
    // Up to 1.5.0 one order and size served both orientations: stacked, a
    // passage saved first sat at the bottom; side by side, on the left. On
    // the right is the default now, so only the stacked place carries over.
    SplitLayout legacy({required bool stacked}) {
      final sorted = panes == sortedSplit(panes);
      final share = SplitLayout.shareFrom(j['split']);
      final text = sortedSplit(panes).$1 == SplitPane.reading;
      return SplitLayout(
        textFirst: text && !sorted && stacked,
        graphsFlipped: !text && !sorted,
        share: sorted ? share : 1 - share,
      );
    }

    final p = PracticePreferences(
      write: write,
      passage: key,
      own: own,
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
      splitPanes: sortedSplit(panes),
      stackedSplit:
          SplitLayout.fromJson(j['stackedSplit']) ?? legacy(stacked: true),
      sideSplit: SplitLayout.fromJson(j['sideSplit']) ?? legacy(stacked: false),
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
      'passage': passage,
      'own': [for (final p in own) p.toJson()],
      'font': fontSize,
      'line': lineHeight,
      'live': liveMask,
      'replay': replayMask,
      'liveDisplay': liveDisplay.name,
      'replayDisplay': replayDisplay.name,
      'categories': categories.toJson(),
      'goalMinutes': goalMinutes,
      'keepAwake': keepAwake,
      'panes': [splitPanes.$1.name, splitPanes.$2.name],
      'stackedSplit': stackedSplit.toJson(),
      'sideSplit': sideSplit.toJson(),
    });
    final pending = idle.then(
      (_) => write == null
          ? SharedPreferencesAsync().setString('voice_lab.practice.v1', encoded)
          : write!(encoded),
    );
    _saving++;
    _pending = pending;
    unawaited(pending.then((_) => _saving--, onError: (Object _) => _saving--));
    return pending;
  }
}
