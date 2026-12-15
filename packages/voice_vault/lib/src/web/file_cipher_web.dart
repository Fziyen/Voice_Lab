import 'dart:math';
import 'dart:typed_data';

import 'package:voice_io/bytes.dart';
import 'package:voice_io/wasm.dart';

import '../format.dart';
import 'vault_module.dart';

/// The browser's [FileCipher]: the same vendored Monocypher compiled to
/// WebAssembly, so files sealed here open on every other platform and back.
/// Per-file key and reusable buffers in the module's memory. Call [close]
/// when done; a finalizer frees (and wipes) the memory if it is forgotten.
final class FileCipher {
  FileCipher._(this.header, this.chunkBytes, VaultKey key) : _m = vaultModule {
    _size = 32 + 24 + sealedHeaderBytes + 1 + sealedTagBytes + chunkBytes * 2;
    _memory = _m.calloc(_size);
    _finalizer.attach(this, (_m, _memory, _size), detach: this);
    _key = _memory;
    _nonce = _memory + 32;
    _ad = _nonce + 24;
    _mac = _ad + sealedHeaderBytes + 1;
    _in = _mac + sealedTagBytes;
    _out = _in + chunkBytes;
    // Derive this file's key from the recording key and the salt.
    final messageBytes = fileKeyContext.length + 32;
    final message = _m.calloc(messageBytes);
    final master = _m.calloc(32);
    try {
      _view(message, messageBytes)
        ..setAll(0, fileKeyContext)
        ..setAll(fileKeyContext.length, header.sublist(16, 48));
      _view(master, 32).setAll(0, key.bytes);
      _m.callVoid('crypto_blake2b_keyed', [
        _key,
        32,
        master,
        32,
        message,
        messageBytes,
      ]);
    } finally {
      _m.callVoid('crypto_wipe', [master, 32]);
      _m.free(master);
      _m.free(message);
    }
    _view(_ad, sealedHeaderBytes).setAll(0, header);
  }

  /// A new file: random salt.
  factory FileCipher.create(
    VaultKey key, {
    int chunkBytes = defaultChunkBytes,
  }) {
    _checkChunk(chunkBytes);
    final header = Uint8List(sealedHeaderBytes);
    header.setAll(0, sealedMagic.codeUnits);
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

  static final _finalizer = Finalizer<(WasmModule, int, int)>((memory) {
    final (module, pointer, size) = memory;
    module.callVoid('crypto_wipe', [pointer, size]);
    module.free(pointer);
  });
  final WasmModule _m;
  final Uint8List header;
  final int chunkBytes;
  late final int _size;
  late final int _memory, _key, _nonce, _ad, _mac, _in, _out;
  bool _closed = false;

  int get stride => sealedTagBytes + chunkBytes;

  Uint8List _view(int pointer, int length) =>
      Uint8List.view(_m.buffer, pointer, length);

  void _prepare(int index, int kind) {
    if (_closed) throw StateError('FileCipher is closed');
    final n = _view(_nonce, 24)..fillRange(0, 24, 0);
    ByteData.sublistView(n).writeUint64(0, index, Endian.little);
    n[8] = kind;
    _view(_ad, sealedHeaderBytes + 1)[sealedHeaderBytes] = kind;
  }

  Uint8List _seal(int index, int kind, List<int> plain) {
    if (plain.length > chunkBytes) throw ArgumentError('Chunk too large');
    _prepare(index, kind);
    _view(_in, plain.length).setAll(0, plain);
    _m.callVoid('crypto_aead_lock', [
      _out,
      _mac,
      _key,
      _nonce,
      _ad,
      sealedHeaderBytes + 1,
      _in,
      plain.length,
    ]);
    final sealed = Uint8List(sealedTagBytes + plain.length);
    sealed.setAll(0, _view(_mac, sealedTagBytes));
    sealed.setAll(sealedTagBytes, _view(_out, plain.length));
    return sealed;
  }

  Uint8List _open(int index, int kind, List<int> sealed) {
    final n = sealed.length - sealedTagBytes;
    if (n < 0 || n > chunkBytes) {
      throw const SealedFileException('Damaged chunk');
    }
    _prepare(index, kind);
    final bytes = sealed is Uint8List ? sealed : Uint8List.fromList(sealed);
    _view(_mac, sealedTagBytes).setRange(0, sealedTagBytes, bytes);
    _view(_in, n).setRange(0, n, bytes, sealedTagBytes);
    final ok = _m.callInt('crypto_aead_unlock', [
      _out,
      _mac,
      _key,
      _nonce,
      _ad,
      sealedHeaderBytes + 1,
      _in,
      n,
    ]);
    if (ok != 0) {
      throw const SealedFileException(
        'Recording data is damaged or was sealed with another key',
      );
    }
    return Uint8List.fromList(_view(_out, n));
  }

  /// Seals data chunk [index] (at most [chunkBytes]).
  Uint8List sealData(int index, List<int> plain) =>
      _seal(index, kindData, plain);

  Uint8List openData(int index, List<int> sealed) =>
      _open(index, kindData, sealed);

  /// The end chunk after [dataChunks] data chunks, holding [length].
  Uint8List sealEnd(int dataChunks, int length) {
    final b = ByteData(endPlainBytes)..writeUint64(0, length, Endian.little);
    return _seal(dataChunks, kindEnd, b.buffer.asUint8List());
  }

  int openEnd(int dataChunks, List<int> sealed) {
    if (sealed.length != endChunkBytes) {
      throw const SealedFileException('Damaged end of file');
    }
    final plain = _open(dataChunks, kindEnd, sealed);
    return ByteData.sublistView(plain).readUint64(0, Endian.little);
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _finalizer.detach(this);
    _m.callVoid('crypto_wipe', [_memory, _size]);
    _m.free(_memory);
  }
}
