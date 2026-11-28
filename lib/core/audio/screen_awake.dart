import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Keeps the display from sleeping while anything uses the microphone or
/// plays a recording. Each user holds the screen with its own owner object;
/// the screen may sleep again once every owner has released it.
abstract final class ScreenAwake {
  static final _owners = <Object>{};
  static Future<void> _pending = Future.value();

  /// Replaced in tests; defaults to the platform wakelock.
  static Future<void> Function(bool on) apply = _platform;

  static bool get held => _owners.isNotEmpty;

  static void hold(Object owner) {
    if (_owners.add(owner) && _owners.length == 1) _set(true);
  }

  static void release(Object owner) {
    if (_owners.remove(owner) && _owners.isEmpty) _set(false);
  }

  /// Holds the screen while [player] is playing. Cancel the returned
  /// subscription (and [release] the player) when disposing it.
  static StreamSubscription<PlayerState> whilePlaying(AudioPlayer player) =>
      player.onPlayerStateChanged.listen(
        (state) =>
            state == PlayerState.playing ? hold(player) : release(player),
        onError: (Object _) => release(player),
        onDone: () => release(player),
      );

  static void _set(bool on) {
    // Applied in order, so a quick hold/release can't leave it on.
    _pending = _pending.then((_) => apply(on)).catchError((Object _) {});
  }

  static Future<void> _platform(bool on) async {
    try {
      await WakelockPlus.toggle(enable: on);
    } catch (_) {
      // Unsupported platform or test host: audio works without it.
    }
  }
}
