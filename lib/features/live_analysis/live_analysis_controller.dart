import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:voice_io/io.dart' show Platform;

import '../../core/audio/audio_capture_service.dart';
import '../../core/audio/audio_operation_trace.dart';
import '../../core/audio/pcm16_buffer.dart';
import '../../core/audio/quiet_input_detector.dart';
import '../../core/dsp/analysis_worker.dart';
import '../../core/models/analysis_frame.dart';
import '../../core/storage/input_boost_store.dart';
import '../practice_sessions/practice_log.dart';
import '../practice_sessions/session_models.dart' show PitchDistribution;
import 'analysis_view_source.dart';
import 'pitch_trace.dart';

enum CaptureState { stopped, starting, active, stopping, denied, error }

typedef ProcessorFactory =
    Future<AnalysisProcessor> Function(CaptureFormat format);

class LiveAnalysisController extends ChangeNotifier
    implements AnalysisViewSource {
  LiveAnalysisController(
    this.capture, {
    ProcessorFactory? processorFactory,
    int Function()? clockUs,
    PracticeLog? practiceLog,
    DateTime Function()? now,
    InputBoostStore? inputBoost,
  }) : _factory = processorFactory ?? AnalysisWorker.create,
       _clockUs = clockUs,
       _practiceLog = practiceLog,
       _now = now,
       _boostStore = inputBoost;

  /// Set only where Live should watch for a microphone that hears speech
  /// too quietly (Android's Live tab); null elsewhere, so nothing watches.
  final InputBoostStore? _boostStore;
  InputBoostStore? get inputBoostStore => _boostStore;

  /// The store Live watches with: Android only, where some phones deliver
  /// the unprocessed microphone too quietly.
  static InputBoostStore? liveInputBoost() =>
      Platform.isAndroid ? LocalInputBoostStore() : null;
  QuietInputDetector? _quietDetector;

  /// The boost to offer, in dB, once the microphone looked too quiet to
  /// hear speech; null otherwise. Offered at most until answered.
  double? quietBoostOffer;

  /// The boost the capture applied, in dB; null when there is none.
  double? get inputBoostDb => format?.diagnostics?.inputBoostDb;

  /// Saves the offered boost and restarts the microphone so it applies now.
  Future<void> acceptQuietBoost() async {
    final offer = quietBoostOffer, store = _boostStore;
    if (offer == null || store == null) return;
    quietBoostOffer = null;
    _notify();
    await store.save(InputBoost(boostDb: offer, enabled: true));
    if (active) {
      await stop();
      await start();
    }
  }

  /// Remembers the answer: Live won't offer again; Settings keeps a switch.
  Future<void> declineQuietBoost() async {
    final offer = quietBoostOffer, store = _boostStore;
    if (offer == null || store == null) return;
    quietBoostOffer = null;
    _notify();
    await store.save(InputBoost(boostDb: offer, offerDeclined: true));
  }

  /// Watch only when no boost was ever offered.
  Future<QuietInputDetector?> _watchQuietInput() async {
    final store = _boostStore;
    if (store == null) return null;
    try {
      final boost = await store.load();
      return boost.offered ? null : QuietInputDetector();
    } catch (_) {
      return null;
    }
  }

  /// Where a day the microphone heard you speak is noted for the streak;
  /// defaults to the device's practice log.
  final PracticeLog? _practiceLog;
  final DateTime Function()? _now;

  /// Clear voice the microphone must hear before the day counts toward the
  /// streak: about a word.
  static const spokenForStreak = Duration(milliseconds: 500);
  int _spokenUs = 0;
  String? _creditedDay;
  final AudioCaptureService capture;
  final ProcessorFactory _factory;
  // Injectable monotonic clock (microseconds) for deterministic timeout tests.
  final int Function()? _clockUs;
  CaptureState state = CaptureState.stopped;
  String message = 'Microphone off';
  CaptureFormat? format;
  @override
  AnalysisFrame? current;
  @override
  final List<AnalysisFrame> history = [];
  final _pitchTrace = PitchTrace();
  @override
  List<PitchTracePoint> get pitchTrace => _pitchTrace.points;
  AnalysisProcessor? _processor;
  StreamSubscription<Uint8List>? _audio;
  Timer? _timer;
  Future<void>? _starting, _stopping, _shutdownFuture;
  Pcm16Buffer? _buffer;
  int _epoch = 0, droppedBatches = 0;
  int? _processingEpoch;
  bool _disposed = false, _lossUiDirty = false, _breakNext = false;
  final Stopwatch _clock = Stopwatch()..start();
  int get _nowUs => _clockUs?.call() ?? _clock.elapsedMicroseconds;
  static const _gapMessage =
      'Microphone active • audio gap; acquiring analysis';
  int _lastArrivalUs = 0;

  /// Eight seconds of 20 ms hops plus slack.
  static const maxHistory = 450;

  /// When the newest frame was published, so graphs scroll smoothly between
  /// batches.
  int frameArrivalUs = 0;
  int get clockUs => _nowUs;
  double publicationAgeMs = 0;
  double processingMs = 0;
  @override
  int? get timelineUs => null;
  @override
  double get historySeconds => 8;
  @override
  bool get active => state == CaptureState.active;

  /// Notes today in the practice log once enough clear voice is heard, in
  /// any tool that uses the microphone.
  void _heard(AnalysisFrame f) {
    if (PitchDistribution.clearPitch(f) == null || f.analysisRate <= 0) return;
    _spokenUs += f.hopSize * 1000000 ~/ f.analysisRate;
    if (_spokenUs < spokenForStreak.inMicroseconds) return;
    _spokenUs = 0;
    final now = (_now ?? DateTime.now)();
    final day = PracticeLog.dayKey(now);
    if (day == _creditedDay) return;
    _creditedDay = day;
    try {
      unawaited(
        (_practiceLog ?? PracticeLog())
            .markSpoke(now)
            .catchError((Object _) {}),
      );
    } catch (_) {
      // The streak is best-effort; analysis never depends on it.
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> start() {
    if (_disposed ||
        _shutdownFuture != null ||
        _starting != null ||
        _stopping != null ||
        active) {
      return Future.value();
    }
    final epoch = ++_epoch;
    final completion = Completer<void>();
    // Register ownership BEFORE synchronous listeners can request Start/Stop.
    _starting = completion.future;
    state = CaptureState.starting;
    message = 'Requesting microphone permission';
    _notify();
    unawaited(() async {
      try {
        await _start(epoch);
        completion.complete();
      } catch (error, stack) {
        completion.completeError(error, stack);
      } finally {
        _starting = null;
      }
    }());
    return completion.future;
  }

  Future<void> _start(int epoch) async {
    if (epoch != _epoch || _disposed) return;
    try {
      traceAudioOperation('live.capture.start');
      final session = await capture.start();
      traceAudioOperation('live.capture.ready');
      if (epoch != _epoch || _disposed) return;
      format = session.format;
      traceAudioOperation('live.worker.create');
      _processor = await _factory(session.format);
      traceAudioOperation('live.worker.ready');
      if (epoch != _epoch || _disposed) return;
      // A full second of slack: a slow analysis pass on a busy phone catches
      // up instead of losing audio.
      final watch = await _watchQuietInput();
      if (epoch != _epoch || _disposed) return;
      _quietDetector = watch;
      final ingress = Pcm16Buffer(session.format, maxMilliseconds: 1000);
      _buffer = ingress;
      droppedBatches = 0;
      processingMs = publicationAgeMs = 0;
      _lastArrivalUs = _nowUs;
      _lossUiDirty = false;
      state = CaptureState.active;
      message = 'Microphone active • local processing';
      _audio = session.pcm.listen(
        (bytes) {
          if (epoch != _epoch || !active || bytes.isEmpty) return;
          _lastArrivalUs = _nowUs;
          if (ingress.add(bytes)) {
            droppedBatches++;
            final invalidate = current != null || message != _gapMessage;
            // Lost audio blanks the live readout and breaks the line, but
            // what was already measured stays on the graphs.
            current = null;
            _breakNext = true;
            message = _gapMessage;
            // Blank the readouts at once; further losses update at the display rate.
            _lossUiDirty = !invalidate;
            if (invalidate) _notify();
          }
        },
        onError: (Object error) {
          unawaited(stop(error: 'Microphone stream failed: $error'));
        },
        onDone: () {
          if (epoch == _epoch && active) {
            unawaited(stop(error: 'Microphone stream ended'));
          }
        },
      );
      _timer = Timer.periodic(
        const Duration(milliseconds: 50),
        (_) => unawaited(_tick(epoch)),
      );
      _notify();
    } on MicrophoneDenied {
      if (epoch == _epoch) {
        await _release();
        state = CaptureState.denied;
        message = kIsWeb
            ? 'Microphone permission denied. Allow it in your browser\'s site settings, then retry.'
            : 'Microphone permission denied. Enable it in system settings, then retry.';
        _notify();
      }
    } catch (e) {
      if (epoch == _epoch) {
        await _release();
        state = CaptureState.error;
        message = 'Unable to start: $e';
        _notify();
      }
    }
  }

  Future<void> _tick(int epoch) async {
    if (epoch != _epoch || !active) return;
    if (_nowUs - _lastArrivalUs > 2000000) {
      await stop(
        error: 'No audio from device. Check the microphone and retry.',
      );
      return;
    }
    if (_lossUiDirty) {
      _lossUiDirty = false;
      _notify();
      if (epoch != _epoch || !active) return;
    }
    if (_processingEpoch == epoch) return;
    final ingress = _buffer!;
    final batch = ingress.take();
    if (batch == null) return;
    _processingEpoch = epoch;
    final arrivalUs = _lastArrivalUs;
    final watch = Stopwatch()..start();
    try {
      final frames = await _processor!.processAll(
        batch.bytes,
        batch.endTimeUs,
        discontinuity: batch.discontinuity,
      );
      // A dropped region invalidates even a result already being computed.
      // Session guards alone cannot prevent pre-gap values reappearing.
      if (epoch != _epoch ||
          !active ||
          batch.generation != ingress.generation) {
        return;
      }
      processingMs = watch.elapsedMicroseconds / 1000;
      if (frames.isNotEmpty) {
        final frame = frames.last;
        // From PCM arrival to publication, including window-centre age; excludes
        // unknown hardware input latency.
        publicationAgeMs =
            (_nowUs - arrivalUs + batch.endTimeUs - frame.timestampUs) / 1000;
        current = frame;
        message = 'Microphone active • local processing';
        for (final f in frames) {
          _pitchTrace.add(
            f.timestampUs,
            f.silent || f.clipped ? null : f.f0,
            discontinuity: f.clipped || _breakNext,
          );
          _breakNext = false;
          history.add(f);
          _heard(f);
          final offer = _quietDetector?.add(f.rmsDb);
          if (offer != null) {
            quietBoostOffer = offer;
            _quietDetector = null;
          }
        }
        history.removeWhere((f) => frame.timestampUs - f.timestampUs > 8000000);
        if (history.length > maxHistory) {
          history.removeRange(0, history.length - maxHistory);
        }
        frameArrivalUs = _nowUs;
      }
      _lossUiDirty = false;
      _notify();
    } catch (e) {
      if (epoch == _epoch) unawaited(stop(error: 'Analysis failed: $e'));
    } finally {
      if (_processingEpoch == epoch) _processingEpoch = null;
    }
  }

  Future<void> stop({String? error}) {
    if (_stopping != null) return _stopping!;
    final completion = Completer<void>();
    _stopping = completion.future;
    if (_starting == null && _processor == null && _audio == null && !active) {
      current = null;
      history.clear();
      _pitchTrace.reset();
      _buffer?.clear();
      format = null;
      state = error == null ? CaptureState.stopped : CaptureState.error;
      message = error ?? 'Microphone off • analysis cleared';
      _notify();
      _stopping = null;
      completion.complete();
      return completion.future;
    }
    ++_epoch;
    state = CaptureState.stopping;
    message = 'Stopping microphone';
    _timer?.cancel();
    _timer = null;
    current = null;
    history.clear();
    _pitchTrace.reset();
    _buffer?.clear();
    _notify();
    unawaited(() async {
      try {
        await _stop(error);
        completion.complete();
      } catch (failure, stack) {
        completion.completeError(failure, stack);
      } finally {
        _stopping = null;
      }
    }());
    return completion.future;
  }

  Future<void> _stop(String? error) async {
    traceAudioOperation('live.stop.await_start');
    await _starting; // Serialize Stop with an OS permission/start request.
    final cleanupError = await _release();
    current = null;
    history.clear();
    _pitchTrace.reset();
    _buffer?.clear();
    format = null;
    final failure = error ?? cleanupError;
    state = failure == null ? CaptureState.stopped : CaptureState.error;
    message = failure ?? 'Microphone off • analysis cleared';
    _notify();
  }

  Future<String?> _release() async {
    String? failure;
    try {
      traceAudioOperation('live.release.capture');
      await capture.stop();
      traceAudioOperation('live.release.capture_done');
    } catch (e) {
      failure = 'Microphone stop failed: $e';
    }
    try {
      await _audio?.cancel();
    } catch (e) {
      failure ??= 'Audio subscription cleanup failed: $e';
    }
    _audio = null;
    try {
      await _processor?.close();
      traceAudioOperation('live.release.worker_done');
    } catch (e) {
      failure ??= 'Worker cleanup failed: $e';
    }
    _processor = null;
    _quietDetector = null;
    quietBoostOffer = null;
    _buffer?.clear();
    _buffer = null;
    current = null;
    history.clear();
    _pitchTrace.reset();
    return failure;
  }

  Future<void> shutdown() {
    if (_shutdownFuture != null) return _shutdownFuture!;
    final completion = Completer<void>();
    _shutdownFuture = completion.future;
    unawaited(() async {
      try {
        await _shutdown();
        completion.complete();
      } catch (error, stack) {
        completion.completeError(error, stack);
      }
    }());
    return completion.future;
  }

  Future<void> _shutdown() async {
    await stop();
    try {
      await capture.dispose();
    } catch (e) {
      state = CaptureState.error;
      message = 'Microphone disposal failed: $e';
      _notify();
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    unawaited(shutdown());
    _disposed = true;
    super.dispose();
  }
}
