export 'derive_ffi.dart' if (dart.library.js_interop) 'web/derive_web.dart';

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
