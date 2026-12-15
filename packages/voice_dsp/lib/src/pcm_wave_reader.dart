import 'package:voice_io/io.dart';
import 'dart:math';
import 'dart:typed_data';

/// Bounded, synchronous reader for an explicit offline file, never a UI isolate.
/// Only little-endian RIFF/WAVE PCM16 is accepted; unsupported encodings fail.
class PcmWaveReader {
  PcmWaveReader._(
    this._file, {
    required this.sampleRate,
    required this.channels,
    required this.frameCount,
    required int dataOffset,
  }) {
    _file.setPositionSync(dataOffset);
  }

  factory PcmWaveReader.open(String path) {
    final file = File(path).openSync();
    try {
      final header = _exact(file, 12);
      if (_tag(header, 0) != 'RIFF' || _tag(header, 8) != 'WAVE') {
        throw const FormatException('Expected little-endian RIFF/WAVE');
      }
      final riffEnd = _u32(header, 4) + 8;
      if (riffEnd < 12 || riffEnd > file.lengthSync()) {
        throw const FormatException('Truncated or invalid RIFF container');
      }
      int? rate, channels, alignment, dataOffset, dataSize;
      var position = 12;
      while (position < riffEnd) {
        if (position + 8 > riffEnd) {
          throw const FormatException('Incomplete WAV chunk header');
        }
        file.setPositionSync(position);
        final chunk = _exact(file, 8);
        final tag = _tag(chunk, 0);
        final size = _u32(chunk, 4);
        final payload = position + 8;
        final next = payload + size + (size & 1);
        if (next > riffEnd) {
          throw const FormatException('WAV chunk exceeds container');
        }
        if (tag == 'fmt ') {
          if (rate != null || size < 16) {
            throw const FormatException('Duplicate or short WAV format chunk');
          }
          final fmt = _exact(file, 16);
          final view = ByteData.sublistView(fmt);
          final encoding = view.getUint16(0, Endian.little);
          channels = view.getUint16(2, Endian.little);
          rate = view.getUint32(4, Endian.little);
          final byteRate = view.getUint32(8, Endian.little);
          alignment = view.getUint16(12, Endian.little);
          final bits = view.getUint16(14, Endian.little);
          if (encoding != 1 || bits != 16) {
            throw const FormatException(
              'Only PCM16 WAV is supported (no float, compressed or extensible WAV)',
            );
          }
          if (channels < 1 ||
              channels > 8 ||
              rate < 8000 ||
              rate > 192000 ||
              alignment != channels * 2 ||
              byteRate != rate * alignment) {
            throw const FormatException('Invalid or unsupported PCM metadata');
          }
        } else if (tag == 'data') {
          if (dataOffset != null) {
            throw const FormatException('Multiple WAV data chunks unsupported');
          }
          dataOffset = payload;
          dataSize = size;
        }
        // Unknown metadata is skipped, not allocated into memory.
        position = next;
      }
      if (rate == null ||
          channels == null ||
          alignment == null ||
          dataOffset == null ||
          dataSize == null ||
          dataSize % alignment != 0) {
        throw const FormatException('Missing format/data or partial PCM frame');
      }
      return PcmWaveReader._(
        file,
        sampleRate: rate,
        channels: channels,
        frameCount: dataSize ~/ alignment,
        dataOffset: dataOffset,
      );
    } catch (_) {
      file.closeSync();
      rethrow;
    }
  }

  final RandomAccessFile _file;
  final int sampleRate, channels, frameCount;
  int framesRead = 0;
  bool _closed = false;

  /// Arithmetic channel mean; no channel assumed to be the sole microphone.
  Float32List readMono(int maxFrames) {
    if (_closed) throw StateError('WAV reader is closed');
    if (maxFrames < 1 || maxFrames > 8192) {
      throw ArgumentError.value(maxFrames, 'maxFrames', 'Must be 1..8192');
    }
    final count = min(maxFrames, frameCount - framesRead);
    final bytes = _exact(_file, count * channels * 2);
    final view = ByteData.sublistView(bytes);
    final mono = Float32List(count);
    for (var i = 0; i < count; i++) {
      var sum = 0;
      for (var channel = 0; channel < channels; channel++) {
        sum += view.getInt16((i * channels + channel) * 2, Endian.little);
      }
      mono[i] = sum / (channels * 32768.0);
    }
    framesRead += count;
    return mono;
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _file.closeSync();
  }

  static Uint8List _exact(RandomAccessFile file, int count) {
    final bytes = Uint8List(count);
    var received = 0;
    while (received < count) {
      final n = file.readIntoSync(bytes, received, count);
      if (n == 0) throw const FormatException('Truncated WAV');
      received += n;
    }
    return bytes;
  }

  static String _tag(Uint8List bytes, int start) =>
      String.fromCharCodes(bytes.sublist(start, start + 4));
  static int _u32(Uint8List bytes, int start) =>
      ByteData.sublistView(bytes).getUint32(start, Endian.little);
}
