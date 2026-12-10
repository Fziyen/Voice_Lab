import 'package:flutter/services.dart';

/// A reading passage that comes with the app.
class Passage {
  const Passage(this.id, this.title, this.blurb, this.asset);
  final String id, title, blurb, asset;
}

/// The built-in passages, in the order the passage menu lists them. The
/// Rainbow Passage is public domain; the others were written for Voice Lab.
const builtInPassages = [
  Passage(
    'rainbow',
    'The Rainbow Passage',
    'The classic reading passage',
    'assets/practice/rainbow_passage.txt',
  ),
  Passage(
    'cafe',
    'At the café',
    'Ordering a coffee: short, everyday phrases',
    'assets/practice/cafe.txt',
  ),
  Passage(
    'phone',
    'On the phone',
    'Booking an appointment and spelling a name',
    'assets/practice/phone.txt',
  ),
  Passage(
    'intro',
    'Introducing yourself',
    'Your name, your work and what you enjoy',
    'assets/practice/intro.txt',
  ),
  Passage(
    'questions',
    'Questions',
    'Lots of questions, for rising endings',
    'assets/practice/questions.txt',
  ),
  Passage(
    'story',
    'A short story',
    'A longer read about a Sunday market',
    'assets/practice/story.txt',
  ),
  Passage(
    'mellow',
    'Mellow sounds',
    'Soft, voiced sounds for resonance work',
    'assets/practice/mellow.txt',
  ),
  Passage(
    'lists',
    'Counting and lists',
    'Numbers, days and lists, as an easy warm-up',
    'assets/practice/lists.txt',
  ),
];

/// A passage of your own.
class OwnPassage {
  const OwnPassage({required this.id, required this.title, required this.text});
  final String id, title, text;

  static const maxCount = 50, maxTitle = 60;

  /// The key preferences store for it.
  String get key => '$ownPrefix$id';

  OwnPassage copy({String? title, String? text}) =>
      OwnPassage(id: id, title: title ?? this.title, text: text ?? this.text);

  Map<String, Object> toJson() => {'id': id, 'title': title, 'text': text};

  /// Null for anything that isn't a usable passage; never throws.
  static OwnPassage? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'], title = json['title'], text = json['text'];
    if (id is! String ||
        !RegExp(r'^[a-z0-9]{1,24}$').hasMatch(id) ||
        title is! String ||
        text is! String ||
        text.trim().isEmpty) {
      return null;
    }
    return OwnPassage(id: id, title: cleanTitle(title), text: text);
  }

  /// A title as stored: trimmed, shortened, never empty.
  static String cleanTitle(String title) {
    final t = title.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (t.isEmpty) return 'My passage';
    return t.length <= maxTitle ? t : t.substring(0, maxTitle).trimRight();
  }

  /// A new id that none of [own] uses.
  static String newId(List<OwnPassage> own, [DateTime? now]) {
    final used = {for (final p in own) p.id};
    var n = (now ?? DateTime.now()).microsecondsSinceEpoch;
    while (used.contains(n.toRadixString(36))) {
      n++;
    }
    return n.toRadixString(36);
  }
}

const ownPrefix = 'own:';

/// The passage preference's default, and the key that rotates through the
/// built-in passages, one a day.
const rainbowKey = 'rainbow', dailyKey = 'daily';

/// The built-in texts, loaded once.
class PassageLibrary {
  const PassageLibrary(this.texts);

  /// Only the Rainbow Passage, for screens given just that text.
  PassageLibrary.only(String rainbow) : texts = {rainbowKey: rainbow};

  /// Built-in id → text.
  final Map<String, String> texts;

  static Future<PassageLibrary> load([AssetBundle? bundle]) async {
    final source = bundle ?? rootBundle;
    return PassageLibrary({
      for (final p in builtInPassages) p.id: await source.loadString(p.asset),
    });
  }

  /// The built-in passages this library has the text of.
  List<Passage> get builtIns => [
    for (final p in builtInPassages)
      if (texts.containsKey(p.id)) p,
  ];

  String get rainbow => texts[rainbowKey] ?? '';
}

/// What a session reads. [id] is the passage itself (`rainbow`, a built-in
/// id or `own:…`), never `daily`.
typedef ChosenPassage = ({String id, String title, String text});

/// The passage [key] stands for on [day]. `daily` gives the same built-in
/// passage all day and the next one tomorrow. A key that no longer exists
/// (a deleted passage of your own) falls back to the Rainbow Passage.
ChosenPassage resolvePassage(
  String key,
  List<OwnPassage> own,
  PassageLibrary library,
  DateTime day,
) {
  ChosenPassage builtIn(Passage p) =>
      (id: p.id, title: p.title, text: library.texts[p.id]!);
  final builtIns = library.builtIns;
  if (key == dailyKey && builtIns.isNotEmpty) {
    final days =
        DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch ~/
        Duration.millisecondsPerDay;
    return builtIn(builtIns[days % builtIns.length]);
  }
  if (key.startsWith(ownPrefix)) {
    for (final p in own) {
      if (p.key == key) return (id: key, title: p.title, text: p.text);
    }
  }
  for (final p in builtIns) {
    if (p.id == key) return builtIn(p);
  }
  return (
    id: rainbowKey,
    title: builtInPassages.first.title,
    text: library.rainbow,
  );
}

/// The passage menu: the built-in passages, your own, then one a day.
List<(String, String)> passageChoices(
  List<OwnPassage> own,
  PassageLibrary library,
) => [
  for (final p in library.builtIns) (p.id, p.title),
  for (final p in own) (p.key, p.title),
  if (library.builtIns.length > 1) (dailyKey, 'New passage each day'),
];

/// Roughly how long [text] takes to read aloud, at about 150 words a minute.
String readingTime(String text) {
  final words = RegExp(r'\S+').allMatches(text).length;
  final minutes = (words / 150).round();
  return minutes < 1 ? 'under a minute' : 'about $minutes min';
}
