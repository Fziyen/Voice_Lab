import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'src/pcm_wave_reader.dart';
import 'voice_dsp.dart';

export 'src/pcm_wave_reader.dart';

/// Explicit offline export. Runs synchronously except for streaming SHA-256.
/// Creates a NEW output directory; never overwrites existing files or copies PCM.
/// Failed runs retain a manifest with complete=false, never a success marker.
Future<Map<String, Object?>> analyzeWave({
  required String inputPath,
  required String outputDirectory,
  double formantCeiling = 5000,
  bool exportSpectrum = false,
  bool exportDiagnostics = false,
  int lpcOrder = 0,
  double lpcWindowMs = 50,
}) async {
  final input = File(inputPath);
  final output = Directory(outputDirectory);
  if (await FileSystemEntity.type(output.path, followLinks: false) !=
      FileSystemEntityType.notFound) {
    throw FileSystemException(
      'Output path already exists; choose a new directory',
      output.path,
    );
  }
  final digest = await sha256.bind(input.openRead()).first;
  final wav = PcmWaveReader.open(inputPath);
  NativeDsp? dsp;
  RandomAccessFile? frames, spectrum, diagnostics;
  final manifest = <String, Object?>{
    'schema_version': 1,
    'engine': dspEngineVersion,
    'requested_lpc_order': lpcOrder,
    'requested_lpc_window_ms': lpcWindowMs,
    'lpc_diagnostics': exportDiagnostics
        ? 'diagnostics.jsonl; relative LPC envelope, not dBFS'
        : 'not exported',
    'experimental_formants': true,
    'input_sha256': digest.toString(),
    // Deliberately omit full input path, speaker identity and raw audio.
    'source_sample_rate': wav.sampleRate,
    'source_channels': wav.channels,
    'mono_mix': 'arithmetic channel mean',
    'source_frame_count': wav.frameCount,
    'duration_seconds': wav.frameCount / wav.sampleRate,
    'formant_ceiling_hz': formantCeiling,
    'preemphasis_hz': 50,
    'analysis': 'autocorrelation LPC / Hamming; YIN; Hann STFT',
    'timestamp':
        'window centre, seconds from input start; FIR delay compensated',
    'chunk_samples': min(8192, wav.sampleRate ~/ 100),
    'input_chunk_ms_max': 10,
    'tail_policy':
        'no padding or fabricated end frames; last incomplete window omitted',
    'spectrum': exportSpectrum
        ? 'one-sided amplitude dBFS; see spectrum.csv'
        : 'not exported',
    'missing_values': 'empty CSV cell; never zero-filled/interpolated',
    'flags': {
      'silence': 1,
      'unvoiced': 2,
      'clipped': 4,
      'formants_unavailable': 8,
      'warming': 16,
    },
    'complete': false,
  };
  var created = false;
  void writeManifest() =>
      File('${output.path}/manifest.json').writeAsStringSync(
        '${const JsonEncoder.withIndent('  ').convert(manifest)}\n',
      );
  try {
    dsp = NativeDsp(
      wav.sampleRate,
      formantCeiling: formantCeiling,
      lpcOrder: lpcOrder,
      lpcWindowMs: lpcWindowMs,
    );
    output.createSync(recursive: true);
    // An exclusive manifest claim also protects two simultaneous exporters
    // that passed the initial existence check before either created the folder.
    File('${output.path}/manifest.json').createSync(exclusive: true);
    created = true;
    writeManifest();
    final framesFile = File('${output.path}/frames.csv')
      ..createSync(exclusive: true);
    frames = framesFile.openSync(mode: FileMode.write);
    frames.writeStringSync(
      'timestamp_s,f0_hz,f1_hz,f2_hz,f3_hz,flags,rms_dbfs,periodicity,sample_rate,analysis_rate,frame_size,hop_size,fft_size,lpc_timestamp_s\n',
    );
    if (exportSpectrum) {
      final spectrumFile = File('${output.path}/spectrum.csv')
        ..createSync(exclusive: true);
      spectrum = spectrumFile.openSync(mode: FileMode.write);
      spectrum.writeStringSync(
        'timestamp_s,${List.generate(513, (i) => 'bin_${i}_dbfs').join(',')}\n',
      );
    }
    if (exportDiagnostics) {
      final diagnosticFile = File('${output.path}/diagnostics.jsonl')
        ..createSync(exclusive: true);
      diagnostics = diagnosticFile.openSync(mode: FileMode.write);
    }
    var frameCount = 0;
    int? previousTimestamp;
    var lpcOffsetUs = 0;
    while (wav.framesRead < wav.frameCount) {
      final mono = wav.readMono(manifest['chunk_samples']! as int);
      final frame = dsp.process(
        mono,
        wav.framesRead * 1000000 ~/ wav.sampleRate,
      );
      if (frame == null) continue;
      if (previousTimestamp != null && frame.timestampUs <= previousTimestamp) {
        throw StateError('Native timestamp did not advance');
      }
      previousTimestamp = frame.timestampUs;
      // At most 10 ms per call prevents the 20 ms-hop native API overwriting
      // intermediate frames. Every complete result is exported, including invalid.
      final time = (frame.timestampUs / 1000000).toStringAsFixed(6);
      String cell(double? v) => v?.toStringAsFixed(6) ?? '';
      final detail = exportDiagnostics || frameCount == 0
          ? dsp.diagnostics
          : null;
      if (frameCount == 0) {
        lpcOffsetUs = detail!.timestampUs - frame.timestampUs;
      }
      final cells = [
        time,
        cell(frame.f0),
        ...List.generate(3, (i) => cell(frame.formants?[i])),
        frame.flags,
        cell(frame.rmsDb),
        cell(frame.periodicity),
        frame.sampleRate,
        frame.analysisRate,
        frame.frameSize,
        frame.hopSize,
        frame.fftSize,
        ((frame.timestampUs + lpcOffsetUs) / 1000000).toStringAsFixed(6),
      ];
      frames.writeStringSync('${cells.join(',')}\n');
      spectrum?.writeStringSync(
        '$time,${frame.spectrumDb.map(cell).join(',')}\n',
      );
      if (exportDiagnostics) {
        if (detail == null) throw StateError('No diagnostics for ready frame');
        diagnostics!.writeStringSync('${jsonEncode(detail.toJson())}\n');
      }
      if (frameCount == 0) {
        manifest.addAll({
          'analysis_rate': frame.analysisRate,
          'frame_size': frame.frameSize,
          'hop_size': frame.hopSize,
          'fft_size': frame.fftSize,
          'lpc_order': detail!.order,
          'lpc_window_samples': detail.windowSamples,
          'lpc_centre_offset_us': lpcOffsetUs,
          'lpc_window_ms': detail.windowSamples * 1000 / detail.analysisRate,
          'spectral_bin_hz': frame.analysisRate / frame.fftSize,
        });
      }
      frameCount++;
    }
    frames.flushSync();
    spectrum?.flushSync();
    frames.closeSync();
    frames = null;
    spectrum?.closeSync();
    spectrum = null;
    diagnostics?.flushSync();
    diagnostics?.closeSync();
    diagnostics = null;
    manifest['exported_frames'] = frameCount;
    manifest['complete'] = true;
    writeManifest();
    return Map.unmodifiable(manifest);
  } catch (error) {
    if (created) {
      manifest['error_type'] = error.runtimeType.toString();
      manifest['complete'] = false;
      writeManifest();
    }
    rethrow;
  } finally {
    frames?.closeSync();
    spectrum?.closeSync();
    diagnostics?.closeSync();
    dsp?.dispose();
    wav.close();
  }
}
