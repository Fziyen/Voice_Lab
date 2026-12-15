/// Practice reminders as browser notifications. Only the web build uses it.
library;

export 'web/browser_reminders_native.dart'
    if (dart.library.js_interop) 'web/browser_reminders_web.dart';
