import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:voice_io/io.dart' show Platform;

import '../../core/audio/audio_capture_service.dart';
import '../live_analysis/live_analysis_controller.dart';
import 'audio_import.dart';
import 'practice_log.dart';
import 'session_analysis.dart';
import 'session_models.dart';
import 'session_repository.dart';
import 'session_setup.dart';
import 'streaming_session_writer.dart';

enum PracticeState {
  ready,
  starting,
  recording,
  paused,
  finalizing,
  results,
  error,
  closed,
}

/// Owns the microphone, disk and analysis of a practice session, independent
/// of the visible view. Operations share one future.
class PracticeSessionController extends ChangeNotifier {
  PracticeSessionController(
    AudioCaptureService capture,
    this.repository, {
    ProcessorFactory? processorFactory,
    PracticeLog? practiceLog,
  }) : practiceLog = practiceLog ?? PracticeLog() {
    _capture = _RecordingCapture(capture, this);
    live = LiveAnalysisController(
      _capture,
      processorFactory: processorFactory,
      practiceLog: this.practiceLog,
    );
    live.addListener(_onLive);
  }
  final SessionRepository repository;

  /// Records practice time for the streak, whether or not it is saved.
  final PracticeLog practiceLog;
  late final _RecordingCapture _capture;
  late final LiveAnalysisController live;
  StreamingSessionWriter? writer;
  PracticeSession? session;
  PracticeState state = PracticeState.ready;
  String? error;
  double progress = 0;
  AnalysisCancellation? _analysisCancellation;
  void cancelAnalysis() => _analysisCancellation?.cancel();
  bool consent = false, saved = false, _disposed = false;
  Future<void>? _operation;
  PitchCategories categories = const PitchCategories();
  int get durationUs =>
      (writer?.frames ?? session?.frames ?? 0) *
      1000000 ~/
      (session?.rate ?? 48000);
  bool get busy => _operation != null;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _own(Future<void> Function() action) {
    if (_operation != null) return _operation!;
    final complete = Completer<void>();
    _operation = complete.future;
    unawaited(() async {
      try {
        await action();
        complete.complete();
      } catch (e) {
        error = e.toString();
        state = session?.summary != null && !live.active
            ? PracticeState.results
            : PracticeState.error;
        complete.complete();
      } finally {
        _operation = null;
        _notify();
      }
    }());
    return complete.future;
  }

  void _onLive() {
    _notify();
    if ((live.state == CaptureState.error ||
            live.state == CaptureState.denied) &&
        state == PracticeState.recording &&
        !busy) {
      error = live.message;
      unawaited(stop(interruption: live.message));
    }
  }

  Future<void> start() => _own(() async {
    if (_disposed ||
        !consent ||
        !categories.valid ||
        (state != PracticeState.ready &&
            state != PracticeState.paused &&
            !(state == PracticeState.error && session == null))) {
      return;
    }
    state = PracticeState.starting;
    error = null;
    _notify();
    await live.start();
    if (live.active) {
      state = PracticeState.recording;
    } else {
      state = PracticeState.error;
      error = live.message;
    }
  });

  /// Notes the passage on screen while recording (once per session), so
  /// comparisons can tell readings of different texts apart. It's saved
  /// with the session at the next pause or stop.
  void noteReading(String passage) {
    final s = session, setup = s?.setup;
    if (setup == null || setup.passage != null) return;
    if (state != PracticeState.recording) return;
    session = s!.copy(setup: setup.withPassage(passage));
  }

  Future<void> pause() => _own(() async {
    if (state != PracticeState.recording) return;
    await live.stop();
    await _checkpoint();
    if (live.state == CaptureState.error) throw StateError(live.message);
    state = PracticeState.paused;
  });
  Future<void> _checkpoint() async {
    if (session == null || writer == null) return;
    session = session!.copy(segments: List.of(writer!.segments));
    await repository.write(session!);
  }

  Future<void> stop({String? interruption}) async {
    // A lifecycle/Stop request during permission waits for start, then releases.
    // Never claim a pending OS operation was cancelled safely by a UI timeout.
    if (busy) {
      if (state == PracticeState.starting) {
        unawaited(live.stop());
      }
      await _operation;
      return stop(interruption: interruption);
    }
    return _own(() async {
      if (state == PracticeState.results || state == PracticeState.closed) {
        return;
      }
      state = PracticeState.finalizing;
      _notify();
      await live.stop();
      await writer?.close();
      await _checkpoint();
      if (session == null || session!.frames == 0) {
        state = PracticeState.error;
        error = error ?? 'No complete audio was recorded.';
        return;
      }
      session = session!.copy(
        interruption: interruption ?? writer?.failure?.toString(),
      );
      _logPractice(session!);
      await repository.write(session!);
      await _analyze();
    });
  }

  void _logPractice(PracticeSession s) {
    try {
      unawaited(
        practiceLog
            .record(s.id, s.created, s.durationUs)
            .catchError((Object _) {}),
      );
    } catch (_) {
      // Streak logging is best-effort; recording never depends on it.
    }
  }

  Future<void> _analyze({double from = 0}) async {
    state = PracticeState.finalizing;
    progress = from;
    _notify();
    _analysisCancellation ??= AnalysisCancellation();
    if (_analysisCancellation!.cancelled) {
      _analysisCancellation = AnalysisCancellation();
    }
    session = await analyzeSession(
      repository.directory(session!.id, saved: saved).path,
      session!,
      cancellation: _analysisCancellation,
      key: repository.key,
      onProgress: (p) {
        progress = from + p * (1 - from);
        _notify();
      },
    );
    await repository.write(session!, saved: saved);
    state = PracticeState.results;
  }

  Future<void> open(PracticeSession value, {required bool isSaved}) =>
      _own(() async {
        session = value;
        saved = isSaved;
        if (value.summary == null) {
          session = await repository.recover(value.id);
          await _analyze();
        } else {
          state = PracticeState.results;
        }
      });
  Future<void> retryAnalysis() => _own(_analyze);

  /// Converts the audio file at [path] (WAV, M4A, AAC, MP3…) into the same
  /// encrypted storage a recording uses, then analyses it. The session is
  /// dated when the file says it was recorded, if it does. The source file is
  /// never changed; on failure or Cancel nothing is kept.
  Future<void> importAudio(String path, String name) => _own(() async {
    if (state != PracticeState.ready || session != null) return;
    state = PracticeState.finalizing;
    progress = 0;
    error = null;
    _notify();
    final id = 'i${DateTime.now().microsecondsSinceEpoch}';
    final dir = repository.directory(id);
    _analysisCancellation = AnalysisCancellation();
    try {
      await dir.create(recursive: true);
      final audio = await importAudioFile(
        path,
        dir.path,
        repository.key,
        cancellation: _analysisCancellation,
        onProgress: (p) {
          progress = p * importShare;
          _notify();
        },
      );
      session = PracticeSession(
        id: id,
        created: audio.recordedAt ?? DateTime.now(),
        rate: audio.rate,
        channels: audio.channels,
        segments: audio.segments,
        categories: categories,
        name: name,
        imported: true,
        importSource: ImportSource(
          format: audio.format,
          rate: audio.sourceRate,
          kbps: audio.kbps,
        ),
      );
      await repository.write(session!);
      await _analyze(from: importShare);
    } catch (_) {
      session = null;
      try {
        await repository.delete(id);
      } catch (_) {
        // Best effort: an unreadable leftover shows as damaged in History.
      }
      rethrow;
    }
  });

  /// Share of the progress bar used by converting the file.
  static const importShare = .25;
  Future<void> save(String name, String notes) => _own(() async {
    if (state != PracticeState.results || saved) return;
    final value = session!.copy(
      name: name.trim().isEmpty ? 'Practice session' : name.trim(),
      notes: notes,
    );
    await repository.save(value);
    session = value;
    saved = true;
  });
  Future<void> updateNotes(String name, String notes) => _own(() async {
    if (session == null) return;
    final value = session!.copy(
      name: name.trim().isEmpty ? 'Practice session' : name.trim(),
      notes: notes,
    );
    await repository.write(value, saved: saved);
    session = value;
  });
  Future<void> discard() async {
    if (busy) await _operation;
    await _own(() async {
      await live.stop();
      await writer?.close();
      if (session != null) await repository.delete(session!.id, saved: saved);
      state = PracticeState.closed;
    });
  }

  Future<void> shutdown() async {
    if (busy) await _operation;
    await live.shutdown();
    await writer?.close();
  }

  @override
  void dispose() {
    _disposed = true;
    live.removeListener(_onLive);
    live.dispose();
    // Route awaits shutdown before releasing this controller.
    super.dispose();
  }
}

class _RecordingCapture implements AudioCaptureService {
  _RecordingCapture(this.raw, this.owner);
  final AudioCaptureService raw;
  final PracticeSessionController owner;
  bool accepting = false;
  @override
  Future<CaptureSession> start() async {
    final s = await raw.start();
    try {
      if (owner.session == null) {
        final id = 's${DateTime.now().microsecondsSinceEpoch}';
        owner.session = PracticeSession(
          id: id,
          created: DateTime.now(),
          rate: s.format.sampleRate,
          channels: s.format.channels,
          segments: const [],
          categories: owner.categories,
          setup: SessionSetup.capture(
            Platform.operatingSystem,
            s.format.diagnostics,
          ),
        );
        await owner.repository.write(owner.session!);
        owner.writer = StreamingSessionWriter(
          owner.repository.directory(id),
          s.format.sampleRate,
          s.format.channels,
          onFailure: (e) {
            owner.error = 'Recording write failed: $e';
            unawaited(owner.stop(interruption: owner.error));
          },
        );
      } else if (s.format.sampleRate != owner.session!.rate ||
          s.format.channels != owner.session!.channels) {
        throw StateError(
          'Input format changed; finish this session before starting another.',
        );
      }
      accepting = true;
      return CaptureSession(
        s.format,
        s.pcm.map((bytes) {
          if (accepting) owner.writer!.add(bytes);
          return bytes;
        }),
      );
    } catch (_) {
      await raw.stop();
      rethrow;
    }
  }

  @override
  Future<void> stop() async {
    await raw.stop();
    accepting = false;
    await owner.writer?.pause();
  }

  @override
  Future<void> dispose() => raw.dispose();
}
