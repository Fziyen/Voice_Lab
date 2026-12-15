import 'dart:async';
import 'dart:typed_data';

import 'package:voice_io/io.dart';
import 'package:voice_vault/voice_vault.dart';

import '../../core/security/recording_vault.dart';
import 'session_models.dart';

Uint8List waveHeader(int rate, int channels, int length) {
  final b = Uint8List(44), d = ByteData.sublistView(b);
  void tag(int offset, String value) =>
      b.setRange(offset, offset + value.length, value.codeUnits);
  tag(0, 'RIFF');
  d.setUint32(4, length + 36, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  d.setUint32(16, 16, Endian.little);
  d.setUint16(20, 1, Endian.little);
  d.setUint16(22, channels, Endian.little);
  d.setUint32(24, rate, Endian.little);
  d.setUint32(28, rate * channels * 2, Endian.little);
  d.setUint16(32, channels * 2, Endian.little);
  d.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  d.setUint32(40, length, Endian.little);
  return b;
}

/// Lossless PCM16, streamed to sealed (encrypted) segment files: raw
/// interleaved samples, encrypted in 16 KiB chunks as they arrive, so no
/// unencrypted audio ever reaches storage and a crash loses at most the last
/// chunk. No time limit; segments roll well below 4 GiB. Bounded pending bytes
/// fail closed, never silently drop recording samples. Async file IO does not
/// block rendering.
class StreamingSessionWriter {
  StreamingSessionWriter(
    this.directory,
    this.rate,
    this.channels, {
    this.segmentBytes = 256 * 1024 * 1024,
    this.queueBytes = 2 * 1024 * 1024,
    this.onFailure,
    VaultKey? key,
  }) : _key = key ?? RecordingVault.key;
  final Directory directory;
  final int rate, channels, segmentBytes, queueBytes;
  final void Function(Object)? onFailure;
  final VaultKey _key;
  final segments = <SessionSegment>[];
  RandomAccessFile? _file;
  SealedChunker? _chunker;
  int _bytes = 0, _pending = 0, frames = 0, _tailLength = 0;
  late final _tail = Uint8List(channels * 2);
  bool _closed = false, _reset = true;
  Object? failure;
  Future<void> _chain = Future.value();
  Future<void> _finalizations = Future.value();
  Future<void>? _closeFuture;
  int get pendingBytes => _pending;
  void add(Uint8List pcm) {
    if (_closed || failure != null) return;
    if (_pending + pcm.length > queueBytes) {
      _fail(
        StateError(
          'Recording storage cannot keep up; stopped without silently dropping samples.',
        ),
      );
      return;
    }
    final owned = Uint8List.fromList(pcm);
    _pending += owned.length;
    _chain = _chain.then((_) async {
      try {
        if (failure == null) await _write(owned);
      } catch (e) {
        _fail(e);
      } finally {
        _pending -= owned.length;
      }
    });
  }

  void _fail(Object e) {
    if (failure != null) return;
    failure = e;
    onFailure?.call(e);
  }

  Future<void> _open() async {
    final name = 'part-${segments.length.toString().padLeft(6, '0')}.wav';
    _file = await File('${directory.path}/$name').open(mode: FileMode.write);
    _chunker = SealedChunker(_key);
    await _file!.writeFrom(_chunker!.header);
    _bytes = 0;
  }

  Future<void> _write(Uint8List pcm) async {
    final alignment = channels * 2;
    if (segmentBytes < alignment || segmentBytes > 0xffff0000) {
      throw ArgumentError('Unsafe WAV segment capacity');
    }
    var offset = 0;
    if (_tailLength > 0) {
      final n = (alignment - _tailLength).clamp(0, pcm.length);
      _tail.setRange(_tailLength, _tailLength + n, pcm);
      _tailLength += n;
      offset += n;
      if (_tailLength < alignment) return;
      await _completeFrames(_tail);
      _tailLength = 0;
    }
    final end = offset + (pcm.length - offset) ~/ alignment * alignment;
    if (end > offset) {
      await _completeFrames(Uint8List.sublistView(pcm, offset, end));
    }
    _tailLength = pcm.length - end;
    if (_tailLength > 0) _tail.setRange(0, _tailLength, pcm, end);
  }

  Future<void> _completeFrames(Uint8List pcm) async {
    final alignment = channels * 2,
        limit = segmentBytes ~/ (channels * 2) * channels * 2;
    var offset = 0;
    while (offset < pcm.length) {
      if (_file == null) await _open();
      final n = (limit - _bytes).clamp(0, pcm.length - offset);
      for (final chunk in _chunker!.add(
        Uint8List.sublistView(pcm, offset, offset + n),
      )) {
        await _file!.writeFrom(chunk);
      }
      _bytes += n;
      frames += n ~/ alignment;
      offset += n;
      if (_bytes == limit) await _finishPart();
    }
  }

  Future<void> _finishPart() async {
    final file = _file, chunker = _chunker;
    if (file == null || chunker == null) return;
    _file = null;
    _chunker = null;
    try {
      for (final chunk in chunker.finish()) {
        await file.writeFrom(chunk);
      }
      await file.flush();
      segments.add(
        SessionSegment(
          'part-${segments.length.toString().padLeft(6, '0')}.wav',
          _bytes ~/ (channels * 2),
          reset: _reset,
        ),
      );
      _reset = false;
    } finally {
      await file.close();
    }
  }

  Future<void> drain() => _chain;
  Future<void> pause() {
    final next = _finalizations.then((_) async {
      await _chain;
      await _finishPart();
      _reset = true;
      if (_tailLength != 0) {
        _tailLength = 0;
        _fail(const FormatException('Incomplete PCM frame at interruption'));
      }
    });
    _finalizations = next.catchError((Object _) {});
    return next;
  }

  Future<void> close() {
    if (_closeFuture != null) return _closeFuture!;
    _closed = true;
    return _closeFuture = pause();
  }
}
