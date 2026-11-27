import 'dart:math' as math;
import 'dart:typed_data';
import '../../core/audio/audio_capture_service.dart';
import 'reference_setup.dart';

class ReferenceTake {
  ReferenceTake({
    required Uint8List pcm,
    required this.format,
    required this.vowel,
    required this.participant,
    required this.session,
    required this.consentAt,
    required this.recordedAt,
    required this.summary,
    this.setup = const ReferenceSetup(),
    this.firstRunConsent = false,
  }) : pcm = Uint8List.fromList(pcm).asUnmodifiableView();
  final Uint8List pcm;
  final CaptureFormat format;
  final String vowel, participant, session;
  final DateTime consentAt, recordedAt;
  final PcmSummary summary;
  final ReferenceSetup setup;

  /// Distinguishes the persisted first-run agreement from older per-take opt-in.
  final bool firstRunConsent;
  double get seconds => pcm.length / (format.sampleRate * format.channels * 2);
}

class PcmSummary {
  const PcmSummary(this.peaks, this.rmsDb, this.clippedFraction);
  final List<double> peaks;
  final double? rmsDb;
  final double clippedFraction;
}

/// Whole-take measured waveform/level; no pitch/formant validity inference.
/// Run on an isolate after Stop, never per incoming audio sample on the UI.
PcmSummary summarizePcm(Uint8List pcm, int channels) {
  if (channels < 1 ||
      channels > 8 ||
      pcm.isEmpty ||
      pcm.length % (channels * 2) != 0) {
    throw const FormatException('Incomplete reference PCM');
  }
  final data = ByteData.sublistView(pcm);
  final frames = pcm.length ~/ (channels * 2);
  final peaks = List.filled(64, 0.0);
  var power = 0.0, clipped = 0;
  for (var i = 0; i < frames; i++) {
    var mono = 0.0;
    for (var c = 0; c < channels; c++) {
      final sample =
          data.getInt16((i * channels + c) * 2, Endian.little) / 32768;
      if (sample.abs() >= .98) clipped++;
      mono += sample / channels;
    }
    power += mono * mono;
    final bin = i * 64 ~/ frames;
    peaks[bin] = math.max(peaks[bin], mono.abs());
  }
  return PcmSummary(
    List.unmodifiable(peaks),
    power > 0 ? 10 * math.log(power / frames) / math.ln10 : null,
    frames > 0 ? clipped / (frames * channels) : 0,
  );
}

Uint8List pcmWave(Uint8List pcm, CaptureFormat format) {
  if (format.sampleRate < 16000 ||
      format.sampleRate > 96000 ||
      format.channels < 1 ||
      format.channels > 8 ||
      pcm.isEmpty ||
      pcm.length % (format.channels * 2) != 0) {
    throw const FormatException('Unsupported/incomplete reference PCM');
  }
  final bytes = Uint8List(44 + pcm.length);
  final header = ByteData.sublistView(bytes);
  void text(int offset, String value) => bytes.setAll(offset, value.codeUnits);
  text(0, 'RIFF');
  header.setUint32(4, 36 + pcm.length, Endian.little);
  text(8, 'WAVE');
  text(12, 'fmt ');
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little);
  header.setUint16(22, format.channels, Endian.little);
  header.setUint32(24, format.sampleRate, Endian.little);
  header.setUint32(28, format.sampleRate * format.channels * 2, Endian.little);
  header.setUint16(32, format.channels * 2, Endian.little);
  header.setUint16(34, 16, Endian.little);
  text(36, 'data');
  header.setUint32(40, pcm.length, Endian.little);
  bytes.setAll(44, pcm);
  return bytes;
}
