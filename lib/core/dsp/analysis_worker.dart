import 'dart:async';
import 'dart:typed_data';

import 'package:voice_dsp/voice_dsp.dart';
import 'package:voice_io/isolate.dart';

import '../audio/audio_capture_service.dart';

abstract interface class AnalysisProcessor {
  /// Newest frame produced from [pcm], if any.
  Future<AnalysisFrame?> process(
    Uint8List pcm,
    int endTimeUs, {
    bool discontinuity = false,
  });

  /// Every frame (one per native hop, ~20 ms) produced from [pcm], oldest
  /// first. Live graphs use this so no pitch measurement is discarded.
  Future<List<AnalysisFrame>> processAll(
    Uint8List pcm,
    int endTimeUs, {
    bool discontinuity = false,
  });
  Future<void> close();
}

/// One persistent isolate. Client permits one request in flight and bounded PCM.
/// Worker owns C pointers; close is acknowledged AFTER destroy/free.
class AnalysisWorker implements AnalysisProcessor {
  AnalysisWorker._(this._isolate, this._receive, this._port);
  final Isolate _isolate;
  final ReceivePort _receive;
  final SendPort _port;
  StreamSubscription<dynamic>? _subscription;
  Completer<List<AnalysisFrame>>? _pending;
  Completer<void>? _closing;
  Future<void>? _closeFuture;
  bool _closed = false;
  static Future<AnalysisWorker> create(CaptureFormat format) async {
    final receive = ReceivePort();
    final ready = Completer<SendPort>();
    AnalysisWorker? worker;
    final subscription = receive.listen((dynamic message) {
      if (message is SendPort) {
        ready.complete(message);
        return;
      }
      if (message is String) {
        final error = StateError(message);
        if (!ready.isCompleted) {
          ready.completeError(error);
          return;
        }
        if (worker?._pending != null) {
          worker!._pending!.completeError(error);
          worker._pending = null;
        }
        return;
      }
      if (message == true) {
        worker?._closing?.complete();
        return;
      }
      worker?._pending?.complete((message as List).cast<AnalysisFrame>());
      worker?._pending = null;
    });
    final isolate = await Isolate.spawn(_run, [receive.sendPort, format]);
    try {
      final port = await ready.future.timeout(const Duration(seconds: 10));
      worker = AnalysisWorker._(isolate, receive, port)
        .._subscription = subscription;
      return worker;
    } catch (_) {
      isolate.kill(priority: Isolate.immediate);
      await subscription.cancel();
      receive.close();
      rethrow;
    }
  }

  @override
  Future<AnalysisFrame?> process(
    Uint8List pcm,
    int endTimeUs, {
    bool discontinuity = false,
  }) => processAll(
    pcm,
    endTimeUs,
    discontinuity: discontinuity,
  ).then((frames) => frames.isEmpty ? null : frames.last);

  @override
  Future<List<AnalysisFrame>> processAll(
    Uint8List pcm,
    int endTimeUs, {
    bool discontinuity = false,
  }) {
    if (_closed || _pending != null) {
      throw StateError('Worker closed or already busy');
    }
    final completer = Completer<List<AnalysisFrame>>();
    _pending = completer;
    _port.send([
      TransferableTypedData.fromList([pcm]),
      endTimeUs,
      discontinuity,
    ]);
    return completer.future.timeout(const Duration(seconds: 5));
  }

  @override
  Future<void> close() {
    if (_closeFuture != null) return _closeFuture!;
    final completion = Completer<void>();
    _closeFuture = completion.future;
    _closed = true;
    _closing = Completer<void>();
    _port.send(null);
    unawaited(() async {
      try {
        await _release();
        completion.complete();
      } catch (error, stack) {
        completion.completeError(error, stack);
      }
    }());
    return completion.future;
  }

  Future<void> _release() async {
    try {
      await _closing!.future.timeout(const Duration(seconds: 5));
    } finally {
      _isolate.kill(priority: Isolate.immediate);
      await _subscription?.cancel();
      _receive.close();
    }
  }
}

void _run(List<Object> args) {
  final parent = args[0] as SendPort, format = args[1] as CaptureFormat;
  NativeDsp? dsp;
  try {
    dsp = NativeDsp(format.sampleRate);
  } catch (e) {
    parent.send(e.toString());
    return;
  }
  final engine = dsp;
  final decoder = Pcm16Decoder(format.channels), receive = ReceivePort();
  receive.listen((dynamic message) {
    if (message == null) {
      engine.dispose();
      decoder.reset();
      receive.close();
      parent.send(true);
      return;
    }
    try {
      final request = message as List;
      if (request[2] as bool) {
        engine.reset();
        decoder.reset();
      }
      final pcm = decoder.decode(
        (request[0] as TransferableTypedData).materialize().asUint8List(),
      );
      // Feed 10 ms slices: the native hop is 20 ms and each call reports only
      // its latest frame, so slices shorter than a hop keep every frame.
      final slice = (format.sampleRate ~/ 100).clamp(1, 8192);
      final frames = <AnalysisFrame>[];
      for (var offset = 0; offset < pcm.length; offset += slice) {
        final end = (offset + slice).clamp(0, pcm.length);
        final time =
            (request[1] as int) -
            (pcm.length - end) * 1000000 ~/ format.sampleRate;
        final frame = engine.process(
          Float32List.sublistView(pcm, offset, end),
          time,
        );
        if (frame != null) frames.add(frame);
      }
      parent.send(frames);
    } catch (e) {
      parent.send(e.toString());
    }
  });
  parent.send(receive.sendPort);
}
