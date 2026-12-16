import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:voice_dsp/voice_dsp.dart';
import 'package:voice_io/io.dart';
import 'package:voice_vault/voice_vault.dart';

/// Loads the files kept in the browser's storage and the WebAssembly engines,
/// and gives path_provider the browser's folders, before the app starts.
Future<void> prepareWebPlatform() async {
  PathProviderPlatform.instance = _BrowserPaths();
  await openFileStorage();
  await Future.wait([initVoiceDsp(), initVoiceVault()]);
}

/// Folders in the browser's file system. Everything below /tmp stays in
/// memory and is gone when the page closes, like a cache.
class _BrowserPaths extends PathProviderPlatform {
  static const _data = '/data';
  static const _temporary = '/tmp/voice_lab';

  @override
  Future<String?> getTemporaryPath() => _folder(_temporary);

  @override
  Future<String?> getApplicationSupportPath() => _folder('$_data/support');

  @override
  Future<String?> getApplicationDocumentsPath() => _folder('$_data/documents');

  @override
  Future<String?> getApplicationCachePath() => _folder(_temporary);

  @override
  Future<String?> getLibraryPath() => _folder('$_data/library');

  Future<String> _folder(String path) async {
    await Directory(path).create(recursive: true);
    return path;
  }
}
