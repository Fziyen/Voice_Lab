/// Optional collection context declared by the user, never measured or used
/// to approve acoustic quality. Empty fields stay unknown in saved metadata.
class ReferenceSetup {
  const ReferenceSetup({
    this.microphone = '',
    this.environment = '',
    this.distanceCm,
  });
  final String microphone, environment;
  final double? distanceCm;
  void validate() {
    if (microphone.length > 160 ||
        environment.length > 240 ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(microphone + environment) ||
        (distanceCm != null &&
            (!distanceCm!.isFinite || distanceCm! < 1 || distanceCm! > 200))) {
      throw const FormatException(
        'Use short setup notes and a distance from 1 to 200 cm, or leave it blank.',
      );
    }
  }

  Map<String, Object?> toJson() {
    validate();
    return {
      'schema_version': 1,
      'source': 'user-declared; not measured',
      'microphone_description': microphone.isEmpty ? null : microphone,
      'distance_cm': distanceCm,
      'environment': environment.isEmpty ? null : environment,
    };
  }
}
