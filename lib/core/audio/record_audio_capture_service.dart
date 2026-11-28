import 'dart:io';
import 'package:record/record.dart';
import 'audio_capture_service.dart';
import 'audio_operation_trace.dart';
import 'screen_awake.dart';

/// record 6.2.1 PCM16 path audited against locked native implementation sources.
/// This is the OUTPUT PCM format, not the device's native hardware format.
/// Apple explicitly AVAudioConverts to it; Android passthrough AudioRecord uses
/// this exact format or fails initialization; Windows SetCurrentMediaType
/// establishes it or fails. Never infer a rate from byte counts/wall-clock time.
class RecordAudioCaptureService implements InputSelectableCapture {
  AudioRecorder _recorder = AudioRecorder();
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
    if (!(Platform.isMacOS ||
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
    var input = _input;
    if (input != null) {
      final id = input.id;
      final matching = (await _inputs()).where((d) => d.id == id).toList();
      if (matching.isEmpty) {
        throw StateError(
          'Selected microphone is unavailable. Refresh inputs or choose System default.',
        );
      }
      input = matching.single;
      _input = input;
    }
    final config = RecordConfig(
      encoder: AudioEncoder.pcm16bits,
      sampleRate: 48000,
      numChannels: 1,
      autoGain: false,
      echoCancel: false,
      noiseSuppress: false,
      audioInterruption: AudioInterruptionMode.none,
      device: input == null
          ? null
          : InputDevice(id: input.id, label: input.label),
      androidConfig: const AndroidRecordConfig(
        audioSource: AndroidAudioSource.unprocessed,
        manageBluetooth: false,
      ),
    );
    traceAudioOperation('record.stream.start');
    final pcm = await _recorder.startStream(config);
    traceAudioOperation('record.stream.ready');
    _capturing = true;
    // Any microphone use keeps the screen on until Stop.
    ScreenAwake.hold(this);
    return CaptureSession(
      CaptureFormat(
        48000,
        1,
        '48 kHz mono PCM output • platform format conversion',
        diagnostics: CaptureDiagnostics(
          adapter: 'record 6.2.1 PCM16 stream',
          requestedInput: input,
          autoGainRequested: false,
          echoCancelRequested: false,
          noiseSuppressRequested: false,
          androidAudioSourceRequested: Platform.isAndroid
              ? 'unprocessed'
              : null,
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
