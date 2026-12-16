/// What the web version needs before the first frame (nothing on other
/// platforms): see web/web_platform_web.dart.
library;

export 'web/web_platform_native.dart'
    if (dart.library.js_interop) 'web/web_platform_web.dart';
