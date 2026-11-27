import 'package:shared_preferences/shared_preferences.dart';
import '../models/voice_preferences.dart';

abstract interface class VoicePreferencesStore {
  Future<VoicePreferences> load();
  Future<void> save(VoicePreferences preferences);
}

/// One versioned settings entry. Never clears unrelated platform preferences.
class LocalVoicePreferencesStore implements VoicePreferencesStore {
  LocalVoicePreferencesStore({SharedPreferencesAsync? preferences})
    : _preferences = preferences ?? SharedPreferencesAsync();
  final SharedPreferencesAsync _preferences;
  static const key = 'voice_lab.preferences.v1';
  @override
  Future<VoicePreferences> load() async {
    final encoded = await _preferences.getString(key);
    return encoded == null
        ? const VoicePreferences()
        : VoicePreferences.decode(encoded);
  }

  @override
  Future<void> save(VoicePreferences preferences) =>
      _preferences.setString(key, preferences.encode());
}
