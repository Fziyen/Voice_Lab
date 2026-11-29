import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:voice_vault/voice_vault.dart';

/// Storage helpers for recordings. Everything new is written sealed
/// (encrypted); readers also accept the plain files of older versions until
/// they are migrated.

/// A stored file's bytes, decrypted (or a legacy plain file as it is).
Uint8List readStoredBytesSync(String path, VaultKey key) {
  final bytes = File(path).readAsBytesSync();
  return looksSealed(bytes) ? openBytes(key, bytes) : bytes;
}

Future<Uint8List> readStoredBytes(String path, VaultKey key) async {
  final bytes = await File(path).readAsBytes();
  return looksSealed(bytes) ? openBytes(key, bytes) : bytes;
}

/// Seals [plain] to [path] atomically (temporary file, then rename).
Future<void> writeSealed(String path, VaultKey key, List<int> plain) async {
  final temp = File('$path.pending');
  await temp.writeAsBytes(sealBytes(key, plain), flush: true);
  await temp.rename(path);
}

void writeSealedSync(String path, VaultKey key, List<int> plain) {
  final temp = File('$path.pending');
  temp.writeAsBytesSync(sealBytes(key, plain), flush: true);
  temp.renameSync(path);
}

/// Random access to a stored file, sealed or legacy plain.
abstract class StoredFile {
  factory StoredFile.open(String path, VaultKey key) => isSealedFile(path)
      ? _SealedStoredFile(SealedFileReader.open(path, key))
      : _PlainStoredFile(File(path).openSync());
  int get length;
  Uint8List read(int offset, int count);
  void close();
}

class _SealedStoredFile implements StoredFile {
  _SealedStoredFile(this._reader);
  final SealedFileReader _reader;
  @override
  int get length => _reader.length;
  @override
  Uint8List read(int offset, int count) => _reader.read(offset, count);
  @override
  void close() => _reader.close();
}

class _PlainStoredFile implements StoredFile {
  _PlainStoredFile(this._file) : length = _file.lengthSync();
  final RandomAccessFile _file;
  @override
  final int length;
  @override
  Uint8List read(int offset, int count) {
    final end = min(length, offset + count);
    if (offset >= end) return Uint8List(0);
    _file.setPositionSync(offset);
    return _file.readSync(end - offset);
  }

  @override
  void close() => _file.closeSync();
}

/// Bytes of the canonical 44-byte PCM16 WAV header the app writes.
const wavHeaderBytes = 44;

/// Where the PCM of a legacy plain WAV segment starts and how many whole
/// frames follow (by file length, as interrupted segments have no length).
(int, int) legacySegmentLayout(Uint8List header, int fileLength, int channels) {
  String tag(int at) => String.fromCharCodes(header.sublist(at, at + 4));
  if (header.length < wavHeaderBytes ||
      tag(0) != 'RIFF' ||
      tag(8) != 'WAVE' ||
      tag(36) != 'data') {
    throw const FormatException('Not a supported session segment');
  }
  return (wavHeaderBytes, (fileLength - wavHeaderBytes) ~/ (channels * 2));
}

/// The PCM16 audio of one recording segment: a sealed file of raw
/// interleaved PCM16 (current) or a legacy plain WAV.
class SegmentAudio {
  SegmentAudio._(this._file, this._offset, this.channels, this.frameCount);

  factory SegmentAudio.open(
    String path,
    VaultKey key, {
    required int channels,
  }) {
    final file = StoredFile.open(path, key);
    try {
      if (file is _SealedStoredFile) {
        return SegmentAudio._(file, 0, channels, file.length ~/ (channels * 2));
      }
      final (offset, frames) = legacySegmentLayout(
        file.read(0, wavHeaderBytes),
        file.length,
        channels,
      );
      return SegmentAudio._(file, offset, channels, frames);
    } catch (_) {
      file.close();
      rethrow;
    }
  }

  final StoredFile _file;
  final int _offset, channels, frameCount;
  int framesRead = 0;

  /// Raw interleaved PCM16 of [frames] frames starting at [frame].
  Uint8List readPcm(int frame, int frames) {
    final from = frame.clamp(0, frameCount),
        to = min(frameCount, from + frames);
    return _file.read(
      _offset + from * channels * 2,
      (to - from) * channels * 2,
    );
  }

  /// The next [maxFrames] frames as mono floats (channel mean), like
  /// `PcmWaveReader.readMono`.
  Float32List readMono(int maxFrames) {
    final bytes = readPcm(framesRead, maxFrames);
    final count = bytes.length ~/ (channels * 2);
    final view = ByteData.sublistView(bytes);
    final mono = Float32List(count);
    for (var i = 0; i < count; i++) {
      var sum = 0;
      for (var c = 0; c < channels; c++) {
        sum += view.getInt16((i * channels + c) * 2, Endian.little);
      }
      mono[i] = sum / (channels * 32768.0);
    }
    framesRead += count;
    return mono;
  }

  void close() => _file.close();
}

/// Sample rate, channels and frame count of a PCM16 WAV held in memory.
(int, int, int) wavInfo(Uint8List wav) {
  final d = ByteData.sublistView(wav);
  String tag(int at) => String.fromCharCodes(wav.sublist(at, at + 4));
  if (wav.length < 12 || tag(0) != 'RIFF' || tag(8) != 'WAVE') {
    throw const FormatException('Expected RIFF/WAVE');
  }
  int? rate, channels, dataSize;
  var at = 12;
  while (at + 8 <= wav.length) {
    final size = d.getUint32(at + 4, Endian.little);
    if (tag(at) == 'fmt ' && size >= 16 && at + 24 <= wav.length) {
      if (d.getUint16(at + 8, Endian.little) != 1 ||
          d.getUint16(at + 22, Endian.little) != 16) {
        throw const FormatException('Only PCM16 WAV is supported');
      }
      channels = d.getUint16(at + 10, Endian.little);
      rate = d.getUint32(at + 12, Endian.little);
    } else if (tag(at) == 'data') {
      dataSize = min(size, wav.length - at - 8);
    }
    at += 8 + size + (size & 1);
  }
  if (rate == null || channels == null || channels < 1 || dataSize == null) {
    throw const FormatException('Missing WAV format or data');
  }
  return (rate, channels, dataSize ~/ (channels * 2));
}
