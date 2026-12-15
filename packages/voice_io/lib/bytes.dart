/// 64-bit reads and writes on ByteData that also work in the JavaScript
/// build, which has no getInt64 and friends: there they go through two 32-bit
/// halves, exact up to 2^53. Everywhere else they are ByteData's own methods.
library;

export 'src/bytes_native.dart'
    if (dart.library.js_interop) 'src/web/bytes.dart';
