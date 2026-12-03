import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'native.dart';
import 'sealed_file.dart';

/// Argon2id settings. Memory in KiB; one lane (Monocypher is single-threaded).
class PassphraseCost {
  const PassphraseCost({required this.memoryKiB, required this.passes});
  final int memoryKiB, passes;

  /// Backups: 64 MiB, 3 passes (about a second on a phone), which makes
  /// guessing a passphrase slow and memory-hungry.
  static const backup = PassphraseCost(memoryKiB: 64 * 1024, passes: 3);

  bool get valid =>
      memoryKiB >= 8 && memoryKiB <= 1024 * 1024 && passes >= 1 && passes <= 64;
}

/// A vault key from a passphrase: Argon2id(UTF-8 passphrase, [salt]). The
/// same passphrase, salt and cost always give the same key. Slow on purpose;
/// call it off the UI isolate.
VaultKey deriveVaultKey(
  String passphrase,
  List<int> salt, {
  PassphraseCost cost = PassphraseCost.backup,
}) {
  if (!cost.valid) throw ArgumentError('Unsupported passphrase cost');
  if (salt.length < 8 || salt.length > 64) {
    throw ArgumentError('Salt must be 8 to 64 bytes');
  }
  final pass = utf8.encode(passphrase);
  final hash = malloc<Uint8>(32);
  final passPtr = malloc<Uint8>(pass.isEmpty ? 1 : pass.length);
  final saltPtr = malloc<Uint8>(salt.length);
  final work = malloc<Uint8>(cost.memoryKiB * 1024);
  try {
    passPtr.asTypedList(pass.length).setAll(0, pass);
    saltPtr.asTypedList(salt.length).setAll(0, salt);
    vvArgon2id(
      hash,
      32,
      work.cast(),
      cost.memoryKiB,
      cost.passes,
      passPtr,
      pass.length,
      saltPtr,
      salt.length,
    );
    return VaultKey(Uint8List.fromList(hash.asTypedList(32)));
  } finally {
    cryptoWipe(hash.cast(), 32);
    cryptoWipe(passPtr.cast(), pass.isEmpty ? 1 : pass.length);
    cryptoWipe(work.cast(), cost.memoryKiB * 1024);
    malloc.free(hash);
    malloc.free(passPtr);
    malloc.free(saltPtr);
    malloc.free(work);
  }
}
