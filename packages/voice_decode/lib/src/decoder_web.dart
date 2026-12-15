import 'dart:typed_data';

import 'errors.dart';

/// Browsers have no decoder here yet, as on Windows and Linux: every file is
/// refused, so the app keeps to WAV.
class AudioDecoder {
  AudioDecoder._();

  /// Whether this platform can decode compressed files.
  static bool get available => false;

  /// Throws [DecodeException]: there is no decoder.
  static AudioDecoder open(String path) =>
      throw const DecodeException(DecodeError.unsupported);

  int get rate => throw StateError('Decoder closed');
  int get channels => throw StateError('Decoder closed');
  int? get framesEstimate => null;
  AudioCodec get codec => AudioCodec.other;

  int read(Int16List into) => throw StateError('Decoder closed');

  void close() {}
}
