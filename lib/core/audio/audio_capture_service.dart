import 'dart:typed_data';
import 'capture_diagnostics.dart';
export 'capture_diagnostics.dart';

class CaptureFormat {
  const CaptureFormat(
    this.sampleRate,
    this.channels,
    this.provenance, {
    this.diagnostics,
  });
  final int sampleRate, channels;
  final String provenance;
  final CaptureDiagnostics? diagnostics;
}

class CaptureSession {
  const CaptureSession(this.format, this.pcm);
  final CaptureFormat format;
  final Stream<Uint8List> pcm;
}

class MicrophoneDenied implements Exception {}

abstract interface class AudioCaptureService {
  Future<CaptureSession> start();
  Future<void> stop();
  Future<void> dispose();
}

/// Optional adapter capability. Enumeration may request OS permission; callers
/// must obtain explicit consent first. No PCM is opened by enumeration.
abstract interface class InputSelectableCapture implements AudioCaptureService {
  bool get supportsInputSelection;
  Future<List<CaptureInput>> listInputs();
  void selectInput(CaptureInput? input);
}

/// Handles byte/channels across arbitrary stream boundaries, with at most one
/// incomplete interleaved PCM frame retained. Output is normalized mono.
class Pcm16Decoder {
  Pcm16Decoder(this.channels) {
    if (channels < 1 || channels > 8) {
      throw ArgumentError('Unsupported channels');
    }
    _tail = Uint8List(channels * 2);
    _tailData = ByteData.sublistView(_tail);
  }
  final int channels;
  late final Uint8List _tail;
  late final ByteData _tailData;
  int _tailLength = 0;
  Float32List decode(Uint8List bytes) {
    final frameBytes = channels * 2;
    final frames = (_tailLength + bytes.length) ~/ frameBytes;
    final mono = Float32List(frames);
    var offset = 0, output = 0;
    if (_tailLength > 0) {
      final needed = frameBytes - _tailLength;
      final copied = bytes.length < needed ? bytes.length : needed;
      _tail.setRange(_tailLength, _tailLength + copied, bytes);
      _tailLength += copied;
      offset += copied;
      if (_tailLength < frameBytes) return mono;
      mono[output++] = _sample(_tailData, 0);
      _tailLength = 0;
    }
    // Read complete frames directly from the source; no whole-chunk join copy.
    final data = ByteData.sublistView(bytes);
    while (output < frames) {
      mono[output++] = _sample(data, offset);
      offset += frameBytes;
    }
    _tailLength = bytes.length - offset;
    if (_tailLength > 0) {
      _tail.setRange(0, _tailLength, bytes, offset);
    }
    return mono;
  }

  double _sample(ByteData data, int offset) {
    var sum = 0.0;
    for (var c = 0; c < channels; c++) {
      sum += data.getInt16(offset + c * 2, Endian.little) / 32768;
    }
    return sum / channels;
  }

  void reset() {
    _tail.fillRange(0, _tail.length, 0);
    _tailLength = 0;
  }
}
