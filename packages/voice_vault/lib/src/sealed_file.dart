import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:ffi/ffi.dart';
import 'native.dart';

/// Sealed file format, version 1.
///
/// ```text
/// header  48 B  "VLSEAL01" | u32 chunk size | u32 reserved (0) | 32 B salt
/// data    n × (16 B tag | ciphertext)   every chunk full except the last
/// end     16 B tag | 8 B ciphertext      u64 total plaintext length
/// ```
///
/// Each file has its own key: BLAKE2b-keyed(recording key,
/// "voice_vault/file/v1" | salt). Chunks are XChaCha20-Poly1305 with nonce
/// u64 chunk index | u8 kind (0 data, 1 end) | zeros, and the header plus the
/// kind byte as associated data. A file key encrypts each (index, kind) at
/// most once, so nonces never repeat. Reordered, truncated, extended or
/// altered chunks, another file's chunks, or a wrong key fail to open.
const sealedMagic = 'VLSEAL01';
const sealedHeaderBytes = 48;
const sealedTagBytes = 16;
const defaultChunkBytes = 16 * 1024;
const _endPlainBytes = 8;
const _endChunkBytes = sealedTagBytes + _endPlainBytes;
const _kindData = 0, _kindEnd = 1;
final _context = ascii.encode('voice_vault/file/v1');

/// A sealed file is missing, damaged, altered, or sealed with another key.
class SealedFileException implements Exception {
  const SealedFileException(this.message);
  final String message;
  @override
  String toString() => 'SealedFileException: $message';
}

/// The 256-bit recording key. Keep it only in memory and the OS key store.
class VaultKey {
  VaultKey(List<int> bytes) : bytes = Uint8List.fromList(bytes) {
    if (bytes.length != 32) throw ArgumentError('A vault key is 32 bytes');
  }
  factory VaultKey.random() {
    final random = Random.secure();
    return VaultKey(List.generate(32, (_) => random.nextInt(256)));
  }
  final Uint8List bytes;
}

/// True when [start] begins with the sealed-file magic.
bool looksSealed(List<int> start) {
  if (start.length < sealedMagic.length) return false;
  for (var i = 0; i < sealedMagic.length; i++) {
    if (start[i] != sealedMagic.codeUnitAt(i)) return false;
  }
  return true;
}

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

/// Per-file key and reusable native buffers. Call [close] when done; a
/// finalizer frees (and wipes) the native memory if it is forgotten.
final class FileCipher implements Finalizable {
  FileCipher._(this.header, this.chunkBytes, VaultKey key) {
    _size = 32 + 24 + sealedHeaderBytes + 1 + sealedTagBytes + chunkBytes * 2;
    _memory = malloc<Uint8>(_size);
    _finalizer.attach(this, _memory.cast(), detach: this);
    _key = _memory;
    _nonce = _memory + 32;
    _ad = _nonce + 24;
    _mac = _ad + sealedHeaderBytes + 1;
    _in = _mac + sealedTagBytes;
    _out = _in + chunkBytes;
    // Derive this file's key from the recording key and the salt.
    final message = malloc<Uint8>(_context.length + 32);
    final master = malloc<Uint8>(32);
    try {
      message.asTypedList(_context.length).setAll(0, _context);
      message
          .asTypedList(_context.length + 32)
          .setAll(_context.length, header.sublist(16, 48));
      master.asTypedList(32).setAll(0, key.bytes);
      cryptoBlake2bKeyed(_key, 32, master, 32, message, _context.length + 32);
    } finally {
      cryptoWipe(master.cast(), 32);
      malloc.free(master);
      malloc.free(message);
    }
    _ad.asTypedList(sealedHeaderBytes).setAll(0, header);
  }

  /// A new file: random salt.
  factory FileCipher.create(
    VaultKey key, {
    int chunkBytes = defaultChunkBytes,
  }) {
    _checkChunk(chunkBytes);
    final header = Uint8List(sealedHeaderBytes);
    header.setAll(0, ascii.encode(sealedMagic));
    ByteData.sublistView(header).setUint32(8, chunkBytes, Endian.little);
    final random = Random.secure();
    for (var i = 16; i < sealedHeaderBytes; i++) {
      header[i] = random.nextInt(256);
    }
    return FileCipher._(header, chunkBytes, key);
  }

  /// An existing file's header.
  factory FileCipher.fromHeader(VaultKey key, List<int> header) {
    if (header.length != sealedHeaderBytes || !looksSealed(header)) {
      throw const SealedFileException('Not a sealed file');
    }
    final h = Uint8List.fromList(header), d = ByteData.sublistView(h);
    final chunk = d.getUint32(8, Endian.little);
    if (d.getUint32(12, Endian.little) != 0) {
      throw const SealedFileException('Unsupported sealed-file version');
    }
    try {
      _checkChunk(chunk);
    } on ArgumentError {
      throw const SealedFileException('Invalid chunk size');
    }
    return FileCipher._(h, chunk, key);
  }

  static void _checkChunk(int bytes) {
    if (bytes < 64 || bytes > 1 << 20) {
      throw ArgumentError('Chunk size must be 64 B to 1 MiB');
    }
  }

  static final _finalizer = NativeFinalizer(malloc.nativeFree);
  final Uint8List header;
  final int chunkBytes;
  late final int _size;
  late final Pointer<Uint8> _memory, _key, _nonce, _ad, _mac, _in, _out;
  bool _closed = false;

  int get stride => sealedTagBytes + chunkBytes;

  void _prepare(int index, int kind) {
    if (_closed) throw StateError('FileCipher is closed');
    final n = _nonce.asTypedList(24)..fillRange(0, 24, 0);
    ByteData.sublistView(n).setUint64(0, index, Endian.little);
    n[8] = kind;
    _ad[sealedHeaderBytes] = kind;
  }

  Uint8List _seal(int index, int kind, List<int> plain) {
    if (plain.length > chunkBytes) throw ArgumentError('Chunk too large');
    _prepare(index, kind);
    _in.asTypedList(plain.length).setAll(0, plain);
    cryptoAeadLock(
      _out,
      _mac,
      _key,
      _nonce,
      _ad,
      sealedHeaderBytes + 1,
      _in,
      plain.length,
    );
    final sealed = Uint8List(sealedTagBytes + plain.length);
    sealed.setAll(0, _mac.asTypedList(sealedTagBytes));
    sealed.setAll(sealedTagBytes, _out.asTypedList(plain.length));
    return sealed;
  }

  Uint8List _open(int index, int kind, List<int> sealed) {
    final n = sealed.length - sealedTagBytes;
    if (n < 0 || n > chunkBytes) {
      throw const SealedFileException('Damaged chunk');
    }
    _prepare(index, kind);
    final bytes = sealed is Uint8List ? sealed : Uint8List.fromList(sealed);
    _mac.asTypedList(sealedTagBytes).setRange(0, sealedTagBytes, bytes);
    _in.asTypedList(n).setRange(0, n, bytes, sealedTagBytes);
    final ok = cryptoAeadUnlock(
      _out,
      _mac,
      _key,
      _nonce,
      _ad,
      sealedHeaderBytes + 1,
      _in,
      n,
    );
    if (ok != 0) {
      throw const SealedFileException(
        'Recording data is damaged or was sealed with another key',
      );
    }
    return Uint8List.fromList(_out.asTypedList(n));
  }

  /// Seals data chunk [index] (at most [chunkBytes]).
  Uint8List sealData(int index, List<int> plain) =>
      _seal(index, _kindData, plain);

  Uint8List openData(int index, List<int> sealed) =>
      _open(index, _kindData, sealed);

  /// The end chunk after [dataChunks] data chunks, holding [length].
  Uint8List sealEnd(int dataChunks, int length) {
    final b = ByteData(_endPlainBytes)..setUint64(0, length, Endian.little);
    return _seal(dataChunks, _kindEnd, b.buffer.asUint8List());
  }

  int openEnd(int dataChunks, List<int> sealed) {
    if (sealed.length != _endChunkBytes) {
      throw const SealedFileException('Damaged end of file');
    }
    final plain = _open(dataChunks, _kindEnd, sealed);
    return ByteData.sublistView(plain).getUint64(0, Endian.little);
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _finalizer.detach(this);
    cryptoWipe(_memory.cast(), _size);
    malloc.free(_memory);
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
  final body = fileLength - sealedHeaderBytes - _endChunkBytes;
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
      file.setPositionSync(offset + fileLength - _endChunkBytes);
      final length = cipher.openEnd(
        layout.dataChunks,
        file.readSync(_endChunkBytes),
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
      Uint8List.sublistView(sealed, sealed.length - _endChunkBytes),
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
        (available > 0 || fileLength == sealedHeaderBytes + _endChunkBytes)) {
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
