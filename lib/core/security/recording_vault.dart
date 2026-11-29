import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:voice_vault/voice_vault.dart';

export 'package:voice_vault/voice_vault.dart'
    show VaultKey, SealedFileException;

/// Where the recording key lives between launches.
abstract interface class RecordingKeyStore {
  /// The stored key, or null when none was ever created.
  Future<Uint8List?> read();
  Future<void> write(Uint8List key);
}

/// Android Keystore / Apple Keychain / OS secret store, never backed up.
class SecureRecordingKeyStore implements RecordingKeyStore {
  const SecureRecordingKeyStore();
  static const _name = 'voice_lab_recording_key_v1';
  static const _storage = FlutterSecureStorage(
    // Keystore-wrapped. Never wipe on a read error: that would silently lose
    // the key and with it every recording.
    aOptions: AndroidOptions(resetOnError: false),
    // This device only, readable after the first unlock (so recordings stay
    // usable while the app runs in the background), never synced or backed up.
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
      synchronizable: false,
    ),
    // The login keychain works for local (unsigned) builds too.
    mOptions: MacOsOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
      synchronizable: false,
      usesDataProtectionKeychain: false,
    ),
  );

  @override
  Future<Uint8List?> read() async {
    final value = await _storage.read(key: _name);
    return value == null ? null : base64Decode(value);
  }

  @override
  Future<void> write(Uint8List key) =>
      _storage.write(key: _name, value: base64Encode(key));
}

/// Keeps a key in memory only (tests).
class MemoryRecordingKeyStore implements RecordingKeyStore {
  Uint8List? value;
  @override
  Future<Uint8List?> read() async => value;
  @override
  Future<void> write(Uint8List key) async => value = Uint8List.fromList(key);
}

/// The one key that encrypts every recording, its analysis and its details.
///
/// Created on first use and kept in the OS key store; held in memory only
/// while the app runs. Storage code reads [key], which fails closed (throws)
/// until [load] finished, so nothing can ever be written unencrypted.
class RecordingVault {
  RecordingVault._();
  static VaultKey? _key;
  static Future<VaultKey>? _loading;

  /// The loaded key. Throws if [load] has not completed.
  static VaultKey get key =>
      _key ??
      (throw StateError(
        'Recording key not loaded: recordings cannot be read or written yet.',
      ));

  static bool get isLoaded => _key != null;

  /// Loads the key, creating it on first launch. A failing key store throws
  /// and is retried on the next call; a new key is only ever created when the
  /// store reports that none exists, never after a read error.
  static Future<VaultKey> load([
    RecordingKeyStore store = const SecureRecordingKeyStore(),
  ]) {
    if (_key != null) return Future.value(_key);
    return _loading ??= () async {
      try {
        var bytes = await store.read();
        if (bytes == null) {
          final created = VaultKey.random();
          await store.write(created.bytes);
          bytes = await store.read();
          if (bytes == null || !listEquals(bytes, created.bytes)) {
            throw StateError('The recording key could not be stored securely.');
          }
        }
        if (bytes.length != 32) {
          throw StateError('The stored recording key is damaged.');
        }
        return _key = VaultKey(bytes);
      } finally {
        _loading = null;
      }
    }();
  }

  /// Uses [key] directly (tests and previews).
  @visibleForTesting
  static void useKey(VaultKey? key) {
    _key = key;
    _loading = null;
  }
}
