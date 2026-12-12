import 'package:material_ui/material_ui.dart';

/// Laid-out label text, reused across frames: graphs repaint every frame but
/// their labels rarely change.
TextPainter chartLabel(String value, TextStyle style, TextScaler scaler) {
  final key = (value, style, scaler);
  final hit = _labels.remove(key);
  if (hit != null) return _labels[key] = hit;
  if (_labels.length >= 128) _labels.remove(_labels.keys.first)!.dispose();
  return _labels[key] = TextPainter(
    text: TextSpan(text: value, style: style),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
  )..layout();
}

final _labels = <(String, TextStyle, TextScaler), TextPainter>{};

/// Faint Hz and time labels inside a plot, with no background and never
/// overlapping. Lines in [unlabelled] keep their grid line but get no number.
void paintInsideLabels(
  Canvas canvas,
  Rect area, {
  required List<int> ticks,
  required double Function(double hz) y,
  required List<(String, double)> times,
  required TextStyle style,
  required TextScaler scaler,
  List<Rect> reserved = const [],
  Set<int> unlabelled = const {},
}) {
  final taken = [...reserved];
  TextPainter text(String value) => chartLabel(value, style, scaler);
  bool place(TextPainter p, Offset at) {
    final box = Rect.fromLTWH(at.dx - 3, at.dy - 1, p.width + 6, p.height + 2);
    if (taken.any((r) => r.overlaps(box))) return false;
    p.paint(canvas, at);
    taken.add(box);
    return true;
  }

  // Times first: they anchor the bottom edge, and Hz labels give way.
  for (final (value, at) in times) {
    final caption = text(value);
    final left = (area.left + area.width * at - caption.width * at).clamp(
      area.left + 6,
      area.right - caption.width - 6,
    );
    place(caption, Offset(left, area.bottom - caption.height - 4));
  }
  // Top line first, so the highest values win when space is tight.
  for (final tick in ticks.reversed) {
    if (tick <= 0) continue; // The bottom edge is the time row.
    if (unlabelled.contains(tick)) continue; // Line only, no number.
    final py = y(tick.toDouble());
    final caption = text('$tick Hz');
    // Just above its line, or just below when the line hugs the top.
    var top = py - caption.height - 2;
    if (top < area.top + 2) top = py + 2;
    if (top + caption.height > area.bottom - 2) continue;
    place(caption, Offset(area.left + 6, top));
  }
}

/// The time markers for a graph showing [spanUs] up to [now] (live: −8 s,
/// −4 s, now; replay: recording times). Near the start of a replay the
/// window reaches back before the recording: those markers are left out
/// rather than all reading "0.0 s" in the wrong places.
List<(String, double)> timeMarkers(int now, double spanUs, bool replay) {
  if (!replay) return const [('−8 s', 0.0), ('−4 s', .5), ('now', 1.0)];
  String seconds(double us) => '${(us / 1000000).toStringAsFixed(1)} s';
  return [
    for (final at in const [0.0, .5])
      if (now - spanUs * (1 - at) >= 0) (seconds(now - spanUs * (1 - at)), at),
    (seconds(now.toDouble()), 1.0),
  ];
}
