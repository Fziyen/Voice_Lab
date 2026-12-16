import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:record/record.dart';
import 'package:voice_io/io.dart';

import '../storage/input_boost_store.dart';
import 'audio_capture_service.dart';
import 'audio_operation_trace.dart';
import 'input_gain.dart';
import 'screen_awake.dart';

/// PCM16 output format of the record plugin (not the device's hardware
/// format): Apple converts to it, and Android and Windows use it exactly or
/// fail. Never infer a rate from byte counts or wall-clock time.
class RecordAudioCaptureService implements InputSelectableCapture {
  RecordAudioCaptureService({InputBoostStore? boost}) : _boostStore = boost;

  /// Where a boost for a too-quiet microphone is kept; read on Android only.
  final InputBoostStore? _boostStore;
  AudioRecorder _recorder = AudioRecorder();
  static const _formats = [(48000, 1), (44100, 1), (48000, 2), (44100, 2)];
  // The format that last opened on Windows, tried first so a resumed session
  // keeps the same format.
  (int, int)? _windowsFormat;
  CaptureInput? _input;
  bool _capturing = false,
      _starting = false,
      _listing = false,
      _disposed = false;
  @override
  bool get supportsInputSelection =>
      Platform.isMacOS || Platform.isAndroid || Platform.isWindows;
  void _requireIdle() {
    if (_disposed || _capturing || _starting || _listing) {
      throw StateError('Capture adapter is busy or released');
    }
  }

  @override
  void selectInput(CaptureInput? input) {
    _requireIdle();
    if (input != null &&
        (!supportsInputSelection ||
            input.id.isEmpty ||
            input.id.length > 1024 ||
            input.label.isEmpty ||
            input.label.length > 160)) {
      throw ArgumentError('Unsupported input selection');
    }
    _input = input;
  }

  Future<List<CaptureInput>> _inputs() async {
    final devices = await _recorder.listInputDevices();
    final unique = <String, CaptureInput>{};
    for (final d in devices) {
      if (d.id.isEmpty || d.id.length > 1024 || d.label.length > 160) {
        throw const FormatException('Unsupported device metadata');
      }
      unique[d.id] = CaptureInput(
        d.id,
        d.label.isEmpty ? 'Unnamed input' : d.label,
      );
    }
    return List.unmodifiable(unique.values);
  }

  @override
  Future<List<CaptureInput>> listInputs() async {
    _requireIdle();
    if (!supportsInputSelection) {
      throw UnsupportedError(
        'Input selection is not supported by this adapter on this platform',
      );
    }
    _listing = true;
    try {
      if (!await _recorder.hasPermission()) throw MicrophoneDenied();
      return await _inputs();
    } finally {
      _listing = false;
    }
  }

  @override
  Future<CaptureSession> start() async {
    _requireIdle();
    _starting = true;
    try {
      return await _start();
    } finally {
      _starting = false;
    }
  }

  Future<CaptureSession> _start() async {
    // record_web streams little-endian PCM16 at the requested rate and
    // channel count too: its worklet resamples and remixes to them.
    if (!(kIsWeb ||
        Platform.isMacOS ||
        Platform.isIOS ||
        Platform.isAndroid ||
        Platform.isWindows)) {
      throw UnsupportedError(
        'PCM format contract is not verified for this platform',
      );
    }
    traceAudioOperation('record.permission.request');
    if (!await _recorder.hasPermission()) throw MicrophoneDenied();
    traceAudioOperation('record.permission.allowed');
    // The connected microphones, saved (as a fingerprint) with a recording
    // so comparisons can tell when the setup changed. Only a chosen
    // microphone needs the list; otherwise a failed listing is ignored.
    List<CaptureInput>? listed;
    if (supportsInputSelection) {
      try {
        listed = await _inputs();
      } catch (_) {
        if (_input != null) rethrow;
      }
    }
    var input = _input;
    if (input != null) {
      final id = input.id;
      final matching = listed!.where((d) => d.id == id).toList();
      if (matching.isEmpty) {
        throw StateError(
          'Selected microphone is unavailable. Refresh inputs or choose System default.',
        );
      }
      input = matching.single;
      _input = input;
    }
    final device = input == null
        ? null
        : InputDevice(id: input.id, label: input.label);
    // Some Android phones deliver the unprocessed source too quietly for the
    // silence gate. A boost the user accepted applies to the system's
    // microphone only, never to one chosen by name. Without one, the audio
    // is passed on untouched.
    var boostDb = 0.0;
    if (Platform.isAndroid && input == null) {
      try {
        boostDb =
            (await (_boostStore ?? LocalInputBoostStore()).load()).activeDb;
      } catch (_) {
        // An unreadable setting means no boost.
      }
    }
    RecordConfig config(int rate, int channels) => RecordConfig(
      encoder: AudioEncoder.pcm16bits,
      sampleRate: rate,
      numChannels: channels,
      audioInterruption: AudioInterruptionMode.none,
      // Keep listening when the microphone in use goes away (headphones
      // unplugged): switch to the next one, as with interruptions.
      audioRouteChange: AudioRouteChangeMode.follow,
      device: device,
      androidConfig: const AndroidRecordConfig(
        audioSource: AndroidAudioSource.unprocessed,
        manageBluetooth: false,
      ),
    );
    // Windows hands the request straight to Media Foundation, which refuses
    // formats the microphone does not offer, so fall back to common ones. The
    // analysis accepts any rate and downmixes any channel count.
    final formats = Platform.isWindows
        ? {_windowsFormat ?? _formats.first, ..._formats}.toList()
        : [_formats.first];
    traceAudioOperation('record.stream.start');
    late Stream<Uint8List> pcm;
    late (int, int) format;
    for (var i = 0; ; i++) {
      format = formats[i];
      try {
        pcm = await _recorder.startStream(config(format.$1, format.$2));
        break;
      } catch (_) {
        if (i == formats.length - 1) rethrow;
      }
    }
    if (Platform.isWindows) _windowsFormat = format;
    pcm = applyInputGain(pcm, boostDb, samplesPerSecond: format.$1 * format.$2);
    traceAudioOperation('record.stream.ready');
    _capturing = true;
    // Any microphone use keeps the screen on until Stop.
    ScreenAwake.hold(this);
    return CaptureSession(
      CaptureFormat(
        format.$1,
        format.$2,
        '${format.$1 == 44100 ? '44.1' : format.$1 ~/ 1000} kHz ${format.$2 == 1 ? 'mono' : 'stereo'} PCM output • platform format conversion',
        diagnostics: CaptureDiagnostics(
          adapter: 'record 7.2 PCM16 stream',
          requestedInput: input,
          connectedInputs: listed == null
              ? null
              : List.unmodifiable([for (final d in listed) d.label]),
          autoGainRequested: false,
          echoCancelRequested: false,
          noiseSuppressRequested: false,
          androidAudioSourceRequested: Platform.isAndroid
              ? 'unprocessed'
              : null,
          inputBoostDb: boostDb > 0 ? boostDb : null,
        ),
      ),
      pcm,
    );
  }

  @override
  Future<void> stop() async {
    if (_disposed) return;
    try {
      traceAudioOperation('record.stop.request');
      await _recorder.stop();
      traceAudioOperation('record.stop.done');
    } catch (_) {
      // Release the native recorder if normal Stop fails; a retry starts fresh.
      await _recorder.dispose();
      _recorder = AudioRecorder();
      rethrow;
    } finally {
      _capturing = false;
      ScreenAwake.release(this);
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    ScreenAwake.release(this);
    await _recorder.dispose();
    _disposed = true;
    _capturing = false;
  }
}
