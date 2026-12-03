// Passphrase key derivation for backups: Argon2id from the vendored
// Monocypher, wrapped so callers pass plain arguments instead of structs.
#include "monocypher.h"

#ifdef _WIN32
#define VV_EXPORT __declspec(dllexport)
#else
#define VV_EXPORT __attribute__((visibility("default"))) __attribute__((used))
#endif

// Writes hash_size bytes of Argon2id(pass, salt) to hash. work_area must hold
// nb_blocks * 1024 bytes; nb_blocks is the memory in KiB (at least 8).
VV_EXPORT void vv_argon2id(uint8_t *hash, uint32_t hash_size, void *work_area,
                           uint32_t nb_blocks, uint32_t nb_passes,
                           const uint8_t *pass, uint32_t pass_size,
                           const uint8_t *salt, uint32_t salt_size) {
  crypto_argon2_config config = {
      CRYPTO_ARGON2_ID, nb_blocks, nb_passes, 1 /* lanes */};
  crypto_argon2_inputs inputs = {pass, salt, pass_size, salt_size};
  crypto_argon2(hash, hash_size, work_area, config, inputs,
                crypto_argon2_no_extras);
}
