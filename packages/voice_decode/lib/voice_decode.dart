/// Decodes compressed audio files to 16-bit PCM with the system's own
/// decoders: AudioToolbox on iOS and macOS, MediaCodec on Android. Windows
/// and Linux have no decoder yet ([AudioDecoder.available] is false).
library;

import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'src/native.dart';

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

/// An open file. Read it to the end (or stop early), then [close] it.
class AudioDecoder {
  AudioDecoder._(
    this._handle,
    this.rate,
    this.channels,
    this.framesEstimate,
    this.codec,
  );

  /// Whether this platform can decode compressed files.
  static bool get available =>
      Platform.isIOS || Platform.isMacOS || Platform.isAndroid;

  /// Opens the file at [path]; throws [DecodeException].
  static AudioDecoder open(String path) {
    final out = calloc<Pointer<Void>>();
    final info = calloc<Int32>(3);
    final frames = calloc<Int64>();
    final utf8Path = path.toNativeUtf8();
    try {
      final code = vdecOpen(utf8Path, out);
      if (code != 0) throw DecodeException.of(code);
      final handle = out.value;
      vdecInfo(handle, info, info + 1, frames, info + 2);
      return AudioDecoder._(
        handle,
        info[0],
        info[1],
        frames.value > 0 ? frames.value : null,
        AudioCodec.values[info[2].clamp(0, AudioCodec.values.length - 1)],
      );
    } finally {
      calloc.free(utf8Path);
      calloc.free(frames);
      calloc.free(info);
      calloc.free(out);
    }
  }

  Pointer<Void> _handle;
  Pointer<Int16> _buffer = nullptr;
  int _capacity = 0;

  /// Decoded sample rate and channel count.
  final int rate, channels;

  /// Expected length in frames at [rate], when the file says.
  final int? framesEstimate;
  final AudioCodec codec;

  /// Decodes up to `into.length ~/ channels` frames into [into]. Returns the
  /// number of frames, 0 at the end; throws [DecodeException].
  int read(Int16List into) {
    if (_handle == nullptr) throw StateError('Decoder closed');
    final frames = into.length ~/ channels;
    if (frames == 0) return 0;
    if (_capacity < frames * channels) {
      if (_buffer != nullptr) calloc.free(_buffer);
      _buffer = calloc<Int16>(frames * channels);
      _capacity = frames * channels;
    }
    final n = vdecRead(_handle, _buffer, frames);
    if (n < 0) throw DecodeException.of(n);
    into.setRange(0, n * channels, _buffer.asTypedList(n * channels));
    return n;
  }

  void close() {
    if (_handle != nullptr) vdecClose(_handle);
    _handle = nullptr;
    if (_buffer != nullptr) calloc.free(_buffer);
    _buffer = nullptr;
    _capacity = 0;
  }
}
