import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:voice_dsp/voice_dsp.dart' show NativeDsp;
import 'package:voice_io/bytes.dart';
import 'package:voice_io/io.dart';
import 'package:voice_io/isolate.dart';
import 'package:voice_vault/voice_vault.dart';

import '../../core/models/analysis_frame.dart';
import '../../core/security/recording_vault.dart';
import '../../core/security/sealed_storage.dart';
import 'session_models.dart';

const acousticRowBytes = 2128;
const waveCellUs = 200000;

Uint8List encodeAcoustic(AnalysisFrame f, int start, int end, double peak) {
  final bytes = Uint8List(acousticRowBytes), d = ByteData.sublistView(bytes);
  d.writeInt64(0, f.timestampUs, Endian.little);
  d.writeInt64(8, start, Endian.little);
  d.writeInt64(16, end, Endian.little);
  d.setUint32(24, f.flags, Endian.little);
  d.setFloat32(28, f.rmsDb, Endian.little);
  d.setFloat32(32, f.f0 ?? double.nan, Endian.little);
  d.setFloat32(36, f.periodicity, Endian.little);
  for (var i = 0; i < 3; i++) {
    d.setFloat32(40 + i * 4, f.formants?[i] ?? double.nan, Endian.little);
  }
  d.setFloat32(52, peak, Endian.little);
  for (final entry in [
    (56, f.sampleRate),
    (60, f.analysisRate),
    (64, f.frameSize),
    (68, f.hopSize),
    (72, f.fftSize),
  ]) {
    d.setInt32(entry.$1, entry.$2, Endian.little);
  }
  for (var i = 0; i < 513; i++) {
    d.setFloat32(76 + i * 4, f.spectrumDb[i], Endian.little);
  }
  return bytes;
}

AnalysisFrame decodeAcoustic(Uint8List bytes) {
  if (bytes.length != acousticRowBytes) {
    throw const FormatException('Incomplete acoustic row');
  }
  final d = ByteData.sublistView(bytes), hz = d.getFloat32(32, Endian.little);
  final formants = List.generate(
    3,
    (i) => d.getFloat32(40 + i * 4, Endian.little),
  );
  final spectrum = List.generate(
    513,
    (i) => d.getFloat32(76 + i * 4, Endian.little),
  );
  final rate = d.getInt32(60, Endian.little),
      fft = d.getInt32(72, Endian.little);
  if (rate != 10000 || fft != 1024 || spectrum.any((v) => !v.isFinite)) {
    throw const FormatException('Unsupported or corrupt acoustic data');
  }
  return AnalysisFrame(
    timestampUs: d.readInt64(0, Endian.little),
    sampleRate: d.getInt32(56, Endian.little),
    analysisRate: rate,
    frameSize: d.getInt32(64, Endian.little),
    hopSize: d.getInt32(68, Endian.little),
    fftSize: fft,
    flags: d.getUint32(24, Endian.little),
    rmsDb: d.getFloat32(28, Endian.little),
    f0: hz.isFinite && hz > 0 ? hz : null,
    periodicity: d.getFloat32(36, Endian.little),
    formants: formants.every((v) => v.isFinite && v > 0) ? formants : null,
    spectrumDb: spectrum,
  );
}

/// Analysis was cancelled; the recording is kept.
class AnalysisCancelled implements Exception {
  @override
  String toString() =>
      'Analysis cancelled. Recorded audio is retained for retry or discard.';
}

class AnalysisCancellation {
  final _cancelled = Completer<void>();
  bool get cancelled => _cancelled.isCompleted;
  Future<void> get signal => _cancelled.future;
  void cancel() {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }
}

/// Earlier engines whose recordings the current engine can analyse again
/// (same capture format), e.g. a draft left unanalysed before an update.
const reanalysableEngines = {
  'voice_dsp 0.1.2 / C ABI v1',
  'voice_dsp 0.1.1 / C ABI v1',
  'voice_dsp 0.1.0 / C ABI v1',
  'voice_dsp 0.0.4 / C ABI v1',
  'voice_dsp 0.0.3 / C ABI v1',
};

Future<PracticeSession> analyzeSession(
  String path,
  PracticeSession session, {
  void Function(double)? onProgress,
  AnalysisCancellation? cancellation,
  VaultKey? key,
}) async {
  final keyBytes = Uint8List.fromList((key ?? RecordingVault.key).bytes);
  // Earlier engines share the same capture format; their recordings are
  // re-analysed with the current engine.
  if (session.engine != dspEngineVersion &&
      !reanalysableEngines.contains(session.engine)) {
    throw StateError(
      'Recorded engine differs from this version. Explicit versioned reanalysis is not implemented.',
    );
  }
  if (cancellation?.cancelled == true) throw AnalysisCancelled();
  final receive = ReceivePort(), result = Completer<Map<String, dynamic>>();
  SendPort? control;
  final subscription = receive.listen((dynamic message) {
    if (message is SendPort) {
      control = message;
      if (cancellation?.cancelled == true) control!.send('cancel');
    } else if (message is double) {
      onProgress?.call(message);
    } else if (message is Map<String, dynamic>) {
      if (!result.isCompleted) {
        result.complete(message);
      }
    } else if (message == null || message is List) {
      if (!result.isCompleted) {
        result.completeError(
          StateError(
            'Acoustic worker exited before completing analysis. Recording retained.',
          ),
        );
      }
    } else if (message is String) {
      if (!result.isCompleted) {
        result.completeError(
          message == 'cancelled' ? AnalysisCancelled() : StateError(message),
        );
      }
    }
  });
  bool finished = false;
  unawaited(
    cancellation?.signal.then((_) {
          if (!finished) control?.send('cancel');
        }) ??
        Future.value(),
  );
  Isolate? isolate;
  try {
    isolate = await Isolate.spawn(
      _analysisEntry,
      [path, session, receive.sendPort, keyBytes],
      onError: receive.sendPort,
      onExit: receive.sendPort,
    );
    final summary = await result.future;
    return session.copy(summary: summary, engine: dspEngineVersion);
  } finally {
    finished = true;
    isolate?.kill(); // Entry sends completion only AFTER disposing C/files.
    await subscription.cancel();
    receive.close();
  }
}

Future<void> _analysisEntry(List<Object> args) async {
  final control = ReceivePort(), parent = args[2] as SendPort;
  var cancelled = false;
  final subscription = control.listen((_) => cancelled = true);
  parent.send(control.sendPort);
  try {
    final result = await _analyze(
      args[0] as String,
      args[1] as PracticeSession,
      VaultKey(args[3] as Uint8List),
      parent,
      () => cancelled,
    );
    parent.send(result);
  } on AnalysisCancelled {
    parent.send('cancelled');
  } catch (e) {
    parent.send(e.toString());
  } finally {
    await subscription.cancel();
    control.close();
  }
}

Future<Map<String, dynamic>> _analyze(
  String path,
  PracticeSession s,
  VaultKey key,
  SendPort progress,
  bool Function() cancelled,
) async {
  SealedFileWriter? output, waveform;
  NativeDsp? engine;
  final distribution = PitchDistribution(s.categories);
  var continuityStart = 0;
  var total = 0,
      rowPeak = 0.0,
      wavePeak = 0.0,
      waveFrames = 0,
      progressFrames = 0;
  var waveTotal = 0, waveCells = 0;
  try {
    // Analysis results are sealed too: the stored spectrum is detailed
    // enough to rebuild rough speech.
    output = SealedFileWriter('$path/acoustics.pending', key);
    waveform = SealedFileWriter('$path/waveform.pending', key);
    engine = NativeDsp(s.rate);
    for (final segment in s.segments) {
      if (segment.reset) {
        engine.reset();
        continuityStart = total * 1000000 ~/ s.rate;
      }
      final reader = SegmentAudio.open(
        '$path/${segment.file}',
        key,
        channels: s.channels,
      );
      if (reader.frameCount != segment.frames) {
        reader.close();
        throw const FormatException('Session audio metadata mismatch');
      }
      final segmentStart = continuityStart,
          segmentEnd = (total + segment.frames) * 1000000 ~/ s.rate;
      try {
        while (reader.framesRead < reader.frameCount) {
          final mono = reader.readMono(math.max(1, s.rate ~/ 100));
          for (final sample in mono) {
            rowPeak = math.max(rowPeak, sample.abs());
            wavePeak = math.max(wavePeak, sample.abs());
            waveFrames++;
            waveTotal++;
            if (waveTotal * 5 >= (waveCells + 1) * s.rate) {
              final b = ByteData(4)..setFloat32(0, wavePeak, Endian.little);
              waveform.add(b.buffer.asUint8List());
              wavePeak = 0;
              waveFrames = 0;
              waveCells++;
            }
          }
          total += mono.length;
          final f = engine.process(mono, total * 1000000 ~/ s.rate);
          if (f != null) {
            final halfHop = f.hopSize * 1000000 ~/ f.analysisRate ~/ 2;
            final start = math.max(segmentStart, f.timestampUs - halfHop),
                end = math.min(segmentEnd, f.timestampUs + halfHop);
            distribution.add(f, start, end);
            output.add(encodeAcoustic(f, start, end, rowPeak));
            rowPeak = 0;
          }
          if (total - progressFrames >= s.rate) {
            progress.send(total / s.frames);
            progressFrames = total;
            await Future<void>.delayed(Duration.zero);
            if (cancelled()) throw AnalysisCancelled();
          }
        }
      } finally {
        reader.close();
      }
    }
    if (waveFrames > 0) {
      final b = ByteData(4)..setFloat32(0, wavePeak, Endian.little);
      waveform.add(b.buffer.asUint8List());
    }
    if (cancelled()) throw AnalysisCancelled();
    final (o, w) = (output, waveform);
    output = waveform = null;
    o.close();
    w.close();
  } finally {
    engine?.dispose();
    output?.abandon();
    waveform?.abandon();
  }
  File('$path/acoustics.pending').renameSync('$path/acoustics.bin');
  File('$path/waveform.pending').renameSync('$path/waveform.bin');
  progress.send(1.0);
  return {
    ...distribution.summary(s.durationUs),
    if (s.engine != dspEngineVersion) 'previous_engine': s.engine,
  };
}

class ReplayWindow {
  const ReplayWindow(
    this.frames,
    this.current,
    this.waveform,
    this.waveStartUs,
    this.waveEndUs,
  );
  final List<AnalysisFrame> frames;
  final AnalysisFrame? current;
  final List<double> waveform;
  final int waveStartUs, waveEndUs;
}

/// Frames decoded past the playhead, so analysis keeps showing while the
/// next window is read.
const replayLookaheadUs = 1500000;

/// Binary search centres; only an eight-second graph window (plus
/// [replayLookaheadUs]) is decoded. Missing rows/cells are unavailable.
/// Waveform is bounded to 400 aggregated 200 ms peaks.
Future<ReplayWindow> readReplayWindow(
  String path,
  int positionUs,
  int durationUs,
  double viewSeconds, {
  VaultKey? key,
}) {
  final keyBytes = Uint8List.fromList((key ?? RecordingVault.key).bytes);
  return Isolate.run(
    () => _readWindow(
      path,
      positionUs,
      durationUs,
      viewSeconds,
      VaultKey(keyBytes),
    ),
  );
}

ReplayWindow _readWindow(
  String path,
  int positionUs,
  int durationUs,
  double viewSeconds,
  VaultKey key,
) {
  final file = StoredFile.open('$path/acoustics.bin', key);
  final frames = <AnalysisFrame>[];
  AnalysisFrame? current;
  try {
    final length = file.length;
    if (length % acousticRowBytes != 0) {
      throw const FormatException('Truncated acoustic sidecar');
    }
    final count = length ~/ acousticRowBytes;
    int lowerBound(int time) {
      var low = 0, high = count;
      while (low < high) {
        final mid = (low + high) ~/ 2;
        final bytes = file.read(mid * acousticRowBytes, 8);
        if (ByteData.sublistView(bytes).readInt64(0, Endian.little) < time) {
          low = mid + 1;
        } else {
          high = mid;
        }
      }
      return low;
    }

    final first = lowerBound(math.max(0, positionUs - 8000000)),
        last = math.min(count, lowerBound(positionUs + replayLookaheadUs));
    if (last - first > 600) {
      throw const FormatException('Invalid acoustic cadence');
    }
    final rows = file.read(
      first * acousticRowBytes,
      (last - first) * acousticRowBytes,
    );
    for (var i = first; i < last; i++) {
      final bytes = Uint8List.sublistView(
            rows,
            (i - first) * acousticRowBytes,
            (i - first + 1) * acousticRowBytes,
          ),
          d = ByteData.sublistView(bytes),
          f = decodeAcoustic(bytes);
      frames.add(f);
      final start = d.readInt64(8, Endian.little),
          end = d.readInt64(16, Endian.little);
      if (start <= positionUs && positionUs < end) current = f;
    }
  } finally {
    file.close();
  }
  final span = (viewSeconds * 1000000).round(),
      start = (positionUs - span ~/ 2).clamp(0, math.max(0, durationUs - span)),
      end = math.min(durationUs, start + span);
  final wave = StoredFile.open('$path/waveform.bin', key), peaks = <double>[];
  try {
    if (wave.length % 4 != 0) {
      throw const FormatException('Truncated waveform');
    }
    final count = wave.length ~/ 4,
        first = start ~/ waveCellUs,
        last = math.min(count, (end + waveCellUs - 1) ~/ waveCellUs),
        stride = math.max(1, ((last - first) / 400).ceil());
    for (var i = first; i < last; i += stride) {
      final bytes = wave.read(i * 4, math.min(stride, last - i) * 4),
          d = ByteData.sublistView(bytes);
      var peak = 0.0;
      for (var offset = 0; offset < bytes.length; offset += 4) {
        final v = d.getFloat32(offset, Endian.little);
        if (!v.isFinite || v < 0 || v > 1) {
          throw const FormatException('Invalid waveform');
        }
        peak = math.max(peak, v);
      }
      peaks.add(peak);
    }
  } finally {
    wave.close();
  }
  return ReplayWindow(
    frames,
    current,
    peaks,
    firstWaveTime(start.toInt()),
    end.toInt(),
  );
}

int firstWaveTime(int start) => start ~/ waveCellUs * waveCellUs;

/// Summary values that a session analysed by an earlier version may lack or
/// have measured differently: its intonation, and its resonance reading
/// with the current meter ([Resonance.version]). Worked out from the stored
/// frames, without re-analysing the audio, through the same
/// [PitchDistribution] a fresh analysis uses. Null when the session has no
/// stored analysis.
Future<Map<String, Object?>?> summaryFromAcoustics(String path) {
  final key = RecordingVault.key;
  return Isolate.run(() {
    final file = File('$path/acoustics.bin');
    if (!file.existsSync()) return null;
    final stored = StoredFile.open(file.path, key);
    try {
      if (stored.length % acousticRowBytes != 0) {
        throw const FormatException('Truncated acoustic sidecar');
      }
      final distribution = PitchDistribution(const PitchCategories());
      const block = 240; // rows per read, about 0.5 MB
      for (var at = 0; at < stored.length; at += block * acousticRowBytes) {
        final bytes = stored.read(at, block * acousticRowBytes);
        final d = ByteData.sublistView(bytes);
        for (var o = 0; o + acousticRowBytes <= bytes.length;) {
          final (frame, start, end) = _acousticHeader(d, o);
          distribution.add(frame, start, end);
          o += acousticRowBytes;
        }
      }
      final summary = distribution.summary(0);
      return {
        'intonation': summary['intonation'],
        'resonance_shift': summary['resonance_shift'],
        'resonance_frames': summary['resonance_frames'],
        'resonance_meter': summary['resonance_meter'],
      };
    } finally {
      stored.close();
    }
  });
}

/// One stored row's frame without its spectrum, plus its start and end.
(AnalysisFrame, int, int) _acousticHeader(ByteData d, int o) {
  const le = Endian.little;
  final rate = d.getInt32(o + 60, le), fft = d.getInt32(o + 72, le);
  if (rate != 10000 || fft != 1024) {
    throw const FormatException('Unsupported or corrupt acoustic data');
  }
  final hz = d.getFloat32(o + 32, le);
  final formants = [
    for (var i = 0; i < 3; i++) d.getFloat32(o + 40 + i * 4, le),
  ];
  final frame = AnalysisFrame(
    timestampUs: d.readInt64(o, le),
    sampleRate: d.getInt32(o + 56, le),
    analysisRate: rate,
    frameSize: d.getInt32(o + 64, le),
    hopSize: d.getInt32(o + 68, le),
    fftSize: fft,
    flags: d.getUint32(o + 24, le),
    rmsDb: d.getFloat32(o + 28, le),
    f0: hz.isFinite && hz > 0 ? hz : null,
    periodicity: d.getFloat32(o + 36, le),
    formants: formants.every((v) => v.isFinite && v > 0) ? formants : null,
    spectrumDb: const [],
  );
  return (frame, d.readInt64(o + 8, le), d.readInt64(o + 16, le));
}
