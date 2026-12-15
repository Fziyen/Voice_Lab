import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// Sealed file format, version 1.
///
/// ```text
/// header  48 B  "VLSEAL01" | u32 chunk size | u32 reserved (0) | 32 B salt
/// data    n × (16 B tag | ciphertext)   every chunk full except the last
/// end     16 B tag | 8 B ciphertext      u64 total plaintext length
/// ```
///
/// Each file has its own key: BLAKE2b-keyed(recording key,
/// "voice_vault/file/v1" | salt). Chunks are XChaCha20-Poly1305 with nonce
/// u64 chunk index | u8 kind (0 data, 1 end) | zeros, and the header plus the
/// kind byte as associated data. A file key encrypts each (index, kind) at
/// most once, so nonces never repeat. Reordered, truncated, extended or
/// altered chunks, another file's chunks, or a wrong key fail to open.
const sealedMagic = 'VLSEAL01';
const sealedHeaderBytes = 48;
const sealedTagBytes = 16;
const defaultChunkBytes = 16 * 1024;
const endPlainBytes = 8;
const endChunkBytes = sealedTagBytes + endPlainBytes;
const kindData = 0, kindEnd = 1;
final fileKeyContext = ascii.encode('voice_vault/file/v1');

/// A sealed file is missing, damaged, altered, or sealed with another key.
class SealedFileException implements Exception {
  const SealedFileException(this.message);
  final String message;
  @override
  String toString() => 'SealedFileException: $message';
}

/// The 256-bit recording key. Keep it only in memory and the OS key store.
class VaultKey {
  VaultKey(List<int> bytes) : bytes = Uint8List.fromList(bytes) {
    if (bytes.length != 32) throw ArgumentError('A vault key is 32 bytes');
  }
  factory VaultKey.random() {
    final random = Random.secure();
    return VaultKey(List.generate(32, (_) => random.nextInt(256)));
  }
  final Uint8List bytes;
}

/// True when [start] begins with the sealed-file magic.
bool looksSealed(List<int> start) {
  if (start.length < sealedMagic.length) return false;
  for (var i = 0; i < sealedMagic.length; i++) {
    if (start[i] != sealedMagic.codeUnitAt(i)) return false;
  }
  return true;
}
