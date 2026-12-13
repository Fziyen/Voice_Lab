import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// A raised level for a microphone that hears speech too quietly (some
/// Android phones deliver the unprocessed source at −70 to −60 dBFS, under
/// the engine's −55 dBFS silence gate). Nothing is boosted until the user
/// accepts the offer Live makes when it spots such a microphone.
class InputBoost {
  const InputBoost({
    this.boostDb = 0,
    this.enabled = false,
    this.offerDeclined = false,
  });

  /// The boost Live worked out from the microphone's level, in dB.
  final double boostDb;
  final bool enabled, offerDeclined;

  /// The boost to apply now: 0 unless one is set and switched on.
  double get activeDb => enabled && boostDb > 0 ? boostDb : 0;

  /// Whether Live already offered a boost (accepted or not). Only then does
  /// Settings show the switch, and Live never offers it twice.
  bool get offered => boostDb > 0 || offerDeclined;

  InputBoost copyWith({double? boostDb, bool? enabled, bool? offerDeclined}) =>
      InputBoost(
        boostDb: boostDb ?? this.boostDb,
        enabled: enabled ?? this.enabled,
        offerDeclined: offerDeclined ?? this.offerDeclined,
      );

  String encode() => jsonEncode({
    'boostDb': boostDb,
    'enabled': enabled,
    'offerDeclined': offerDeclined,
  });

  /// Anything unreadable means no boost.
  factory InputBoost.decode(String encoded) {
    try {
      final data = jsonDecode(encoded);
      if (data is! Map) return const InputBoost();
      final db = data['boostDb'];
      return InputBoost(
        boostDb: db is num && db.isFinite && db > 0 && db <= maxDb
            ? db.toDouble()
            : 0,
        enabled: data['enabled'] == true,
        offerDeclined: data['offerDeclined'] == true,
      );
    } on FormatException {
      return const InputBoost();
    }
  }

  static const maxDb = 30.0;
}

abstract interface class InputBoostStore {
  Future<InputBoost> load();
  Future<void> save(InputBoost boost);
}

/// One versioned entry, apart from the main preferences.
class LocalInputBoostStore implements InputBoostStore {
  LocalInputBoostStore({SharedPreferencesAsync? preferences})
    : _preferences = preferences ?? SharedPreferencesAsync();
  final SharedPreferencesAsync _preferences;
  static const key = 'voice_lab.input_boost.v1';

  @override
  Future<InputBoost> load() async {
    final encoded = await _preferences.getString(key);
    return encoded == null ? const InputBoost() : InputBoost.decode(encoded);
  }

  @override
  Future<void> save(InputBoost boost) =>
      _preferences.setString(key, boost.encode());
}

/// Keeps the boost in memory only (tests).
class MemoryInputBoostStore implements InputBoostStore {
  MemoryInputBoostStore([this.value = const InputBoost()]);
  InputBoost value;
  @override
  Future<InputBoost> load() async => value;
  @override
  Future<void> save(InputBoost boost) async => value = boost;
}
