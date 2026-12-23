import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Updates for the Mac and Windows downloads. The platform side (Sparkle and
/// WinSparkle) reads the list of versions on voicelab.site, shows what's new
/// and installs it. Phones update through their stores, and the browser
/// version with the website.
///
/// Nothing goes online until the user agrees to automatic checks or presses
/// "Check for updates".
class AppUpdates extends ChangeNotifier {
  AppUpdates({
    SharedPreferencesAsync? preferences,
    MethodChannel channel = const MethodChannel('voice_lab/updates'),
    DateTime Function() now = DateTime.now,
  }) : _preferences = preferences ?? SharedPreferencesAsync(),
       _channel = channel,
       _now = now;

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.windows);

  final SharedPreferencesAsync _preferences;
  final MethodChannel _channel;
  final DateTime Function() _now;
  static const key = 'voice_lab.updates.v1';
  static const _interval = Duration(days: 1);

  bool _loaded = false, _disposed = false;
  bool? _automatic;
  DateTime? _checked;

  /// Whether to look for updates when Voice Lab opens.
  bool get automatic => _automatic ?? false;

  /// The user hasn't said yet whether to look for updates automatically.
  bool get undecided => _loaded && _automatic == null;

  /// Reads the choice and, if the user agreed, looks for an update, at most
  /// once a day. Only at launch, so its window never opens over a recording.
  Future<void> start() async {
    try {
      final encoded = await _preferences.getString(key);
      final data = encoded == null ? null : jsonDecode(encoded);
      if (data is Map) {
        if (data['automatic'] case final bool value) _automatic ??= value;
        if (data['checked'] case final String time) {
          _checked = DateTime.tryParse(time);
        }
      }
    } catch (_) {
      // Unreadable: ask again rather than going online without a yes.
    }
    _loaded = true;
    _changed();
    if (automatic && _due) await _quietly();
  }

  /// A clock that was set back counts as due, or checks could stop for good.
  bool get _due {
    final last = _checked;
    if (last == null) return true;
    final since = _now().difference(last);
    return since.isNegative || since >= _interval;
  }

  Future<void> setAutomatic(bool value) async {
    _automatic = value;
    _changed();
    await _save();
    if (value) await _quietly();
  }

  /// Looks for an update and shows the result, also when there is none.
  /// False if the updater couldn't start.
  Future<bool> check() => _check(quietly: false);

  Future<void> _quietly() => _check(quietly: true);

  Future<bool> _check({required bool quietly}) async {
    try {
      await _channel.invokeMethod<void>('check', quietly);
    } catch (_) {
      return false;
    }
    _checked = _now();
    await _save();
    return true;
  }

  Future<void> _save() async {
    try {
      await _preferences.setString(
        key,
        jsonEncode({
          'automatic': ?_automatic,
          'checked': ?_checked?.toUtc().toIso8601String(),
        }),
      );
    } catch (_) {
      // Not saved: the choice holds until Voice Lab closes, then it asks again.
    }
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
