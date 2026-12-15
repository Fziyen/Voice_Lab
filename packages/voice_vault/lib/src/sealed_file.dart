import 'package:voice_io/io.dart';
import 'dart:math';
import 'dart:typed_data';
import 'file_cipher_ffi.dart'
    if (dart.library.js_interop) 'web/file_cipher_web.dart';
import 'format.dart';

export 'file_cipher_ffi.dart'
    if (dart.library.js_interop) 'web/file_cipher_web.dart'
    show FileCipher;
export 'format.dart'
    show
        SealedFileException,
        VaultKey,
        defaultChunkBytes,
        looksSealed,
        sealedHeaderBytes,
        sealedMagic,
        sealedTagBytes;

/// True when the file at [path] is a sealed file (by its magic).
bool isSealedFile(String path) {
  final file = File(path);
  if (!file.existsSync()) return false;
  final handle = file.openSync();
  try {
    return looksSealed(handle.readSync(sealedMagic.length));
  } finally {
    handle.closeSync();
  }
}

/// Splits a byte stream into sealed chunks; does no IO, so both sync and
/// async writers share it. Emit [header] first, then every list returned.
class SealedChunker {
  SealedChunker(VaultKey key, {int chunkBytes = defaultChunkBytes})
    : _cipher = FileCipher.create(key, chunkBytes: chunkBytes) {
    _buffer = Uint8List(_cipher.chunkBytes);
  }
  final FileCipher _cipher;
  late final Uint8List _buffer;
  int _filled = 0, _chunks = 0, _length = 0;
  bool _finished = false;

  Uint8List get header => _cipher.header;
  int get chunkBytes => _cipher.chunkBytes;

  /// Plaintext bytes accepted so far.
  int get length => _length;

  List<Uint8List> add(List<int> bytes) {
    if (_finished) throw StateError('Sealed stream already finished');
    final out = <Uint8List>[];
    var offset = 0;
    while (offset < bytes.length) {
      final n = min(chunkBytes - _filled, bytes.length - offset);
      _buffer.setRange(_filled, _filled + n, bytes, offset);
      _filled += n;
      offset += n;
      _length += n;
      if (_filled == chunkBytes) {
        out.add(_cipher.sealData(_chunks++, _buffer));
        _filled = 0;
      }
    }
    return out;
  }

  /// Seals any buffered bytes and the end chunk. The stream is complete.
  List<Uint8List> finish() {
    if (_finished) throw StateError('Sealed stream already finished');
    _finished = true;
    final out = <Uint8List>[];
    if (_filled > 0) {
      out.add(
        _cipher.sealData(_chunks++, Uint8List.sublistView(_buffer, 0, _filled)),
      );
      _filled = 0;
    }
    out.add(_cipher.sealEnd(_chunks, _length));
    _buffer.fillRange(0, _buffer.length, 0);
    _cipher.close();
    return out;
  }

  /// Releases native memory without completing the file.
  void abandon() {
    _finished = true;
    _buffer.fillRange(0, _buffer.length, 0);
    _cipher.close();
  }
}

/// Writes a sealed file synchronously (for worker isolates). [prefix] is
/// written first, unencrypted (a container header); readers then open the
/// sealed part with that offset.
class SealedFileWriter {
  SealedFileWriter(
    String path,
    VaultKey key, {
    int chunkBytes = defaultChunkBytes,
    List<int> prefix = const [],
  }) : _file = File(path).openSync(mode: FileMode.write),
       _chunker = SealedChunker(key, chunkBytes: chunkBytes) {
    if (prefix.isNotEmpty) _file.writeFromSync(prefix);
    _file.writeFromSync(_chunker.header);
  }
  final RandomAccessFile _file;
  final SealedChunker _chunker;

  int get length => _chunker.length;

  void add(List<int> bytes) {
    for (final chunk in _chunker.add(bytes)) {
      _file.writeFromSync(chunk);
    }
  }

  void close() {
    try {
      for (final chunk in _chunker.finish()) {
        _file.writeFromSync(chunk);
      }
      _file.flushSync();
    } finally {
      _file.closeSync();
    }
  }

  /// Closes without completing; the file stays unreadable until recovered.
  void abandon() {
    _chunker.abandon();
    _file.closeSync();
  }
}

class _Layout {
  _Layout(this.dataChunks, this.lastBytes, this.length);
  final int dataChunks, lastBytes, length;
}

_Layout _computeLayout(int fileLength, int chunkBytes) {
  final stride = sealedTagBytes + chunkBytes;
  final body = fileLength - sealedHeaderBytes - endChunkBytes;
  if (body < 0) throw const SealedFileException('Incomplete sealed file');
  final full = body ~/ stride, rest = body % stride;
  if (rest == 0) return _Layout(full, 0, full * chunkBytes);
  if (rest <= sealedTagBytes) {
    throw const SealedFileException('Incomplete sealed file');
  }
  final last = rest - sealedTagBytes;
  return _Layout(full + 1, last, full * chunkBytes + last);
}

/// Random-access reader for a complete sealed file, or for the sealed part
/// of a container starting [offset] bytes in.
class SealedFileReader {
  SealedFileReader._(this._file, this._cipher, this._layout, this._offset);

  factory SealedFileReader.open(String path, VaultKey key, {int offset = 0}) {
    if (offset < 0) throw RangeError('Negative offset');
    final file = File(path).openSync();
    FileCipher? cipher;
    try {
      final fileLength = file.lengthSync() - offset;
      if (fileLength < sealedHeaderBytes) {
        throw const SealedFileException('Not a sealed file');
      }
      file.setPositionSync(offset);
      cipher = FileCipher.fromHeader(key, file.readSync(sealedHeaderBytes));
      final layout = _computeLayout(fileLength, cipher.chunkBytes);
      file.setPositionSync(offset + fileLength - endChunkBytes);
      final length = cipher.openEnd(
        layout.dataChunks,
        file.readSync(endChunkBytes),
      );
      if (length != layout.length) {
        throw const SealedFileException('Sealed file length mismatch');
      }
      return SealedFileReader._(file, cipher, layout, offset);
    } catch (_) {
      cipher?.close();
      file.closeSync();
      rethrow;
    }
  }

  final RandomAccessFile _file;
  final FileCipher _cipher;
  final _Layout _layout;
  final int _offset;
  int _cachedIndex = -1;
  Uint8List? _cached;

  /// Plaintext length.
  int get length => _layout.length;

  Uint8List _chunk(int index) {
    if (index == _cachedIndex) return _cached!;
    final last = index == _layout.dataChunks - 1 && _layout.lastBytes > 0;
    final size =
        sealedTagBytes + (last ? _layout.lastBytes : _cipher.chunkBytes);
    _file.setPositionSync(_offset + sealedHeaderBytes + index * _cipher.stride);
    final sealed = _file.readSync(size);
    if (sealed.length != size) {
      throw const SealedFileException('Sealed file changed while reading');
    }
    _cached = _cipher.openData(index, sealed);
    _cachedIndex = index;
    return _cached!;
  }

  /// Plaintext bytes [offset, offset + count), clamped to the end.
  Uint8List read(int offset, int count) {
    if (offset < 0 || count < 0) throw RangeError('Negative read');
    final end = min(length, offset + count);
    if (offset >= end) return Uint8List(0);
    final out = Uint8List(end - offset);
    var at = offset;
    while (at < end) {
      final index = at ~/ _cipher.chunkBytes;
      final chunk = _chunk(index);
      final from = at - index * _cipher.chunkBytes;
      final n = min(chunk.length - from, end - at);
      out.setRange(at - offset, at - offset + n, chunk, from);
      at += n;
    }
    return out;
  }

  Uint8List readAll() => read(0, length);

  void close() {
    _cached = null;
    _cipher.close();
    _file.closeSync();
  }
}

/// Seals [plain] in memory.
Uint8List sealBytes(
  VaultKey key,
  List<int> plain, {
  int chunkBytes = defaultChunkBytes,
}) {
  final chunker = SealedChunker(key, chunkBytes: chunkBytes);
  final out = BytesBuilder(copy: false)..add(chunker.header);
  for (final c in chunker.add(plain)) {
    out.add(c);
  }
  for (final c in chunker.finish()) {
    out.add(c);
  }
  return out.takeBytes();
}

/// Opens bytes made by [sealBytes] (or a whole sealed file).
Uint8List openBytes(VaultKey key, Uint8List sealed) {
  if (sealed.length < sealedHeaderBytes) {
    throw const SealedFileException('Not a sealed file');
  }
  final cipher = FileCipher.fromHeader(
    key,
    Uint8List.sublistView(sealed, 0, sealedHeaderBytes),
  );
  try {
    final layout = _computeLayout(sealed.length, cipher.chunkBytes);
    final length = cipher.openEnd(
      layout.dataChunks,
      Uint8List.sublistView(sealed, sealed.length - endChunkBytes),
    );
    if (length != layout.length) {
      throw const SealedFileException('Sealed data length mismatch');
    }
    final out = Uint8List(length);
    for (var i = 0; i < layout.dataChunks; i++) {
      final start = sealedHeaderBytes + i * cipher.stride;
      final last = i == layout.dataChunks - 1 && layout.lastBytes > 0;
      final size =
          sealedTagBytes + (last ? layout.lastBytes : cipher.chunkBytes);
      out.setAll(
        i * cipher.chunkBytes,
        cipher.openData(i, Uint8List.sublistView(sealed, start, start + size)),
      );
    }
    return out;
  } finally {
    cipher.close();
  }
}

/// Makes an interrupted sealed file readable again: keeps every complete,
/// authentic data chunk, drops a torn tail, and appends a fresh end chunk.
/// A complete file is left unchanged. Returns the readable plaintext length.
int recoverSealedFile(String path, VaultKey key) {
  try {
    final reader = SealedFileReader.open(path, key);
    final length = reader.length;
    reader.close();
    return length;
  } on SealedFileException {
    // Interrupted: repair below.
  }
  final file = File(path).openSync(mode: FileMode.append);
  FileCipher? cipher;
  try {
    final fileLength = file.lengthSync();
    if (fileLength < sealedHeaderBytes) {
      throw const SealedFileException('Not a sealed file');
    }
    file.setPositionSync(0);
    cipher = FileCipher.fromHeader(key, file.readSync(sealedHeaderBytes));
    final stride = cipher.stride;
    final available = (fileLength - sealedHeaderBytes) ~/ stride;
    var good = 0;
    for (; good < available; good++) {
      file.setPositionSync(sealedHeaderBytes + good * stride);
      try {
        cipher.openData(good, file.readSync(stride));
      } on SealedFileException {
        break;
      }
    }
    // A complete first chunk that does not authenticate means another key
    // or real damage, not an interruption: never truncate it away.
    if (good == 0 &&
        (available > 0 || fileLength == sealedHeaderBytes + endChunkBytes)) {
      throw const SealedFileException(
        'Recording data is damaged or was sealed with another key',
      );
    }
    final length = good * cipher.chunkBytes;
    file.truncateSync(sealedHeaderBytes + good * stride);
    file.setPositionSync(sealedHeaderBytes + good * stride);
    file.writeFromSync(cipher.sealEnd(good, length));
    file.flushSync();
    return length;
  } finally {
    cipher?.close();
    file.closeSync();
  }
}
