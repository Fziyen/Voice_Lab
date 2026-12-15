/// An audioplayers source for a local file: the file itself on Android, iOS,
/// macOS, Windows and Linux, and in browsers a URL for the bytes in the
/// browser's file storage.
library;

export 'web/playable_source_native.dart'
    if (dart.library.js_interop) 'web/playable_source_web.dart';
