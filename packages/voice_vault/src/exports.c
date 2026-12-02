// Windows DLLs only expose functions marked for export, and the vendored
// Monocypher has no export macro. These linker directives export the functions
// lib/src/native.dart binds, leaving monocypher.c unmodified. Other platforms
// export them by default.
#include "monocypher.h"

#if defined(_MSC_VER)
#pragma comment(linker, "/EXPORT:crypto_aead_lock")
#pragma comment(linker, "/EXPORT:crypto_aead_unlock")
#pragma comment(linker, "/EXPORT:crypto_blake2b_keyed")
#pragma comment(linker, "/EXPORT:crypto_wipe")
#endif
