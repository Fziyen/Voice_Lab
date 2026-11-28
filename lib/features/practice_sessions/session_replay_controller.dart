import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import '../../core/audio/screen_awake.dart';
import '../../core/models/analysis_frame.dart';
import '../live_analysis/analysis_view_source.dart';
import '../live_analysis/pitch_trace.dart';
import 'session_analysis.dart';
import 'session_models.dart';

abstract interface class SessionAudioPlayer {
  Stream<Duration> get positions;
  Stream<void> get completed;
  Future<void> source(String path);
  Future<void> resume();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<Duration?> position();
  Future<void> volume(double value);
  Future<void> dispose();
}

class LocalSessionPlayer implements SessionAudioPlayer {
  final _player = AudioPlayer();
  late final _awake = ScreenAwake.whilePlaying(_player);
  LocalSessionPlayer() {
    _awake; // Listening back keeps the screen on while it plays.
    _player.positionUpdater = TimerPositionUpdater(
      interval: const Duration(milliseconds: 100),
      getPosition: _player.getCurrentPosition,
    );
  }
  @override
  Stream<Duration> get positions => _player.onPositionChanged;
  @override
  Stream<void> get completed => _player.onPlayerComplete;
  @override
  Future<void> source(String path) async {
    await _player.setReleaseMode(ReleaseMode.stop);
    await _player.setSource(DeviceFileSource(path));
  }

  @override
  Future<void> resume() => _player.resume();
  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> seek(Duration position) => _player.seek(position);
  @override
  Future<Duration?> position() => _player.getCurrentPosition();
  @override
  Future<void> volume(double value) => _player.setVolume(value);
  @override
  Future<void> dispose() async {
    await _awake.cancel();
    ScreenAwake.release(_player);
    await _player.dispose();
  }
}

typedef ReplayReader =
    Future<ReplayWindow> Function(
      String path,
      int positionUs,
      int durationUs,
      double viewSeconds,
    );

/// One player timeline for all replay panels. No capture adapter is reachable.
/// Segments map via exact frame counts; analysis cells use recorded centres.
class SessionReplayController extends ChangeNotifier
    implements AnalysisViewSource {
  SessionReplayController(
    this.path,
    this.session, {
    SessionAudioPlayer? player,
    ReplayReader? reader,
  }) : _player = player ?? LocalSessionPlayer(),
       _reader = reader ?? readReplayWindow {
    _positions = _player.positions.listen(_position, onError: _fail);
    _completed = _player.completed.listen(
      (_) => unawaited(_command(_next)),
      onError: _fail,
    );
  }
  final String path;
  final PracticeSession session;
  final SessionAudioPlayer _player;
  final ReplayReader _reader;
  late final StreamSubscription<Duration> _positions;
  late final StreamSubscription<void> _completed;
  Future<void> _commands = Future.value();
  Future<void>? _closing, _seekWork;
  int? _requestedSeek;
  late final List<int> _offsets = _segmentOffsets();
  List<int> _segmentOffsets() {
    var frames = 0;
    return session.segments
        .map((s) {
          final at = frames * 1000000 ~/ session.rate;
          frames += s.frames;
          return at;
        })
        .toList(growable: false);
  }

  bool playing = false,
      busy = false,
      _closed = false,
      _reading = false,
      _loaded = false,
      _changing = false;
  String? error;
  int positionUs = 0, _segment = 0, _revision = 0;
  double volume = .6, viewSeconds = 30;
  @override
  double historySeconds = 8;
  void graphZoom(double seconds) {
    historySeconds = seconds.clamp(1, 8);
    _notify();
  }

  ReplayWindow? window;
  @override
  int? get timelineUs => positionUs;
  @override
  bool get active => playing;
  @override
  AnalysisFrame? get current {
    final f = window?.current;
    if (f == null ||
        (positionUs - f.timestampUs).abs() >
            f.hopSize * 1000000 ~/ f.analysisRate ~/ 2) {
      return null;
    }
    return f;
  }

  @override
  List<AnalysisFrame> get history => (window?.frames ?? const <AnalysisFrame>[])
      .where(
        (f) => f.timestampUs >= positionUs - (historySeconds * 1000000).round(),
      )
      .toList(growable: false);
  @override
  List<PitchTracePoint> get pitchTrace => PitchTrace.filterAll(
    history.map(
      (f) => PitchTracePoint(
        f.timestampUs,
        f.silent || f.clipped ? null : f.f0,
        breakBefore: f.clipped,
      ),
    ),
  );
  void _notify() {
    if (!_closed) notifyListeners();
  }

  void _fail(Object e) {
    playing = false;
    error = 'Playback or recorded analysis unavailable: $e';
    _notify();
  }

  int offset(int index) => _offsets[index];
  Future<void> _command(Future<void> Function() body) {
    final next = _commands.then((_) async {
      if (_closed) return;
      busy = true;
      _changing = true;
      _notify();
      try {
        error = null;
        await body();
      } catch (e) {
        _fail(e);
      } finally {
        busy = false;
        _changing = false;
        _notify();
      }
    });
    _commands = next;
    return next;
  }

  Future<void> initialize() async {
    await refresh();
  }

  Future<void> play() => _command(() async {
    if (session.segments.isEmpty) return;
    if (positionUs >= session.durationUs) await _seek(0);
    if (!_loaded) {
      await _player.source('$path/${session.segments[_segment].file}');
      await _player.seek(Duration(microseconds: positionUs - offset(_segment)));
      _loaded = true;
    }
    await _player.volume(volume);
    await _player.resume();
    playing = true;
  });
  Future<void> pause() => _command(() async {
    if (_loaded) {
      await _player.pause();
      final actual = await _player.position();
      if (actual != null) {
        positionUs = (offset(_segment) + actual.inMicroseconds).clamp(
          0,
          session.durationUs,
        );
      }
    }
    playing = false;
    await refresh();
  });
  Future<void> stop() => _command(() async {
    await _player.pause();
    playing = false;
    await _seek(0);
  });
  Future<void> seek(int targetUs) {
    if (_closed) return Future.value();
    _requestedSeek = targetUs.clamp(0, session.durationUs);
    positionUs = _requestedSeek!;
    window = null;
    _revision++;
    _notify();
    if (_seekWork != null) return _seekWork!;
    final complete = Completer<void>();
    _seekWork = complete.future;
    unawaited(() async {
      try {
        await _command(() async {
          while (_requestedSeek != null && !_closed) {
            final at = _requestedSeek!;
            _requestedSeek = null;
            await _seek(at);
          }
        });
        complete.complete();
      } catch (e, stack) {
        complete.completeError(e, stack);
      } finally {
        _seekWork = null;
      }
    }());
    return complete.future;
  }

  Future<void> _seek(int requested) async {
    if (session.segments.isEmpty) return;
    var low = 0, high = session.segments.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (offset(mid) <= requested) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    final index = (low - 1).clamp(0, session.segments.length - 1);
    await _player.pause();
    if (!_loaded || index != _segment) {
      _segment = index;
      await _player.source('$path/${session.segments[index].file}');
      _loaded = true;
    }
    await _player.seek(
      Duration(
        microseconds: (requested - offset(index)).clamp(
          0,
          session.segments[index].frames * 1000000 ~/ session.rate,
        ),
      ),
    );
    positionUs = _requestedSeek ?? requested;
    if (requested >= session.durationUs) playing = false;
    if (playing && !_closed && _requestedSeek == null) await _player.resume();
    await refresh();
  }

  Future<void> _next() async {
    if (!playing) return;
    if (_segment + 1 >= session.segments.length) {
      playing = false;
      positionUs = session.durationUs;
      await refresh();
      return;
    }
    _segment++;
    positionUs = offset(_segment);
    _loaded = false;
    await _player.source('$path/${session.segments[_segment].file}');
    _loaded = true;
    await _player.resume();
    await refresh();
  }

  void _position(Duration local) {
    if (_closed || _changing || !playing) return;
    positionUs = (offset(_segment) + local.inMicroseconds).clamp(
      offset(_segment),
      offset(_segment) +
          session.segments[_segment].frames * 1000000 ~/ session.rate,
    );
    unawaited(refresh());
    _notify();
  }

  Future<void> setVolume(double value) => _command(() async {
    volume = value.clamp(0, 1);
    await _player.volume(volume);
  });
  Future<void> zoom(double seconds) async {
    viewSeconds = seconds.clamp(1, 3600);
    await refresh();
  }

  Future<void> refresh() async {
    _revision++;
    if (_reading || _closed) return;
    _reading = true;
    try {
      while (!_closed) {
        final revision = _revision, at = positionUs;
        final next = await _reader(path, at, session.durationUs, viewSeconds);
        if (_closed) break;
        if (revision == _revision) {
          window = next;
          _notify();
          break;
        }
      }
    } catch (e) {
      if (!_closed) {
        window = null;
        _fail(e);
      }
    } finally {
      _reading = false;
    }
  }

  Future<void> close() {
    if (_closing != null) return _closing!;
    _closed = true;
    _revision++;
    return _closing = () async {
      await _commands;
      await _positions.cancel();
      await _completed.cancel();
      await _player.dispose();
    }();
  }

  @override
  void dispose() {
    unawaited(close());
    super.dispose();
  }
}
