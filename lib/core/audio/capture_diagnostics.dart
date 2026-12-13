/// Platform-provided device identifier/label. Selection is a request, not
/// proof that an OS honored it or that the hardware format was measured.
class CaptureInput {
  const CaptureInput(this.id, this.label);
  final String id, label;
  Map<String, Object> toJson() => {'id': id, 'label': label};
}

class CaptureDiagnostics {
  const CaptureDiagnostics({
    required this.adapter,
    this.requestedInput,
    this.connectedInputs,
    this.autoGainRequested,
    this.echoCancelRequested,
    this.noiseSuppressRequested,
    this.androidAudioSourceRequested,
    this.inputBoostDb,
  });
  final String adapter;
  final CaptureInput? requestedInput;

  /// Names of the microphones connected at the start, where the platform
  /// lists them. Not part of [toJson].
  final List<String>? connectedInputs;
  final bool? autoGainRequested, echoCancelRequested, noiseSuppressRequested;
  final String? androidAudioSourceRequested;

  /// The boost given to a microphone that hears speech too quietly, in dB;
  /// null when there is none. Saved only when set, so recordings without a
  /// boost keep exactly the same details as before.
  final double? inputBoostDb;
  String get inputDescription => requestedInput == null
      ? 'System default requested • actual route unverified'
      : '${requestedInput!.label} requested • actual route unverified';
  Map<String, Object?> toJson() => {
    'schema_version': 1,
    'adapter': adapter,
    'requested_input': requestedInput?.toJson(),
    'routing': 'start-time request; actual route not observed',
    'actual_input': null,
    'hardware_sample_rate': null,
    'requested_processing': {
      'auto_gain': autoGainRequested,
      'echo_cancel': echoCancelRequested,
      'noise_suppress': noiseSuppressRequested,
      'android_audio_source': androidAudioSourceRequested,
    },
    'os_processing_verified': false,
    if (inputBoostDb != null) 'input_boost_db': inputBoostDb,
  };
}
