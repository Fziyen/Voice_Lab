import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// One finished practice recording: when it started and how long it was.
/// Holds no audio or measurements, only what the streak and weekly minutes
/// need, so practice counts even when a recording is discarded.
class PracticeRecord {
  const PracticeRecord(this.id, this.created, this.durationUs);
  final String id;
  final DateTime created;
  final int durationUs;
}

/// Small local log of practice days (saved or not). Entries older than
/// [keepDays] are pruned on every write.
class PracticeLog {
  PracticeLog({this.read, this.write});
  final Future<String?> Function()? read;
  final Future<void> Function(String)? write;
  static const key = 'voice_lab.practice_log.v1';
  static const keepDays = 400;
  static Future<void> _pending = Future.value();

  /// Completes once every write started so far has finished (or failed).
  static Future<void> get idle => _pending.catchError((Object _) {});

  /// Whether any practice was recorded on [now]'s calendar day.
  Future<bool> practisedOn(DateTime now) async {
    await idle;
    return (await load()).any((e) {
      final t = e.created.toLocal();
      return t.year == now.year && t.month == now.month && t.day == now.day;
    });
  }

  Future<String?> _read() =>
      read != null ? read!() : SharedPreferencesAsync().getString(key);
  Future<void> _write(String value) => write != null
      ? write!(value)
      : SharedPreferencesAsync().setString(key, value);

  /// Never throws: an unreadable log counts as empty.
  Future<List<PracticeRecord>> load() async {
    try {
      return _decode(await _read());
    } catch (_) {
      return const [];
    }
  }

  /// Adds or replaces the entry for [id]. Writes are serialised.
  Future<void> record(
    String id,
    DateTime created,
    int durationUs, {
    DateTime? now,
  }) {
    final next = _pending.catchError((Object _) {}).then((_) async {
      final cutoff = (now ?? DateTime.now()).subtract(
        const Duration(days: keepDays),
      );
      final entries = {
        for (final e in await load())
          if (e.created.isAfter(cutoff)) e.id: e,
      };
      entries[id] = PracticeRecord(id, created, durationUs);
      await _write(
        jsonEncode({
          'version': 1,
          'entries': [
            for (final e in entries.values)
              {
                'id': e.id,
                'created': e.created.toUtc().toIso8601String(),
                'us': e.durationUs,
              },
          ],
        }),
      );
    });
    _pending = next;
    return next;
  }

  static List<PracticeRecord> _decode(String? encoded) {
    if (encoded == null) return const [];
    final data = jsonDecode(encoded);
    if (data is! Map || data['version'] != 1 || data['entries'] is! List) {
      return const [];
    }
    final out = <PracticeRecord>[];
    for (final e in data['entries'] as List) {
      if (e is! Map) continue;
      final id = e['id'], created = e['created'], us = e['us'];
      final when = created is String ? DateTime.tryParse(created) : null;
      if (id is String && when != null && us is int && us >= 0) {
        out.add(PracticeRecord(id, when, us));
      }
    }
    return out;
  }
}
