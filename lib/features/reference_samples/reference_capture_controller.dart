import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:voice_io/isolate.dart';

import '../../core/audio/audio_capture_service.dart';
import '../../core/audio/local_playback_service.dart';
import 'reference_export_service.dart';
import 'reference_sample_store.dart';
import 'reference_setup.dart';
import 'reference_take.dart';

enum ReferenceCaptureState {
  ready,
  starting,
  recording,
  stopping,
  review,
  saving,
  error,
}

/// Independent, explicit recording workflow. Ordinary analysis never retains
/// audio. Here Stop keeps one bounded take in RAM; only Save writes it to disk.
class ReferenceCaptureController extends ChangeNotifier {
  ReferenceCaptureController(
    this.capture,
    this.store, {
    this.initialVowel = 'a',
    this.playback,
    this.exporter,
    DateTime? audioConsentAcceptedAt,
  }) : vowel = initialVowel,
       _appConsentAt = audioConsentAcceptedAt?.toUtc() {
    consent = _appConsentAt != null;
    _consentAt = _appConsentAt;
    _firstRunConsent = consent;
  }
  final AudioCaptureService capture;
  final ReferenceSampleStore store;
  final String initialVowel;
  final LocalPlaybackService? playback;
  final ReferenceExportService? exporter;
  final DateTime? _appConsentAt;
  bool _firstRunConsent = false;
  String? playingId;
  String mediaMessage =
      'Playback and export use saved samples only. Microphone stays off.';
  Future<void>? _playing, _endingPlayback, _exporting, _deleting;
  StreamSubscription<void>? _playbackCompletion;
  int _mediaEpoch = 0;
  bool _mediaFault = false;
  bool get mediaBusy =>
      _playing != null ||
      _endingPlayback != null ||
      _exporting != null ||
      _deleting != null ||
      playingId != null;
  bool canPlay(SavedReferenceSample sample) =>
      playback != null &&
      !sample.incomplete &&
      !busy &&
      !_disposed &&
      _shutdown == null &&
      !_mediaFault;
  bool canExport(SavedReferenceSample sample) =>
      exporter != null &&
      !sample.incomplete &&
      !busy &&
      !_disposed &&
      _shutdown == null &&
      !_mediaFault;
  String vowel, participant = 'participant-01', session = 'session-01';
  bool consent = false, loadingSamples = false;
  String message =
      'Microphone off. Nothing is saved until you press Save sample.';
  String? storageError;
  List<CaptureInput> inputs = const [];
  CaptureInput? selectedInput;
  String inputMessage =
      'System default requested. Actual input route is unverified.';
  String? setupError;
  ReferenceSetup setup = const ReferenceSetup();
  ReferenceSetup? _setupAtStart;
  String _microphoneNote = '', _environmentNote = '', _distanceNote = '';
  Future<void>? _listingInputs;
  bool get inputSelectionSupported =>
      capture is InputSelectableCapture &&
      (capture as InputSelectableCapture).supportsInputSelection;
  bool get canConfigureSetup =>
      !_disposed && _shutdown == null && !busy && take == null;
  bool get canListInputs =>
      canConfigureSetup && consent && inputSelectionSupported;
  bool get listingInputs => _listingInputs != null;
  ReferenceCaptureState state = ReferenceCaptureState.ready;
  ReferenceTake? take;
  List<SavedReferenceSample> samples = const [];
  CaptureFormat? _format;
  DateTime? _consentAt, _recordedAt, _lastBytes;
  final _buffer = BytesBuilder();
  StreamSubscription<Uint8List>? _audio;
  Timer? _timer;
  Future<void>? _starting, _stopping, _saving, _discarding, _shutdown;
  int _epoch = 0;
  bool _disposed = false;
  bool get recording => state == ReferenceCaptureState.recording;
  bool get busy =>
      mediaBusy ||
      _mediaFault ||
      state == ReferenceCaptureState.starting ||
      state == ReferenceCaptureState.stopping ||
      state == ReferenceCaptureState.saving ||
      _starting != null ||
      _stopping != null ||
      _saving != null ||
      _discarding != null ||
      _listingInputs != null ||
      recording;
  bool get validIdentity =>
      LocalReferenceSampleStore.validIdentity(participant) &&
      LocalReferenceSampleStore.validIdentity(session);
  bool get canRecord =>
      !_disposed &&
      _shutdown == null &&
      !busy &&
      consent &&
      validIdentity &&
      setupError == null;
  bool get canSave =>
      !_disposed &&
      _shutdown == null &&
      !busy &&
      consent &&
      take != null &&
      take!.seconds >= 2.2;
  double get seconds =>
      take?.seconds ??
      (_format == null
          ? 0
          : _buffer.length / (_format!.sampleRate * _format!.channels * 2));
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  // Register resource ownership before work can synchronously notify listeners.
  Future<void> _ownOperation(
    Future<void> Function() work,
    void Function(Future<void>?) owner,
  ) {
    final completion = Completer<void>();
    owner(completion.future);
    unawaited(() async {
      try {
        await work();
        completion.complete();
      } catch (error, stack) {
        completion.completeError(error, stack);
      } finally {
        owner(null);
        _notify();
      }
    }());
    return completion.future;
  }

  void setIdentity({String? participant, String? session, String? vowel}) {
    if (busy) return;
    this.participant = participant ?? this.participant;
    this.session = session ?? this.session;
    this.vowel = vowel ?? this.vowel;
    take = null;
    state = ReferenceCaptureState.ready;
    // The first-run agreement covers this user's local reference recordings.
    // Manual grants retain their original identity-specific behavior.
    if (!_firstRunConsent && (participant != null || session != null)) {
      consent = false;
      _consentAt = null;
    }
    _notify();
  }

  void setSetup({String? microphone, String? environment, String? distance}) {
    if (!canConfigureSetup) return;
    _microphoneNote = microphone ?? _microphoneNote;
    _environmentNote = environment ?? _environmentNote;
    _distanceNote = distance ?? _distanceNote;
    try {
      final value = _distanceNote.trim();
      final parsed = value.isEmpty ? null : double.tryParse(value);
      if (value.isNotEmpty && parsed == null) {
        throw const FormatException(
          'Enter distance in centimetres or leave it blank.',
        );
      }
      final candidate = ReferenceSetup(
        microphone: _microphoneNote.trim(),
        environment: _environmentNote.trim(),
        distanceCm: parsed,
      );
      candidate.validate();
      setup = candidate;
      setupError = null;
    } on FormatException catch (error) {
      setupError = error.message;
    }
    _notify();
  }

  Future<void> listInputs() {
    if (!canListInputs) return Future.value();
    final epoch = _epoch;
    inputMessage =
        'Requesting permission to list microphones; no capture starts.';
    _listingInputs = _listInputs(epoch).whenComplete(() {
      _listingInputs = null;
      _notify();
    });
    _notify();
    return _listingInputs!;
  }

  Future<void> _listInputs(int epoch) async {
    try {
      final available = await (capture as InputSelectableCapture).listInputs();
      if (epoch != _epoch || _disposed || !consent) return;
      inputs = List.unmodifiable(available);
      inputMessage =
          selectedInput != null && !inputs.any((d) => d.id == selectedInput!.id)
          ? 'Selected input is no longer listed. Refresh or choose System default before recording.'
          : available.isEmpty
          ? 'No inputs listed. You can retry or explicitly use System default.'
          : 'Inputs listed. Selection is a request; actual routing is unverified.';
    } catch (error) {
      if (epoch != _epoch || _disposed || !consent) return;
      inputMessage = error is MicrophoneDenied
          ? kIsWeb
                ? 'Microphone permission denied. Allow it in your browser\'s site settings, then list inputs again.'
                : 'Microphone permission denied. Enable it in system settings, then list inputs again.'
          : 'Cannot list inputs: $error';
    }
  }

  void selectInput(CaptureInput? input) {
    if (!canConfigureSetup || !consent || !inputSelectionSupported) return;
    if (input != null && !inputs.any((d) => d.id == input.id)) {
      inputMessage =
          'Input is no longer listed. Refresh or choose System default.';
      _notify();
      return;
    }
    final selected = input == null
        ? null
        : inputs.firstWhere((d) => d.id == input.id);
    try {
      (capture as InputSelectableCapture).selectInput(selected);
      selectedInput = selected;
      inputMessage = selected == null
          ? 'System default requested. Actual route unverified.'
          : '${selected.label} requested. Actual route unverified.';
    } catch (error) {
      inputMessage = 'Cannot select input: $error';
    }
    _notify();
  }

  void selectInputId(String? id) {
    if (!canConfigureSetup || !consent || !inputSelectionSupported) return;
    if (id == null || id.isEmpty) {
      selectInput(null);
      return;
    }
    final matching = inputs.where((d) => d.id == id);
    if (matching.isEmpty) {
      inputMessage =
          'Input is no longer listed. Refresh or choose System default.';
      _notify();
    } else {
      selectInput(matching.first);
    }
  }

  Future<void> setConsent(bool value) async {
    consent = value;
    _consentAt = value ? DateTime.now().toUtc() : null;
    _firstRunConsent = false;
    if (!value) await discard();
    _notify();
  }

  Future<void> start() {
    if (!canRecord) return Future.value();
    final epoch = ++_epoch;
    _setupAtStart = setup;
    take = null;
    _buffer.clear();
    _format = null;
    state = ReferenceCaptureState.starting;
    message = 'Requesting microphone permission';
    return _ownOperation(() => _start(epoch), (future) => _starting = future);
  }

  Future<void> _start(int epoch) async {
    _notify();
    if (epoch != _epoch || _disposed || !consent) return;
    try {
      final source = await capture.start();
      if (epoch != _epoch || _disposed) {
        return; // discard waits for start then stops it
      }
      final format = source.format;
      if (format.sampleRate < 16000 ||
          format.sampleRate > 96000 ||
          format.channels < 1 ||
          format.channels > 8) {
        throw const FormatException('Unsupported PCM format');
      }
      _format = format;
      _recordedAt = DateTime.now().toUtc();
      _lastBytes = DateTime.now();
      state = ReferenceCaptureState.recording;
      message = 'Recording /$vowel/ locally • automatic stop at 6 seconds';
      final limit = format.sampleRate * format.channels * 2 * 6;
      _audio = source.pcm.listen(
        (bytes) {
          if (epoch != _epoch || !recording || bytes.isEmpty) return;
          _lastBytes = DateTime.now();
          final remaining = limit - _buffer.length;
          _buffer.add(
            Uint8List.sublistView(bytes, 0, math.min(bytes.length, remaining)),
          );
          if (_buffer.length == limit) unawaited(stop());
        },
        onError: (Object error) {
          if (epoch == _epoch && recording) {
            unawaited(
              discard(
                error:
                    'Microphone stream failed. The unsaved take was discarded.',
              ),
            );
          }
        },
        onDone: () {
          if (epoch == _epoch && recording) {
            unawaited(
              discard(
                error:
                    'Microphone stream ended. The unsaved take was discarded.',
              ),
            );
          }
        },
      );
      _timer = Timer.periodic(const Duration(milliseconds: 100), (_) {
        if (epoch != _epoch || !recording) return;
        if (DateTime.now().difference(_lastBytes!) >
            const Duration(seconds: 2)) {
          unawaited(
            discard(
              error: 'No PCM from the device. Check your microphone and retry.',
            ),
          );
        } else if (DateTime.now().difference(_recordedAt!) >
            const Duration(milliseconds: 6500)) {
          unawaited(stop());
        } else {
          _notify();
        }
      });
      _notify();
    } catch (error) {
      if (epoch != _epoch || _disposed) return;
      try {
        await capture.stop();
      } catch (_) {
        await capture.dispose();
      }
      if (epoch != _epoch || _disposed) return;
      state = ReferenceCaptureState.error;
      message = error is MicrophoneDenied
          ? kIsWeb
                ? 'Microphone permission denied. Allow it in your browser\'s site settings and retry.'
                : 'Microphone permission denied. Enable it in system settings and retry.'
          : 'Unable to start reference capture: $error';
      _notify();
    }
  }

  Future<void> stop() {
    if (_stopping != null) return _stopping!;
    if (!recording) return Future.value();
    final epoch = ++_epoch;
    state = ReferenceCaptureState.stopping;
    message = 'Stopping microphone and preparing review';
    return _ownOperation(
      () => _stopForReview(epoch),
      (future) => _stopping = future,
    );
  }

  Future<void> _release() async {
    _timer?.cancel();
    _timer = null;
    final audio = _audio;
    _audio = null;
    try {
      await capture.stop();
    } finally {
      await audio?.cancel();
    }
  }

  Future<void> _stopForReview(int epoch) async {
    _notify();
    try {
      await _release();
      if (epoch != _epoch || _disposed) return;
      final format = _format!;
      final bytes = _buffer.takeBytes();
      final pcm = Uint8List.sublistView(
        bytes,
        0,
        bytes.length ~/ (format.channels * 2) * (format.channels * 2),
      );
      if (pcm.isEmpty) throw StateError('No complete PCM frames received');
      final channels = format.channels;
      final summary = await Isolate.run(() => summarizePcm(pcm, channels));
      if (epoch != _epoch || _disposed || !consent) return;
      take = ReferenceTake(
        pcm: pcm,
        format: format,
        vowel: vowel,
        participant: participant,
        session: session,
        consentAt: _consentAt!,
        firstRunConsent: _firstRunConsent,
        recordedAt: _recordedAt!,
        summary: summary,
        setup: _setupAtStart!,
      );
      state = ReferenceCaptureState.review;
      message =
          'Unsaved take in memory. Review, then explicitly save or discard.';
    } catch (error) {
      _buffer.clear();
      take = null;
      try {
        await capture.dispose();
      } catch (_) {
        /* Original failure shown. */
      }
      if (epoch == _epoch && !_disposed) {
        state = ReferenceCaptureState.error;
        message = 'Take unavailable: $error';
      }
    }
  }

  /// Called on background, route exit or consent revocation. Invalidates late
  /// permission, summary and Save work; never resumes capture automatically.
  Future<void> discard({String? error}) {
    if (_discarding != null) return _discarding!;
    return _ownOperation(
      () => _discard(error: error),
      (future) => _discarding = future,
    );
  }

  Future<void> _discard({String? error}) async {
    ++_epoch;
    if (_listingInputs != null) {
      inputMessage = 'Input listing cancelled. Microphone off.';
    }
    ++_mediaEpoch; // Cancel verification/ZIP before hand-off to the OS picker.
    _buffer.clear();
    take = null;
    _timer?.cancel();
    _timer = null;
    state = ReferenceCaptureState.stopping;
    _notify();
    try {
      await stopPlayback();
      await _starting;
      await _listingInputs; // Native permission/enumeration settles before release.
      await _stopping;
      await _release();
      await _saving; // cancelled save removes its owned staging/commit
      state = error == null
          ? ReferenceCaptureState.ready
          : ReferenceCaptureState.error;
      message = error ?? 'Microphone off. Unsaved audio discarded.';
    } catch (failure) {
      try {
        await capture.dispose();
      } catch (_) {
        /* Original failure shown. */
      }
      state = ReferenceCaptureState.error;
      message = 'Cleanup failed; microphone adapter released: $failure';
    }
    _buffer.clear();
    take = null;
    _format = null;
    _setupAtStart = null;
    _notify();
  }

  Future<void> save() {
    if (!canSave) return Future.value();
    final epoch = _epoch;
    final pending = take!;
    state = ReferenceCaptureState.saving;
    return _ownOperation(
      () => _save(pending, epoch),
      (future) => _saving = future,
    );
  }

  Future<void> _save(ReferenceTake pending, int epoch) async {
    _notify();
    bool cancelled() => epoch != _epoch || !consent || _disposed;
    try {
      final saved = await store.save(pending, cancelled: cancelled);
      if (cancelled()) {
        await store.delete(saved.id);
        return;
      }
      take = null;
      state = ReferenceCaptureState.ready;
      message = 'Sample saved locally as unreviewed. No baseline was created.';
      await loadSamples();
    } catch (error) {
      // A cancellation normally throws from staging cleanup; do not expose it
      // as a save error unless a committed file could not be removed.
      if (!cancelled()) {
        state = ReferenceCaptureState.review;
        message = 'Save failed; take remains unsaved in memory: $error';
      }
      // Always show cleanup failures too: never claim nothing remains on disk.
      if (cancelled() && error is! ReferenceSaveCancelled) {
        storageError =
            'Save was cancelled. Check saved samples for any remaining file: $error';
      }
    }
  }

  Future<void> loadSamples() async {
    loadingSamples = true;
    storageError = null;
    _notify();
    try {
      samples = await store.list();
    } catch (error) {
      storageError = 'Cannot read saved samples: $error';
    } finally {
      loadingSamples = false;
      _notify();
    }
  }

  Future<void> deleteSample(String id) async {
    if (busy || _disposed || _shutdown != null) return;
    final deleting = _deleteSample(id);
    _deleting = deleting;
    _notify();
    await deleting.whenComplete(() {
      _deleting = null;
      _notify();
    });
  }

  Future<void> _deleteSample(String id) async {
    try {
      await store.delete(id);
      await loadSamples();
    } catch (error) {
      storageError = 'Delete failed: $error';
      _notify();
    }
  }

  Future<void> playSample(SavedReferenceSample sample) {
    if (!canPlay(sample) || !samples.any((s) => s.id == sample.id)) {
      return Future.value();
    }
    final epoch = ++_mediaEpoch;
    mediaMessage = 'Checking saved sample; microphone off.';
    _playing = _playSample(sample, epoch).whenComplete(() {
      _playing = null;
      _notify();
    });
    _notify();
    return _playing!;
  }

  Future<void> _playSample(SavedReferenceSample sample, int epoch) async {
    _notify();
    try {
      // Explicit exclusion even when this adapter already reports idle.
      await _ensureMicrophoneOff();
      final files = await store.readFiles(sample.id);
      if (epoch != _mediaEpoch || _disposed) return;
      await _playbackCompletion?.cancel();
      _playbackCompletion = playback!.completed.listen(
        (_) {
          if (epoch != _mediaEpoch || _disposed) return;
          playingId = null;
          mediaMessage = 'Playback finished. Microphone off.';
          _notify();
        },
        onError: (Object error) {
          if (epoch != _mediaEpoch || _disposed) return;
          unawaited(_stopAfterPlaybackError(error));
        },
      );
      playingId = sample.id;
      mediaMessage =
          'Playing saved /${sample.vowel}/ at 60% volume. Microphone off.';
      _notify();
      await playback!.play(files.wavePath);
      if (epoch != _mediaEpoch || _disposed) await _releasePlayback();
    } catch (error) {
      await _releasePlayback();
      if (epoch == _mediaEpoch && !_disposed) {
        mediaMessage = 'Cannot play saved sample: $error';
      }
    }
  }

  Future<void> stopPlayback() {
    if (_endingPlayback != null) return _endingPlayback!;
    ++_mediaEpoch;
    _endingPlayback = _stopPlayback().whenComplete(() {
      _endingPlayback = null;
      _notify();
    });
    _notify();
    return _endingPlayback!;
  }

  Future<void> _stopPlayback() async {
    await _playing; // A late native play must finish before its final Stop.
    await _releasePlayback();
    if (!_mediaFault && _exporting == null) {
      mediaMessage = 'Playback stopped. Microphone off.';
    }
  }

  Future<void> _stopAfterPlaybackError(Object error) async {
    await stopPlayback();
    if (!_mediaFault) mediaMessage = 'Playback failed: $error. Microphone off.';
    _notify();
  }

  Future<void> _releasePlayback() async {
    await _playbackCompletion?.cancel();
    _playbackCompletion = null;
    try {
      await playback?.stop();
    } catch (error) {
      try {
        await playback?.dispose();
      } catch (_) {
        _mediaFault = true;
        mediaMessage =
            'Unable to release playback: $error. Close this screen before recording again.';
      }
    }
    playingId = null;
  }

  Future<void> exportSample(
    SavedReferenceSample sample, {
    required bool privateCopyConfirmed,
  }) {
    if (!privateCopyConfirmed ||
        !canExport(sample) ||
        !samples.any((s) => s.id == sample.id)) {
      return Future.value();
    }
    final epoch = ++_mediaEpoch;
    mediaMessage = 'Preparing private export; microphone off.';
    _exporting = _exportSample(sample, epoch).whenComplete(() {
      _exporting = null;
      _notify();
    });
    _notify();
    return _exporting!;
  }

  Future<void> _exportSample(SavedReferenceSample sample, int epoch) async {
    _notify();
    try {
      await _ensureMicrophoneOff();
      final files = await store.readFiles(sample.id);
      if (epoch != _mediaEpoch || _disposed) {
        mediaMessage = 'Export cancelled before the Save dialog opened.';
        return;
      }
      final bytes = await files.zip();
      if (epoch != _mediaEpoch || _disposed) {
        mediaMessage = 'Export cancelled before the Save dialog opened.';
        return;
      }
      mediaMessage =
          'Choose a private local destination in the Save dialog. Cancel there to prevent export.';
      _notify();
      // Once handed off, the OS owns Save/Cancel. Inactivity does not revoke
      // that explicit copy request or delete a user-selected destination.
      final saved = await exporter!.saveZip('${sample.id}.zip', bytes);
      mediaMessage = saved
          ? 'Private copy exported. Delete exported copies separately. Sample remains unreviewed.'
          : 'Export cancelled in the Save dialog.';
    } catch (error) {
      mediaMessage =
          'Export failed: $error. Check the chosen destination for any partial copy.';
    }
    _notify();
  }

  Future<void> _ensureMicrophoneOff() async {
    try {
      await capture.stop();
    } catch (error) {
      try {
        await capture.dispose();
      } catch (_) {
        _mediaFault = true;
      }
      // Do not proceed with playback/export after uncertain input cleanup.
      rethrow;
    }
  }

  Future<void> shutdown() =>
      _shutdown ??
      _ownOperation(_close, (future) {
        if (future != null) {
          _shutdown = future; // Shutdown ownership is permanent.
        }
      });
  Future<void> _close() async {
    await discard();
    try {
      await capture.dispose();
    } finally {
      await playback?.dispose();
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    unawaited(shutdown());
    super.dispose();
  }
}
