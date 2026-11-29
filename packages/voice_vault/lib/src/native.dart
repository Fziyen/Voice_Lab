// Bindings to the vendored, unmodified Monocypher 4.0.2 (src/monocypher.h).
import 'dart:ffi';

@Native<
  Void Function(
    Pointer<Uint8>,
    Pointer<Uint8>,
    Pointer<Uint8>,
    Pointer<Uint8>,
    Pointer<Uint8>,
    Size,
    Pointer<Uint8>,
    Size,
  )
>(symbol: 'crypto_aead_lock', isLeaf: true)
external void cryptoAeadLock(
  Pointer<Uint8> cipherText,
  Pointer<Uint8> mac,
  Pointer<Uint8> key,
  Pointer<Uint8> nonce,
  Pointer<Uint8> ad,
  int adSize,
  Pointer<Uint8> plainText,
  int textSize,
);

@Native<
  Int32 Function(
    Pointer<Uint8>,
    Pointer<Uint8>,
    Pointer<Uint8>,
    Pointer<Uint8>,
    Pointer<Uint8>,
    Size,
    Pointer<Uint8>,
    Size,
  )
>(symbol: 'crypto_aead_unlock', isLeaf: true)
external int cryptoAeadUnlock(
  Pointer<Uint8> plainText,
  Pointer<Uint8> mac,
  Pointer<Uint8> key,
  Pointer<Uint8> nonce,
  Pointer<Uint8> ad,
  int adSize,
  Pointer<Uint8> cipherText,
  int textSize,
);

@Native<
  Void Function(
    Pointer<Uint8>,
    Size,
    Pointer<Uint8>,
    Size,
    Pointer<Uint8>,
    Size,
  )
>(symbol: 'crypto_blake2b_keyed', isLeaf: true)
external void cryptoBlake2bKeyed(
  Pointer<Uint8> hash,
  int hashSize,
  Pointer<Uint8> key,
  int keySize,
  Pointer<Uint8> message,
  int messageSize,
);

@Native<Void Function(Pointer<Void>, Size)>(symbol: 'crypto_wipe', isLeaf: true)
external void cryptoWipe(Pointer<Void> secret, int size);
