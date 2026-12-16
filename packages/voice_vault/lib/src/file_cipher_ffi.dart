import 'dart:ffi';
import 'dart:math';
import 'dart:typed_data';
import 'dart:convert';
import 'package:ffi/ffi.dart';
import 'format.dart';
import 'native.dart';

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
    final message = malloc<Uint8>(fileKeyContext.length + 32);
    final master = malloc<Uint8>(32);
    try {
      message.asTypedList(fileKeyContext.length).setAll(0, fileKeyContext);
      message
          .asTypedList(fileKeyContext.length + 32)
          .setAll(fileKeyContext.length, header.sublist(16, 48));
      master.asTypedList(32).setAll(0, key.bytes);
      cryptoBlake2bKeyed(
        _key,
        32,
        master,
        32,
        message,
        fileKeyContext.length + 32,
      );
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
      _seal(index, kindData, plain);

  Uint8List openData(int index, List<int> sealed) =>
      _open(index, kindData, sealed);

  /// The end chunk after [dataChunks] data chunks, holding [length].
  Uint8List sealEnd(int dataChunks, int length) {
    final b = ByteData(endPlainBytes)..setUint64(0, length, Endian.little);
    return _seal(dataChunks, kindEnd, b.buffer.asUint8List());
  }

  int openEnd(int dataChunks, List<int> sealed) {
    if (sealed.length != endChunkBytes) {
      throw const SealedFileException('Damaged end of file');
    }
    final plain = _open(dataChunks, kindEnd, sealed);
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
