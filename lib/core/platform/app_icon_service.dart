import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The launcher icon choices. `standard` is the trans flag icon on the dark
/// tile; `flagLight` is the same on a white tile.
enum AppIcon {
  standard('default', 'Trans flag (dark)', 'assets/app_icons/default.png'),
  flagLight(
    'flag_light',
    'Trans flag (light)',
    'assets/app_icons/flag_light.png',
  ),
  dark('dark', 'Dark', 'assets/app_icons/dark.png'),
  light('light', 'Light', 'assets/app_icons/light.png');

  const AppIcon(this.id, this.label, this.preview);
  final String id, label, preview;

  static AppIcon fromId(String? id) =>
      values.where((v) => v.id == id).firstOrNull ?? standard;
}

/// Changes the home-screen icon. Implemented natively on Android
/// (switching launcher activities) and iOS (alternate icons).
abstract class AppIconService {
  bool get supported;
  Future<AppIcon> current();
  Future<void> set(AppIcon icon);
}

class PlatformAppIconService implements AppIconService {
  static const _channel = MethodChannel('voice_lab/app_icon');

  @override
  bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  Future<AppIcon> current() async =>
      AppIcon.fromId(await _channel.invokeMethod<String>('current'));

  @override
  Future<void> set(AppIcon icon) => _channel.invokeMethod<void>('set', icon.id);
}
