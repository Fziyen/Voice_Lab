/// The codec inside the file.
enum AudioCodec { other, pcm, aac, mp3, alac, flac }

enum DecodeError {
  /// Not a file the decoder can read.
  notAudio,

  /// Recognised, but broken.
  damaged,

  /// Missing, or no permission to read it.
  unreadable,

  /// Audio, but there's no decoder for it here (none at all on Windows and
  /// Linux; Apple Lossless on most Android phones).
  unsupported,
  memory,
}

class DecodeException implements Exception {
  const DecodeException(this.error);
  final DecodeError error;

  static DecodeException of(int code) => DecodeException(switch (code) {
    -2 => DecodeError.damaged,
    -3 => DecodeError.unreadable,
    -4 => DecodeError.unsupported,
    -5 => DecodeError.memory,
    _ => DecodeError.notAudio,
  });

  @override
  String toString() => 'DecodeException(${error.name})';
}
