import 'dart:convert';
import 'dart:math' as math;
import '../../core/models/analysis_frame.dart';
import '../../core/models/resonance.dart';
import '../live_analysis/intonation.dart';
import 'session_setup.dart';

/// What the practice screen shows. [split] puts two views on screen
/// together (see [SplitPane]); it and [reading] are for recording only.
enum SessionDisplay {
  pitch,
  resonance,
  spectrogram,
  all,
  reading,
  split,
  custom;

  /// Can show the reading passage, so it's for recording only.
  bool get showsPassage => this == reading || this == split;

  /// The split-view pane showing the same thing, if there is one.
  SplitPane? get pane => switch (this) {
    reading => SplitPane.reading,
    pitch => SplitPane.pitch,
    resonance => SplitPane.resonance,
    spectrogram => SplitPane.spectrogram,
    _ => null,
  };
}

/// What one side of the split view shows.
enum SplitPane {
  reading('Reading'),
  pitch('Pitch'),
  resonance('Resonance'),
  spectrogram('Spectrogram');

  const SplitPane(this.label);
  final String label;

  /// The full-screen view of the same thing.
  SessionDisplay get display => switch (this) {
    reading => SessionDisplay.reading,
    pitch => SessionDisplay.pitch,
    resonance => SessionDisplay.resonance,
    spectrogram => SessionDisplay.spectrogram,
  };
}

/// The split view's panes: top (or left), then bottom (or right).
typedef SplitPair = (SplitPane, SplitPane);

/// How the split view is arranged in one orientation. Stacked (portrait) and
/// side by side (landscape) each remember their own.
class SplitLayout {
  SplitLayout({
    this.textFirst = false,
    this.graphsFlipped = false,
    this.share = .5,
  });

  /// The passage is on top (or left) instead of at the bottom (or right).
  bool textFirst;

  /// Two graphs sit in reverse menu order.
  bool graphsFlipped;

  /// The share of the space for the pane that comes first in menu order (the
  /// passage, when there is one), wherever it sits.
  double share;

  bool _keepsOrder(SplitPair sorted) =>
      sorted.$1 == SplitPane.reading ? textFirst : !graphsFlipped;

  /// The panes of [pair] as they appear, top (or left) first.
  SplitPair arrange(SplitPair pair) {
    final sorted = sortedSplit(pair);
    return _keepsOrder(sorted) ? sorted : (sorted.$2, sorted.$1);
  }

  /// The top (or left) pane's share of the space.
  double firstShare(SplitPair pair) =>
      _keepsOrder(sortedSplit(pair)) ? share : 1 - share;

  void setFirstShare(SplitPair pair, double value) =>
      share = _keepsOrder(sortedSplit(pair)) ? value : 1 - value;

  /// Each pane takes the other's place, keeping its size.
  void flip(SplitPair pair) => sortedSplit(pair).$1 == SplitPane.reading
      ? textFirst = !textFirst
      : graphsFlipped = !graphsFlipped;

  Map<String, Object> toJson() => {
    'textFirst': textFirst,
    'graphsFlipped': graphsFlipped,
    'share': share,
  };

  /// Null when [json] isn't a saved layout.
  static SplitLayout? fromJson(Object? json) => json is! Map
      ? null
      : SplitLayout(
          textFirst: json['textFirst'] == true,
          graphsFlipped: json['graphsFlipped'] == true,
          share: shareFrom(json['share']),
        );

  /// A saved share, or an even one when it's missing or out of range.
  static double shareFrom(Object? value) => switch (value) {
    final num v when v >= .2 && v <= .8 => v.toDouble(),
    _ => .5,
  };
}

const defaultSplit = (SplitPane.reading, SplitPane.pitch);

/// Every pair of different panes, in menu order.
final splitPairs = [
  for (final a in SplitPane.values)
    for (final b in SplitPane.values)
      if (a.index < b.index) (a, b),
];

/// E.g. "Reading + pitch".
String splitLabel(SplitPair pair) =>
    '${pair.$1.label} + ${pair.$2.label.toLowerCase()}';

/// The same two panes in menu order, whichever is on top.
SplitPair sortedSplit(SplitPair pair) =>
    pair.$1.index < pair.$2.index ? pair : (pair.$2, pair.$1);

/// User-editable UI conventions, not population standards or a gender model.
class PitchCategories {
  const PitchCategories({this.lower = 145, this.upper = 175});
  final double lower, upper;
  bool get valid =>
      lower.isFinite &&
      upper.isFinite &&
      lower >= 65 &&
      upper <= 600 &&
      lower < upper;
  int category(double hz) => hz < lower
      ? 0
      : hz < upper
      ? 1
      : 2;
  Map<String, Object> toJson() => {
    'version': 1,
    'lower_hz': lower,
    'upper_hz': upper,
  };
  factory PitchCategories.fromJson(Map<String, dynamic> value) {
    if (value['version'] != 1) {
      throw const FormatException('Unsupported pitch categories');
    }
    final config = PitchCategories(
      lower: (value['lower_hz'] as num).toDouble(),
      upper: (value['upper_hz'] as num).toDouble(),
    );
    if (!config.valid) throw const FormatException('Invalid pitch categories');
    return config;
  }
}

class SessionSegment {
  const SessionSegment(this.file, this.frames, {this.reset = false});
  final String file;
  final int frames;
  final bool reset;
  Map<String, Object> toJson() => {
    'file': file,
    'frames': frames,
    'reset': reset,
  };
  factory SessionSegment.fromJson(Map<String, dynamic> j) {
    final name = j['file'] as String;
    final frames = j['frames'] as int;
    if (!RegExp(r'^part-\d{6,}\.wav$').hasMatch(name) || frames < 0) {
      throw const FormatException('Unsafe audio segment');
    }
    return SessionSegment(name, frames, reset: j['reset'] as bool);
  }
}

/// What an imported file held, for the note on limited audio.
class ImportSource {
  const ImportSource({required this.format, required this.rate, this.kbps});

  /// wav, aac, mp3, alac, flac, pcm or other.
  final String format;

  /// The file's own sample rate, before any upsampling.
  final int rate;

  /// Average bit rate of a compressed file.
  final int? kbps;

  /// Phone quality (8 kHz or less) or heavily compressed (under 24 kbps):
  /// resonance read from it may be darker or less steady. Measured on
  /// 2026-12-10 (docs/FORMANT_VALIDATION.md, "Compressed recordings").
  bool get limited => rate <= 8000 || (kbps != null && kbps! < 24);

  Map<String, Object> toJson() => {
    'format': format,
    'rate': rate,
    'kbps': ?kbps,
  };

  static ImportSource? fromJson(Object? j) {
    if (j is! Map) return null;
    final format = j['format'], rate = j['rate'], kbps = j['kbps'];
    if (format is! String || rate is! int || rate < 1) return null;
    return ImportSource(
      format: format,
      rate: rate,
      kbps: kbps is int && kbps > 0 ? kbps : null,
    );
  }
}

class PracticeSession {
  const PracticeSession({
    required this.id,
    required this.created,
    required this.rate,
    required this.channels,
    required this.segments,
    required this.categories,
    this.name = 'Practice session',
    this.notes = '',
    this.summary,
    this.engine = dspEngineVersion,
    this.interruption,
    this.imported = false,
    this.setup,
    this.starred = false,
    this.importSource,
  });
  final String id, name, notes, engine;

  /// What the imported file held; null for recordings and older imports.
  final ImportSource? importSource;

  /// Starred in History, to find it again easily.
  final bool starred;

  /// How it was recorded; null for imports and sessions from before 1.2.5.
  final SessionSetup? setup;

  /// Made from an imported audio file rather than recorded in the app.
  final bool imported;
  final String? interruption;
  final DateTime created;
  final int rate, channels;
  final List<SessionSegment> segments;
  final PitchCategories categories;
  final Map<String, dynamic>? summary;
  int get frames => segments.fold(0, (sum, s) => sum + s.frames);
  int get durationUs => frames * 1000000 ~/ rate;
  int get bytes => frames * channels * 2 + segments.length * 44;
  PracticeSession copy({
    List<SessionSegment>? segments,
    String? name,
    String? notes,
    Map<String, dynamic>? summary,
    String? engine,
    String? interruption,
    SessionSetup? setup,
    bool? starred,
  }) => PracticeSession(
    id: id,
    created: created,
    rate: rate,
    channels: channels,
    segments: segments ?? this.segments,
    categories: categories,
    name: name ?? this.name,
    notes: notes ?? this.notes,
    summary: summary ?? this.summary,
    engine: engine ?? this.engine,
    interruption: interruption ?? this.interruption,
    imported: imported,
    setup: setup ?? this.setup,
    starred: starred ?? this.starred,
    importSource: importSource,
  );
  Map<String, Object?> toJson() => {
    'schema': 1,
    'id': id,
    'created': created.toIso8601String(),
    'rate': rate,
    'channels': channels,
    'segments': segments.map((s) => s.toJson()).toList(),
    'categories': categories.toJson(),
    'name': name,
    'notes': notes,
    'engine': engine,
    'interruption': interruption,
    'source': imported ? 'import' : 'recording',
    'setup': ?setup?.toJson(),
    'import_source': ?importSource?.toJson(),
    if (starred) 'starred': true,
    'summary': summary,
    'analysis': {
      'ceiling_hz': 5000,
      'lpc_order': 0,
      'window_ms': 50,
      'hop_ms': 20,
      'pitch_hz': [65, 600],
      'timestamp': 'resampler-compensated window centre; pause time excluded',
      'periodicity_min': .85,
      'median_resolution_hz': .1,
    },
  };
  String encode() => jsonEncode(toJson());
  factory PracticeSession.decode(String text) {
    final j = jsonDecode(text) as Map<String, dynamic>;
    if (j['schema'] != 1 ||
        !RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(j['id'] as String)) {
      throw const FormatException('Unsupported session');
    }
    final rate = j['rate'] as int, channels = j['channels'] as int;
    if (rate < 10000 || rate > 192000 || channels < 1 || channels > 8) {
      throw const FormatException('Invalid capture format');
    }
    return PracticeSession(
      id: j['id'],
      created: DateTime.parse(j['created']),
      rate: rate,
      channels: channels,
      segments: (j['segments'] as List)
          .map((s) => SessionSegment.fromJson(Map<String, dynamic>.from(s)))
          .toList(),
      categories: PitchCategories.fromJson(
        Map<String, dynamic>.from(j['categories']),
      ),
      name: j['name'],
      notes: j['notes'],
      summary: j['summary'] as Map<String, dynamic>?,
      engine: j['engine'],
      interruption: j['interruption'],
      imported: j['source'] == 'import',
      setup: SessionSetup.fromJson(j['setup']),
      starred: j['starred'] == true,
      importSource: ImportSource.fromJson(j['import_source']),
    );
  }
}

/// Unique hop cells, not overlapping 50 ms analysis windows. Clamp each cell to
/// its recording segment and previous cell; never count gaps as voiced time.
class PitchDistribution {
  PitchDistribution(this.categories);
  final PitchCategories categories;
  final durations = <int>[0, 0, 0];
  final histogram = List<int>.filled(5351, 0); // 65..600 at 0.1 Hz
  int lastEnd = 0, formantUs = 0, rows = 0;

  /// Vowel-normalised resonance shift of every voiced formant frame.
  final resonanceFrames = <ResonanceFrame>[];

  /// Every frame's pitch (null when not clearly voiced), for intonation.
  final intonationFrames = <(int, double?)>[];
  double weighted = 0;
  double? minimum, maximum;
  int get voicedUs => durations.fold(0, (a, b) => a + b);

  /// The frame's pitch when it counts as clearly voiced (not silent or
  /// clipped, 65–600 Hz, periodicity at least 0.85), else null.
  static double? clearPitch(AnalysisFrame f) {
    final hz = f.f0;
    if (f.silent ||
        f.clipped ||
        hz == null ||
        !hz.isFinite ||
        hz < 65 ||
        hz > 600 ||
        !f.periodicity.isFinite ||
        f.periodicity < .85) {
      return null;
    }
    return hz;
  }

  void add(AnalysisFrame f, int start, int end) {
    final uniqueStart = math.max(start, lastEnd);
    if (end <= uniqueStart) return;
    lastEnd = end;
    rows++;
    final span = end - uniqueStart;
    final hz = clearPitch(f);
    intonationFrames.add((f.timestampUs, hz));
    if (hz == null) return;
    durations[categories.category(hz)] += span;
    histogram[((hz - 65) * 10).round().clamp(0, 5350)] += span;
    weighted += hz * span;
    minimum = minimum == null ? hz : math.min(minimum!, hz);
    maximum = maximum == null ? hz : math.max(maximum!, hz);
    final fs = f.formants;
    if (fs != null &&
        fs.length == 3 &&
        fs.every((v) => v.isFinite && v > 0 && v < 5000) &&
        fs[0] < fs[1] &&
        fs[1] < fs[2]) {
      formantUs += span;
      resonanceFrames.add((formants: fs, f0: hz));
    }
  }

  double? get median {
    if (voicedUs == 0) return null;
    var count = 0;
    for (var i = 0; i < histogram.length; i++) {
      count += histogram[i];
      if (count * 2 >= voicedUs) return 65 + i / 10;
    }
    return null;
  }

  List<int>? get percentages {
    if (voicedUs < 200000) return null;
    final exact = durations.map((v) => v * 100 / voicedUs).toList();
    final rounded = exact.map((v) => v.floor()).toList();
    final order = [
      0,
      1,
      2,
    ]..sort((a, b) => (exact[b] - rounded[b]).compareTo(exact[a] - rounded[a]));
    final remaining = 100 - rounded.fold(0, (a, b) => a + b);
    for (var i = 0; i < remaining; i++) {
      rounded[order[i]]++;
    }
    return rounded;
  }

  Map<String, dynamic> summary(int durationUs) => {
    'duration_us': durationUs,
    'voiced_us': voicedUs,
    'excluded_us': math.max(0, durationUs - voicedUs),
    'category_us': durations,
    'percentages': percentages,
    'mean_hz': voicedUs == 0 ? null : weighted / voicedUs,
    'median_hz': median,
    'minimum_hz': minimum,
    'maximum_hz': maximum,
    // Key name kept from earlier versions so old sessions still read.
    'experimental_formant_us': formantUs,
    'resonance_shift': Resonance.reading(resonanceFrames),
    'resonance_frames': resonanceFrames.length,
    'resonance_meter': Resonance.version,
    'intonation': Intonation.measureFrames(intonationFrames)?.toJson(),
    'rows': rows,
    'hz_histogram_1': histogram1Hz,
  };

  /// Voiced microseconds per 1 Hz bin; bin `b` holds pitch near `65 + b` Hz.
  List<int> get histogram1Hz {
    final bins = List<int>.filled(536, 0);
    for (var i = 0; i < histogram.length; i++) {
      bins[math.min(535, i ~/ 10)] += histogram[i];
    }
    return bins;
  }
}

/// Share of voiced time below, inside and above a target range, in whole
/// percentages that add up to 100. Null when the session has no 1 Hz
/// histogram (recorded before this was stored) or under 0.2 s of voice.
List<int>? targetRangeShares(
  Map<String, dynamic>? summary,
  double lower,
  double upper,
) {
  final shares = rangeBandShares(summary, lower, upper);
  return shares == null ? null : [shares[0], shares[2], shares[4]];
}

/// Share of voiced time in five bands, low to high: too low, below the
/// range, in the range, above the range and too high, in whole percentages
/// that add up to 100. "Too low" starts under [lowCut] and "too high" over
/// [highCut]; the time between a cut and the range is "below" or "above".
/// Without a cut that band stays 0, so "too low" or "too high" begins right
/// at the range. Null as for [targetRangeShares].
List<int>? rangeBandShares(
  Map<String, dynamic>? summary,
  double lower,
  double upper, {
  double? lowCut,
  double? highCut,
}) {
  final raw = summary?['hz_histogram_1'];
  if (raw is! List ||
      raw.length != 536 ||
      raw.any((v) => v is! int || v < 0) ||
      !(lower < upper)) {
    return null;
  }
  final low = math.min(lowCut ?? lower, lower);
  final high = math.max(highCut ?? upper, upper);
  final bins = raw.cast<int>(), sums = List.filled(5, 0);
  for (var b = 0; b < bins.length; b++) {
    final hz = 65 + b + .5;
    sums[hz < lower
            ? (hz < low ? 0 : 1)
            : hz > upper
            ? (hz > high ? 4 : 3)
            : 2] +=
        bins[b];
  }
  final total = sums.fold(0, (a, b) => a + b);
  if (total < 200000) return null;
  return _wholePercentages(sums, total);
}

/// [sums] as whole percentages of [total] that add up to 100, giving the
/// leftover points to the largest remainders. Empty bands stay 0.
List<int> _wholePercentages(List<int> sums, int total) {
  final exact = [for (final v in sums) v * 100 / total];
  final rounded = [for (final v in exact) v.floor()];
  final order = [for (var i = 0; i < sums.length; i++) i]
    ..sort((a, b) => (exact[b] - rounded[b]).compareTo(exact[a] - rounded[a]));
  final remaining = 100 - rounded.fold(0, (a, b) => a + b);
  for (var i = 0; i < remaining; i++) {
    rounded[order[i]]++;
  }
  return rounded;
}
