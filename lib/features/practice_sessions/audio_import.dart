import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:voice_decode/voice_decode.dart';
import 'package:voice_io/bytes.dart';
import 'package:voice_io/io.dart';
import 'package:voice_io/isolate.dart';
import 'package:voice_vault/voice_vault.dart';

import 'session_analysis.dart' show AnalysisCancellation, AnalysisCancelled;
import 'session_models.dart';

/// A file the app can't import, with a message for the user.
class AudioImportException implements Exception {
  const AudioImportException(this.message, {this.decoderMayRead = false});
  final String message;

  /// A WAV the WAV reader can't handle (compressed inside, RF64) that the
  /// system decoder may still read.
  final bool decoderMayRead;
  @override
  String toString() => message;
}

class WavFormat {
  const WavFormat({
    required this.rate,
    required this.channels,
    required this.bits,
    required this.float,
    required this.dataOffset,
    required this.dataBytes,
  });
  final int rate, channels, bits, dataOffset, dataBytes;
  final bool float;
  int get blockAlign => channels * bits ~/ 8;
  int get frames => dataBytes ~/ blockAlign;
}

const _formatPcm = 1, _formatFloat = 3, _formatExtensible = 0xfffe;

/// Reads the chunks of a RIFF/WAVE file: PCM 8/16/24/32-bit, IEEE float
/// 32/64-bit, and WAVE_FORMAT_EXTENSIBLE carrying either, 1–8 channels,
/// 8–192 kHz. Unknown chunks (LIST, bext, cue…) are skipped; a data size of
/// 0 or 0xFFFFFFFF (streamed recorders) means "to the end of the file".
WavFormat probeWav(RandomAccessFile file) {
  final length = file.lengthSync();
  file.setPositionSync(0);
  final head = file.readSync(12);
  String tag(List<int> b, int at) =>
      String.fromCharCodes(b.sublist(at, at + 4));
  if (head.length < 12 || tag(head, 8) != 'WAVE') {
    throw const AudioImportException('This isn’t a WAV file.');
  }
  if (tag(head, 0) == 'RF64') {
    throw const AudioImportException(
      'Very large (RF64) WAV files aren’t supported yet.',
      decoderMayRead: true,
    );
  }
  if (tag(head, 0) != 'RIFF') {
    throw const AudioImportException('This isn’t a WAV file.');
  }
  int? format, channels, rate, bits, dataOffset, dataBytes;
  var at = 12;
  while (at + 8 <= length) {
    file.setPositionSync(at);
    final chunk = file.readSync(8);
    final id = tag(chunk, 0);
    final size = ByteData.sublistView(chunk).getUint32(4, Endian.little);
    final body = at + 8;
    if (id == 'fmt ') {
      if (size < 16) {
        throw const AudioImportException('This WAV file is damaged.');
      }
      file.setPositionSync(body);
      final fmt = ByteData.sublistView(file.readSync(math.min(size, 40)));
      format = fmt.getUint16(0, Endian.little);
      channels = fmt.getUint16(2, Endian.little);
      rate = fmt.getUint32(4, Endian.little);
      bits = fmt.getUint16(14, Endian.little);
      if (format == _formatExtensible) {
        if (fmt.lengthInBytes < 26) {
          throw const AudioImportException('This WAV file is damaged.');
        }
        // The sub-format GUID starts with the actual format code.
        format = fmt.getUint16(24, Endian.little);
      }
    } else if (id == 'data') {
      dataOffset = body;
      final rest = length - body;
      dataBytes = size == 0 || size == 0xffffffff || size > rest ? rest : size;
      if (format != null) break; // Everything needed is known.
    }
    at = body + size + (size & 1);
    if (size == 0xffffffff) break;
  }
  if (format == null || channels == null || rate == null || bits == null) {
    throw const AudioImportException('This WAV file has no audio format.');
  }
  if (dataOffset == null || dataBytes == null) {
    throw const AudioImportException('This WAV file has no audio.');
  }
  final float = format == _formatFloat;
  if (format != _formatPcm && !float) {
    throw const AudioImportException(
      'This WAV file is compressed in a way Voice Lab can’t read.',
      decoderMayRead: true,
    );
  }
  if (float ? bits != 32 && bits != 64 : ![8, 16, 24, 32].contains(bits)) {
    throw AudioImportException('$bits-bit WAV files aren’t supported.');
  }
  if (channels < 1 || channels > 8) {
    throw AudioImportException(
      '$channels-channel audio isn’t supported (1–8).',
    );
  }
  if (rate < 8000 || rate > 192000) {
    throw AudioImportException('A $rate Hz sample rate isn’t supported.');
  }
  final f = WavFormat(
    rate: rate,
    channels: channels,
    bits: bits,
    float: float,
    dataOffset: dataOffset,
    dataBytes: dataBytes,
  );
  if (f.frames == 0) {
    throw const AudioImportException('This WAV file is empty.');
  }
  return f;
}

/// Converts interleaved samples of [f] to PCM16 (values in [out]).
void _toPcm16(Uint8List raw, WavFormat f, Int16List out) {
  final d = ByteData.sublistView(raw);
  final n = raw.length ~/ (f.bits ~/ 8);
  int clamp(num v) => v.round().clamp(-32768, 32767);
  for (var i = 0; i < n; i++) {
    out[i] = switch ((f.float, f.bits)) {
      (false, 8) => (raw[i] - 128) << 8,
      (false, 16) => d.getInt16(i * 2, Endian.little),
      (false, 24) => (raw[i * 3 + 2] << 8 | raw[i * 3 + 1]).toSigned(16),
      (false, 32) => d.getInt32(i * 4, Endian.little) >> 16,
      (true, 32) => clamp(
        d.getFloat32(i * 4, Endian.little).clamp(-1.0, 1.0) * 32767,
      ),
      _ => clamp(d.getFloat64(i * 8, Endian.little).clamp(-1.0, 1.0) * 32767),
    };
  }
}

/// Linear upsampler for sample rates the analysis can't use directly
/// (below 10 kHz, e.g. 8 kHz telephone audio), streamed block by block.
class _Upsampler {
  _Upsampler(int from, this.to, this.channels)
    : step = from / to,
      _previous = Int16List(channels);
  final int to, channels;
  final double step;
  final Int16List _previous;
  double _next = 0; // Next output position, in input frames from block start.
  bool _started = false;

  Int16List process(Int16List input) {
    final frames = input.length ~/ channels;
    final out = <int>[];
    for (var i = 0; i < frames; i++) {
      if (!_started) {
        _previous.setRange(0, channels, input, 0);
        _started = true;
        _next = 0;
      }
      // Outputs between the previous frame (i - 1) and this one (i).
      while (_next <= i) {
        final frac = _next - (i - 1);
        for (var c = 0; c < channels; c++) {
          final a = _previous[c], b = input[i * channels + c];
          out.add((a + (b - a) * frac).round());
        }
        _next += step;
      }
      _previous.setRange(0, channels, input, i * channels);
    }
    _next -= frames;
    return Int16List.fromList(out);
  }
}

/// The imported audio, stored like a recording.
class ImportedAudio {
  const ImportedAudio(
    this.rate,
    this.channels,
    this.segments,
    this.sourceRate, {
    this.format = 'wav',
    this.kbps,
    this.recordedAt,
  });
  final int rate, channels, sourceRate;
  final List<SessionSegment> segments;

  /// What the file held: wav, aac, mp3, alac, flac, pcm or other.
  final String format;

  /// Average bit rate of a compressed file (size over duration).
  final int? kbps;

  /// When the file says it was recorded (MP4/M4A only).
  final DateTime? recordedAt;
}

/// Decodes the audio file at [source] (WAV, or M4A/AAC/MP3 and others where
/// the system has a decoder) into sealed PCM16 segments in [directory], the
/// same storage a recording uses, rolling at [segmentBytes]. Runs on a
/// worker isolate; reports progress 0–1 and stops when cancelled.
Future<ImportedAudio> importAudioFile(
  String source,
  String directory,
  VaultKey key, {
  void Function(double)? onProgress,
  AnalysisCancellation? cancellation,
  int segmentBytes = 256 * 1024 * 1024,
}) async {
  final receive = ReceivePort(), done = Completer<ImportedAudio>();
  SendPort? control;
  final sub = receive.listen((message) {
    if (message is SendPort) {
      control = message;
      if (cancellation?.cancelled == true) control!.send('cancel');
    } else if (message is double) {
      onProgress?.call(message);
    } else if (message is ImportedAudio) {
      if (!done.isCompleted) done.complete(message);
    } else if (message is String) {
      if (!done.isCompleted) {
        done.completeError(
          message == 'cancelled'
              ? AnalysisCancelled()
              : AudioImportException(message),
        );
      }
    } else if (message == null || message is List) {
      if (!done.isCompleted) {
        done.completeError(
          const AudioImportException('The import stopped unexpectedly.'),
        );
      }
    }
  });
  unawaited(
    cancellation?.signal.then((_) => control?.send('cancel')) ?? Future.value(),
  );
  final keyBytes = Uint8List.fromList(key.bytes);
  Isolate? isolate;
  try {
    isolate = await Isolate.spawn(
      _importEntry,
      [source, directory, keyBytes, segmentBytes, receive.sendPort],
      onError: receive.sendPort,
      onExit: receive.sendPort,
    );
    return await done.future;
  } finally {
    isolate?.kill();
    await sub.cancel();
    receive.close();
  }
}

Future<void> _importEntry(List<Object> args) async {
  final parent = args[4] as SendPort, control = ReceivePort();
  var cancelled = false;
  final sub = control.listen((_) => cancelled = true);
  parent.send(control.sendPort);
  try {
    parent.send(
      await _import(
        args[0] as String,
        args[1] as String,
        VaultKey(args[2] as Uint8List),
        args[3] as int,
        parent,
        () => cancelled,
      ),
    );
  } on AnalysisCancelled {
    parent.send('cancelled');
  } on AudioImportException catch (e) {
    parent.send(e.message);
  } on FileSystemException {
    parent.send('The file couldn’t be read.');
  } catch (e) {
    parent.send('This file couldn’t be imported.');
  } finally {
    await sub.cancel();
    control.close();
  }
}

/// PCM16 blocks for the import, from either reader.
abstract class _Source {
  int get rate;
  int get channels;

  /// Expected length in frames, for progress; null when unknown.
  int? get frames;
  String get format;

  /// Fills [into] with the next frames; returns how many, 0 at the end.
  int read(Int16List into);
  void close();
}

class _WavSource implements _Source {
  _WavSource(this.file, this.f);
  final RandomAccessFile file;
  final WavFormat f;
  var _done = 0;
  @override
  int get rate => f.rate;
  @override
  int get channels => f.channels;
  @override
  int? get frames => f.frames;
  @override
  String get format => 'wav';

  @override
  int read(Int16List into) {
    final n = math.min(into.length ~/ channels, f.frames - _done);
    if (n <= 0) return 0;
    file.setPositionSync(f.dataOffset + _done * f.blockAlign);
    final raw = file.readSync(n * f.blockAlign);
    // A truncated file keeps the audio read so far.
    if (raw.length < n * f.blockAlign) return 0;
    _toPcm16(raw, f, Int16List.sublistView(into, 0, n * channels));
    _done += n;
    return n;
  }

  @override
  void close() {}
}

class _DecodedSource implements _Source {
  _DecodedSource(this.decoder);
  final AudioDecoder decoder;
  var _any = false;
  @override
  int get rate => decoder.rate;
  @override
  int get channels => decoder.channels;
  @override
  int? get frames => decoder.framesEstimate;
  @override
  String get format => decoder.codec.name;

  @override
  int read(Int16List into) {
    try {
      final n = decoder.read(into);
      _any |= n > 0;
      return n;
    } on DecodeException catch (e) {
      // Damage after some audio keeps what came before, as with WAV.
      if (_any && e.error == DecodeError.damaged) return 0;
      throw _message(e.error);
    }
  }

  @override
  void close() => decoder.close();
}

AudioImportException _message(DecodeError error) => switch (error) {
  DecodeError.damaged => const AudioImportException('This file is damaged.'),
  DecodeError.unreadable => const AudioImportException(
    'The file couldn’t be read.',
  ),
  DecodeError.unsupported => AudioImportException(
    Platform.isWindows
        ? 'Only WAV files can be imported on Windows for now.'
        : 'This kind of audio can’t be decoded on this device.',
  ),
  DecodeError.memory => const AudioImportException(
    'There isn’t enough memory to import this file.',
  ),
  DecodeError.notAudio => const AudioImportException(
    'This file isn’t audio Voice Lab can read.',
  ),
};

/// Opens the right reader: WAV by its header, anything else (or a WAV the
/// WAV reader can't handle) with the system decoder.
_Source _open(String path, RandomAccessFile file) {
  file.setPositionSync(0);
  final head = file.readSync(12);
  final wav =
      head.length == 12 &&
      String.fromCharCodes(head.sublist(8, 12)) == 'WAVE' &&
      const {'RIFF', 'RF64'}.contains(String.fromCharCodes(head.sublist(0, 4)));
  AudioImportException? fallback;
  if (wav) {
    try {
      return _WavSource(file, probeWav(file));
    } on AudioImportException catch (e) {
      if (!e.decoderMayRead || !AudioDecoder.available) rethrow;
      fallback = e;
    }
  } else if (head.isEmpty) {
    throw const AudioImportException('This file is empty.');
  }
  try {
    return _DecodedSource(AudioDecoder.open(path));
  } on DecodeException catch (e) {
    throw fallback ?? _message(e.error);
  }
}

Future<ImportedAudio> _import(
  String source,
  String directory,
  VaultKey key,
  int segmentBytes,
  SendPort progress,
  bool Function() cancelled,
) async {
  final file = File(source).openSync();
  SealedFileWriter? writer;
  _Source? input;
  final segments = <SessionSegment>[];
  try {
    final src = input = _open(source, file);
    final channels = src.channels;
    final upsample = src.rate < 10000;
    final rate = upsample ? 16000 : src.rate;
    final resampler = upsample ? _Upsampler(src.rate, rate, channels) : null;
    final frameBytes = channels * 2;
    final limit = segmentBytes ~/ frameBytes * frameBytes;
    var written = 0; // PCM16 bytes in the current segment.
    void roll() {
      final w = writer;
      if (w == null) return;
      w.close();
      segments.add(
        SessionSegment(
          'part-${segments.length.toString().padLeft(6, '0')}.wav',
          written ~/ frameBytes,
          reset: segments.isEmpty,
        ),
      );
      writer = null;
      written = 0;
    }

    void write(Int16List pcm) {
      final bytes = pcm.buffer.asUint8List(
        pcm.offsetInBytes,
        pcm.lengthInBytes,
      );
      var offset = 0;
      while (offset < bytes.length) {
        writer ??= SealedFileWriter(
          '$directory/part-${segments.length.toString().padLeft(6, '0')}.wav',
          key,
        );
        final n = math.min(limit - written, bytes.length - offset);
        writer!.add(Uint8List.sublistView(bytes, offset, offset + n));
        written += n;
        offset += n;
        if (written == limit) roll();
      }
    }

    const blockFrames = 8192;
    final block = Int16List(blockFrames * channels);
    final expected = src.frames;
    var done = 0, lastReport = 0;
    while (true) {
      final frames = src.read(block);
      if (frames == 0) break;
      final pcm = Int16List.sublistView(block, 0, frames * channels);
      write(resampler == null ? pcm : resampler.process(pcm));
      done += frames;
      if (done - lastReport >= src.rate) {
        lastReport = done;
        if (expected != null) progress.send(math.min(.99, done / expected));
        await Future<void>.delayed(Duration.zero);
        if (cancelled()) throw AnalysisCancelled();
      }
    }
    roll();
    if (segments.every((s) => s.frames == 0)) {
      throw const AudioImportException('This file has no audio.');
    }
    progress.send(1.0);
    final compressed = src is _DecodedSource;
    final seconds = done / src.rate;
    return ImportedAudio(
      rate,
      channels,
      segments,
      src.rate,
      format: src.format,
      kbps: compressed && seconds > 0
          ? (file.lengthSync() * 8 / seconds / 1000).round()
          : null,
      recordedAt: compressed ? mp4RecordedAt(file) : null,
    );
  } finally {
    writer?.abandon();
    input?.close();
    file.closeSync();
  }
}

/// The creation time in an MP4/M4A file's movie header (`moov/mvhd`), when
/// it's a plausible recording date (2001 to tomorrow); otherwise null.
DateTime? mp4RecordedAt(RandomAccessFile file) {
  try {
    final length = file.lengthSync();
    (int, String, int)? box(int at, int end) {
      if (at + 8 > end) return null;
      file.setPositionSync(at);
      final h = file.readSync(16);
      if (h.length < 8) return null;
      final d = ByteData.sublistView(h);
      var size = d.getUint32(0);
      var header = 8;
      if (size == 1) {
        if (h.length < 16) return null;
        size = d.readUint64(8);
        header = 16;
      } else if (size == 0) {
        size = end - at;
      }
      if (size < header || at + size > end) return null;
      return (header, String.fromCharCodes(h.sublist(4, 8)), size);
    }

    /// The body of the first [type] box in at..end, as (start, end).
    (int, int)? find(String type, int at, int end) {
      for (var i = 0; i < 4096; i++) {
        final b = box(at, end);
        if (b == null) return null;
        final (header, name, size) = b;
        if (name == type) return (at + header, at + size);
        at += size;
      }
      return null;
    }

    final first = box(0, length);
    if (first == null || first.$2 != 'ftyp') return null;
    final moov = find('moov', 0, length);
    if (moov == null) return null;
    final mvhd = find('mvhd', moov.$1, moov.$2);
    if (mvhd == null) return null;
    file.setPositionSync(mvhd.$1);
    final v = ByteData.sublistView(file.readSync(12));
    final seconds = v.getUint8(0) == 1 ? v.readUint64(4) : v.getUint32(4);
    final t = DateTime.utc(1904).add(Duration(seconds: seconds)).toLocal();
    final now = DateTime.now();
    if (t.isBefore(DateTime(2001)) ||
        t.isAfter(now.add(const Duration(days: 1)))) {
      return null;
    }
    return t;
  } catch (_) {
    return null;
  }
}
