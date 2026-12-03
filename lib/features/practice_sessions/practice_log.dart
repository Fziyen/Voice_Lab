import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A practice entry's start and length, for the streak and weekly minutes;
/// no audio or measurements. A day you only spoke into the microphone has
/// an entry with no length.
class PracticeRecord {
  const PracticeRecord(this.id, this.created, this.durationUs);
  final String id;
  final DateTime created;
  final int durationUs;
}

/// Small local log of practice days: recordings (saved or not), routines
/// and days the microphone heard you speak. Entries older than [keepDays]
/// are pruned on every write.
class PracticeLog {
  PracticeLog({this.read, this.write});
  final Future<String?> Function()? read;
  final Future<void> Function(String)? write;
  static const key = 'voice_lab.practice_log.v1';
  static const keepDays = 400;
  static Future<void> _pending = Future.value();

  /// Completes once every write started so far has finished (or failed).
  static Future<void> get idle => _pending.catchError((Object _) {});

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

  /// Changes after every write, so Home and reminders can follow.
  static final recorded = ValueNotifier<int>(0);

  /// [t]'s local calendar day as yyyy-mm-dd.
  static String dayKey(DateTime t) {
    final l = t.toLocal();
    return '${l.year}-${l.month.toString().padLeft(2, '0')}-${l.day.toString().padLeft(2, '0')}';
  }

  /// Counts [when]'s day toward the streak because the microphone heard you
  /// speak; adds no minutes. One entry per day, kept from the first time.
  Future<void> markSpoke(DateTime when) =>
      record('voice-${dayKey(when)}', when, 0, keepExisting: true);

  /// Adds or replaces the entry for [id] (or, with [keepExisting], leaves an
  /// existing one). Writes are serialised.
  Future<void> record(
    String id,
    DateTime created,
    int durationUs, {
    DateTime? now,
    bool keepExisting = false,
  }) {
    final next = _pending.catchError((Object _) {}).then((_) async {
      final cutoff = (now ?? DateTime.now()).subtract(
        const Duration(days: keepDays),
      );
      final entries = {
        for (final e in await load())
          if (e.created.isAfter(cutoff)) e.id: e,
      };
      if (keepExisting && entries.containsKey(id)) return;
      entries[id] = PracticeRecord(id, created, durationUs);
      await _write(_encode(entries.values));
      recorded.value++;
    });
    _pending = next;
    return next;
  }

  /// The raw stored log (for backups), or null when there is none.
  Future<String?> raw() async {
    await idle;
    return _read();
  }

  /// Adds the entries of another device's log (from a backup) that this one
  /// doesn't have; existing entries win. Returns how many were added.
  Future<int> merge(String encoded, {DateTime? now}) {
    var added = 0;
    final next = _pending.catchError((Object _) {}).then((_) async {
      final cutoff = (now ?? DateTime.now()).subtract(
        const Duration(days: keepDays),
      );
      final entries = {for (final e in await load()) e.id: e};
      for (final e in _decode(encoded)) {
        if (e.created.isAfter(cutoff) && !entries.containsKey(e.id)) {
          entries[e.id] = e;
          added++;
        }
      }
      if (added > 0) {
        await _write(_encode(entries.values));
        recorded.value++;
      }
    });
    _pending = next;
    return next.then((_) => added);
  }

  static String _encode(Iterable<PracticeRecord> entries) => jsonEncode({
    'version': 1,
    'entries': [
      for (final e in entries)
        {
          'id': e.id,
          'created': e.created.toUtc().toIso8601String(),
          'us': e.durationUs,
        },
    ],
  });

  static List<PracticeRecord> _decode(String? encoded) {
    if (encoded == null) return const [];
    final Object? data;
    try {
      data = jsonDecode(encoded);
    } on FormatException {
      return const [];
    }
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
