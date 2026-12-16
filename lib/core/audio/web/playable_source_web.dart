import 'dart:js_interop';

import 'package:audioplayers/audioplayers.dart';
import 'package:voice_io/io.dart';
import 'package:web/web.dart' as web;

final _urls = <String, String>{};

/// A blob URL with the file's current bytes. URLs of files since deleted or
/// replaced are revoked, so their memory goes with them.
Source playableSource(String path) {
  _urls.removeWhere((other, url) {
    final stale = other == path || !File(other).existsSync();
    if (stale) web.URL.revokeObjectURL(url);
    return stale;
  });
  final blob = web.Blob(
    [File(path).readAsBytesSync().toJS].toJS,
    web.BlobPropertyBag(type: 'audio/wav'),
  );
  final url = _urls[path] = web.URL.createObjectURL(blob);
  return UrlSource(url, mimeType: 'audio/wav');
}
