import 'dart:convert';
import 'dart:typed_data';

import '../format.dart';
import '../passphrase.dart';
import 'vault_module.dart';

export 'vault_module.dart' show initVoiceVault;

/// A vault key from a passphrase: Argon2id(UTF-8 passphrase, [salt]), from
/// the same Monocypher compiled to WebAssembly, so a backup's passphrase
/// gives the same key here as on every other platform. Slow on purpose.
VaultKey deriveVaultKey(
  String passphrase,
  List<int> salt, {
  PassphraseCost cost = PassphraseCost.backup,
}) {
  if (!cost.valid) throw ArgumentError('Unsupported passphrase cost');
  if (salt.length < 8 || salt.length > 64) {
    throw ArgumentError('Salt must be 8 to 64 bytes');
  }
  final m = vaultModule;
  final pass = utf8.encode(passphrase);
  final passBytes = pass.isEmpty ? 1 : pass.length;
  final workBytes = cost.memoryKiB * 1024;
  final hash = m.calloc(32);
  final passPtr = m.calloc(passBytes);
  final saltPtr = m.calloc(salt.length);
  final work = m.calloc(workBytes);
  try {
    Uint8List.view(m.buffer, passPtr, pass.length).setAll(0, pass);
    Uint8List.view(m.buffer, saltPtr, salt.length).setAll(0, salt);
    m.callVoid('vv_argon2id', [
      hash,
      32,
      work,
      cost.memoryKiB,
      cost.passes,
      passPtr,
      pass.length,
      saltPtr,
      salt.length,
    ]);
    return VaultKey(Uint8List.fromList(Uint8List.view(m.buffer, hash, 32)));
  } finally {
    m.callVoid('crypto_wipe', [hash, 32]);
    m.callVoid('crypto_wipe', [passPtr, passBytes]);
    m.callVoid('crypto_wipe', [work, workBytes]);
    m.free(hash);
    m.free(passPtr);
    m.free(saltPtr);
    m.free(work);
  }
}
