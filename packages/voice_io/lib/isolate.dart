/// dart:isolate for Voice Lab: the SDK's own on Android, iOS, macOS, Windows
/// and Linux (this file just re-exports it), and in browsers, which have no
/// isolates, the same API running the work on the page's thread.
library;

export 'dart:isolate' if (dart.library.js_interop) 'src/web/isolate.dart';
