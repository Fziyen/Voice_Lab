import 'package:shared_preferences/shared_preferences.dart';

import '../practice_sessions/session_repository.dart';
import 'self_comparison.dart' show comparableSessions;

/// Once a week, Home suggests hearing a recent session next to one from
/// about a month earlier, in Listen side by side.
class ListenBack {
  const ListenBack(this.recent, this.earlier);
  final SessionEntry recent, earlier;

  static const near = Duration(days: 21), far = Duration(days: 45);

  int get weeksApart =>
      (recent.session!.created.difference(earlier.session!.created).inDays / 7)
          .round();

  /// The newest saved session from the last seven days (a reading if there
  /// is one) and the one 21–45 days before it that's closest to four weeks,
  /// preferring one recorded the same way. Null when there's no such pair.
  static ListenBack? find(List<SessionEntry> entries, DateTime now) {
    final list = comparableSessions(entries);
    final week = [
      for (final e in list)
        if (now.difference(e.session!.created) < const Duration(days: 7) &&
            !e.session!.created.isAfter(now))
          e,
    ];
    if (week.isEmpty) return null;
    final readings = [
      for (final e in week)
        if (e.session!.setup?.passage != null) e,
    ];
    final recent = (readings.isEmpty ? week : readings).last;
    final at = recent.session!.created;
    final setup = recent.session!.setup;
    // 0: same passage (or both without one), 1: can't tell, 2: different.
    int rank(SessionEntry e) {
      final other = e.session!.setup;
      if (setup == null || other == null) return 1;
      return setup.passage == other.passage ? 0 : 2;
    }

    int distance(SessionEntry e) =>
        (at.difference(e.session!.created).inHours - 28 * 24).abs();
    final earlier = [
      for (final e in list)
        if (at.difference(e.session!.created) >= near &&
            at.difference(e.session!.created) <= far)
          e,
    ];
    if (earlier.isEmpty) return null;
    earlier.sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      return r != 0 ? r : distance(a).compareTo(distance(b));
    });
    return ListenBack(recent, earlier.first);
  }
}

/// Which week the listen-back suggestion was last answered (opened or put
/// off), so it shows at most once a week.
class ListenBackLog {
  ListenBackLog({this.read, this.write});
  final Future<String?> Function()? read;
  final Future<void> Function(String)? write;
  static const key = 'voice_lab.listen_back.week';

  /// The Monday that starts [t]'s week, as yyyy-mm-dd.
  static String week(DateTime t) {
    final l = t.toLocal();
    final monday = DateTime(l.year, l.month, l.day - (l.weekday - 1));
    return '${monday.year}-${monday.month.toString().padLeft(2, '0')}-${monday.day.toString().padLeft(2, '0')}';
  }

  /// Never throws: an unreadable value counts as not answered.
  Future<bool> answered(DateTime now) async {
    try {
      final v = read != null
          ? await read!()
          : await SharedPreferencesAsync().getString(key);
      return v == week(now);
    } catch (_) {
      return false;
    }
  }

  Future<void> markAnswered(DateTime now) async {
    try {
      final v = week(now);
      await (write != null
          ? write!(v)
          : SharedPreferencesAsync().setString(key, v));
    } catch (_) {
      // At worst the suggestion shows again this week.
    }
  }
}
