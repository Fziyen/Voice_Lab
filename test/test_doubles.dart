import 'dart:async';
import 'dart:typed_data';

import 'package:voice_trainer/core/audio/audio_capture_service.dart';
import 'package:voice_trainer/core/audio/microphone_permission_service.dart';
import 'package:voice_trainer/core/dsp/analysis_worker.dart';
import 'package:voice_trainer/core/models/analysis_frame.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_controller.dart';

class FakeMicrophonePermission implements MicrophonePermissionService {
  FakeMicrophonePermission({this.allowed = true});
  bool allowed;
  int requests = 0;
  @override
  Future<bool> request() async {
    requests++;
    return allowed;
  }
}

class FakeCapture implements AudioCaptureService {
  bool denied = false, capturing = false, disposed = false;
  int stops = 0;
  Completer<void>? permission;
  final streams = <StreamController<Uint8List>>[];
  StreamController<Uint8List> get stream => streams.last;
  @override
  Future<CaptureSession> start() async {
    await permission?.future;
    if (denied) throw MicrophoneDenied();
    capturing = true;
    final stream = StreamController<Uint8List>.broadcast(sync: true);
    streams.add(stream);
    return CaptureSession(
      const CaptureFormat(48000, 1, 'Test PCM'),
      stream.stream,
    );
  }

  @override
  Future<void> stop() async {
    stops++;
    capturing = false;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    capturing = false;
    for (final s in streams) {
      unawaited(s.close());
    }
  }
}

class FakeProcessor implements AnalysisProcessor {
  AnalysisFrame? next;
  bool closed = false;
  int requests = 0;
  Uint8List? lastBytes;
  int? lastTime;
  bool sawGap = false;
  @override
  Future<AnalysisFrame?> process(
    Uint8List pcm,
    int endTimeUs, {
    bool discontinuity = false,
  }) async {
    requests++;
    lastBytes = pcm;
    lastTime = endTimeUs;
    sawGap |= discontinuity;
    return next;
  }

  @override
  Future<List<AnalysisFrame>> processAll(
    Uint8List pcm,
    int endTimeUs, {
    bool discontinuity = false,
  }) async {
    final frame = await process(pcm, endTimeUs, discontinuity: discontinuity);
    return frame == null ? const [] : [frame];
  }

  @override
  Future<void> close() async {
    closed = true;
  }
}

AnalysisFrame testFrame({
  double? f0 = 180,
  List<double>? formants = const [700, 1100, 2500],
  int time = 100000,
}) => AnalysisFrame(
  timestampUs: time,
  sampleRate: 48000,
  analysisRate: 10000,
  frameSize: 500,
  hopSize: 200,
  fftSize: 1024,
  flags: formants == null ? 8 : 0,
  rmsDb: -20,
  f0: f0,
  periodicity: f0 == null ? 0 : 0.99,
  formants: formants,
  spectrumDb: List.filled(513, -80),
);

/// A live controller whose current frame is set directly by the test.
class ReadoutSource extends LiveAnalysisController {
  ReadoutSource() : super(FakeCapture());
  void publish(AnalysisFrame? frame) {
    state = CaptureState.active;
    current = frame;
    history.clear();
    if (frame != null) history.add(frame);
    notifyListeners();
  }
}
