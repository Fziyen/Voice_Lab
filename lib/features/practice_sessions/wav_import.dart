import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:voice_vault/voice_vault.dart';
import 'session_analysis.dart' show AnalysisCancellation, AnalysisCancelled;
import 'session_models.dart';

/// A WAV file the app can't import, with a message for the user.
class WavImportException implements Exception {
  const WavImportException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The audio layout of a WAV file.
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
    throw const WavImportException('This isn’t a WAV file.');
  }
  if (tag(head, 0) == 'RF64') {
    throw const WavImportException(
      'Very large (RF64) WAV files aren’t supported yet.',
    );
  }
  if (tag(head, 0) != 'RIFF') {
    throw const WavImportException('This isn’t a WAV file.');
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
        throw const WavImportException('This WAV file is damaged.');
      }
      file.setPositionSync(body);
      final fmt = ByteData.sublistView(file.readSync(math.min(size, 40)));
      format = fmt.getUint16(0, Endian.little);
      channels = fmt.getUint16(2, Endian.little);
      rate = fmt.getUint32(4, Endian.little);
      bits = fmt.getUint16(14, Endian.little);
      if (format == _formatExtensible) {
        if (fmt.lengthInBytes < 26) {
          throw const WavImportException('This WAV file is damaged.');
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
    throw const WavImportException('This WAV file has no audio format.');
  }
  if (dataOffset == null || dataBytes == null) {
    throw const WavImportException('This WAV file has no audio.');
  }
  final float = format == _formatFloat;
  if (format != _formatPcm && !float) {
    throw const WavImportException(
      'This WAV file is compressed. Only uncompressed WAV can be imported.',
    );
  }
  if (float ? bits != 32 && bits != 64 : ![8, 16, 24, 32].contains(bits)) {
    throw WavImportException('$bits-bit WAV files aren’t supported.');
  }
  if (channels < 1 || channels > 8) {
    throw WavImportException('$channels-channel audio isn’t supported (1–8).');
  }
  if (rate < 8000 || rate > 192000) {
    throw WavImportException('A $rate Hz sample rate isn’t supported.');
  }
  final f = WavFormat(
    rate: rate,
    channels: channels,
    bits: bits,
    float: float,
    dataOffset: dataOffset,
    dataBytes: dataBytes,
  );
  if (f.frames == 0) throw const WavImportException('This WAV file is empty.');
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

/// What an import produced.
class ImportedAudio {
  const ImportedAudio(this.rate, this.channels, this.segments, this.sourceRate);
  final int rate, channels, sourceRate;
  final List<SessionSegment> segments;
}

/// Decodes the WAV at [source] into sealed PCM16 segments in [directory],
/// the same storage a recording uses, rolling at [segmentBytes]. Runs on a
/// worker isolate; reports progress 0–1 and stops when cancelled.
Future<ImportedAudio> importWavFile(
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
              : WavImportException(message),
        );
      }
    } else if (message == null || message is List) {
      if (!done.isCompleted) {
        done.completeError(
          const WavImportException('The import stopped unexpectedly.'),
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
  } on WavImportException catch (e) {
    parent.send(e.message);
  } on FileSystemException {
    parent.send('The file couldn’t be read.');
  } catch (e) {
    parent.send('This WAV file couldn’t be imported.');
  } finally {
    await sub.cancel();
    control.close();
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
  final segments = <SessionSegment>[];
  try {
    final f = probeWav(file);
    final channels = f.channels;
    final upsample = f.rate < 10000;
    final rate = upsample ? 16000 : f.rate;
    final resampler = upsample ? _Upsampler(f.rate, rate, channels) : null;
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
    var done = 0, lastReport = 0;
    while (done < f.frames) {
      final frames = math.min(blockFrames, f.frames - done);
      file.setPositionSync(f.dataOffset + done * f.blockAlign);
      final raw = file.readSync(frames * f.blockAlign);
      // A truncated file keeps the audio read so far.
      if (raw.length < frames * f.blockAlign) break;
      final pcm = Int16List.sublistView(block, 0, frames * channels);
      _toPcm16(raw, f, pcm);
      write(resampler == null ? pcm : resampler.process(pcm));
      done += frames;
      if (done - lastReport >= f.rate) {
        lastReport = done;
        progress.send(done / f.frames);
        await Future<void>.delayed(Duration.zero);
        if (cancelled()) throw AnalysisCancelled();
      }
    }
    roll();
    if (segments.every((s) => s.frames == 0)) {
      throw const WavImportException('This WAV file is empty.');
    }
    progress.send(1.0);
    return ImportedAudio(rate, channels, segments, f.rate);
  } finally {
    writer?.abandon();
    file.closeSync();
  }
}
