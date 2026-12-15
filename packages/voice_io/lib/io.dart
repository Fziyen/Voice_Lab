/// dart:io for Voice Lab: the SDK's own on Android, iOS, macOS, Windows and
/// Linux (this file just re-exports it), and in browsers the same classes
/// over browser storage (call [openFileStorage] first).
library;

export 'dart:io' if (dart.library.js_interop) 'src/web/io.dart';
export 'src/storage_native.dart'
    if (dart.library.js_interop) 'src/web/storage.dart';
