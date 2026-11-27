import 'package:flutter/foundation.dart';

// Explicit developer opt-in only. Phase names + monotonic time, never PCM,
// measurements, device IDs, paths, pseudonyms or recording metadata.
const _enabled = bool.fromEnvironment('VOICE_LAB_AUDIO_TRACE');
final _traceClock = Stopwatch();
void traceAudioOperation(String phase) {
  if (!_enabled) return;
  if (!_traceClock.isRunning) _traceClock.start();
  debugPrint('AUDIO_PHASE ${_traceClock.elapsedMilliseconds}ms $phase');
}
