/// A path for a file chosen in the system picker: its own path on Android,
/// iOS, macOS, Windows and Linux; in browsers, which only hand over its
/// bytes, a copy in the memory-only temporary folder.
library;

export 'web/picked_file_native.dart'
    if (dart.library.js_interop) 'web/picked_file_web.dart';
