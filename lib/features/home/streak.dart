import '../practice_sessions/practice_log.dart';

/// Practice days and streaks from the practice log and saved sessions: a
/// day counts once the microphone heard you speak.
class StreakStats {
  StreakStats._(this.days, this.minutes, this.current, this.best, this.today);

  factory StreakStats.from(Iterable<PracticeRecord> records, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final minutes = <DateTime, double>{};
    for (final e in records) {
      final c = e.created.toLocal();
      final day = DateTime(c.year, c.month, c.day);
      minutes[day] = (minutes[day] ?? 0) + e.durationUs / 6e7;
    }
    final days = minutes.keys.toSet();
    // The streak stays alive through today until midnight: it counts back
    // from today if practised, otherwise from yesterday.
    var current = 0;
    var cursor = days.contains(today) ? today : _previous(today);
    while (days.contains(cursor)) {
      current++;
      cursor = _previous(cursor);
    }
    var best = 0, run = 0;
    DateTime? last;
    for (final d in days.toList()..sort()) {
      run = last != null && _previous(d) == last ? run + 1 : 1;
      if (run > best) best = run;
      last = d;
    }
    return StreakStats._(days, minutes, current, best, today);
  }

  /// Calendar days (local midnight) with any practice.
  final Set<DateTime> days;
  final Map<DateTime, double> minutes;
  final int current, best;
  final DateTime today;

  bool practisedToday() => days.contains(today);

  // Calendar arithmetic, not 24-hour steps, so daylight saving can't skip
  // or repeat a day.
  static DateTime _previous(DateTime d) => DateTime(d.year, d.month, d.day - 1);
}
