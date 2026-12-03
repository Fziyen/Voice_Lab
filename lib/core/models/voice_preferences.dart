import 'dart:convert';
import 'local_audio_agreement.dart';

/// `dark` is a deep grey dark theme; `amoled` is pure black for OLED.
enum AppAppearance { system, light, dark, amoled }

enum PracticeGoal {
  pitch('Explore pitch'),
  resonance('Explore resonance'),
  consistency('Practise consistency'),
  familiarity('Get familiar with my recorded voice'),
  reading('Practise reading aloud'),
  characteristics('Explore voice characteristics'),
  general('General voice practice');

  const PracticeGoal(this.label);
  final String label;
}

enum VoiceGoal {
  feminize('Feminize', 'Feminine', 180, 230),
  masculinize('Masculinize', 'Masculine', 90, 140),
  androgynous('Explore androgyny', 'Androgynous', 145, 175),
  explore('Explore / choose my own', 'Personal', null, null);

  const VoiceGoal(this.label, this.bandLabel, this.lower, this.upper);
  final String label, bandLabel;
  final double? lower, upper;
}

/// Preferences and the first-run agreement receipt; no acoustic data or audio.
class VoicePreferences {
  const VoicePreferences({
    this.onboardingComplete = false,
    this.goal = VoiceGoal.explore,
    this.lower,
    this.upper,
    this.showFormants = true,
    this.showPitchBands = true,
    this.appearance = AppAppearance.system,
    this.showSpectrogram = true,
    this.showResonanceMeter = true,
    this.resonanceNoticeSeen = false,
    this.practiceGoals = const [],
    this.audioConsentVersion = 0,
    this.audioConsentAcceptedAt,
    this.pitchGridStep = defaultGridStep,
  });

  /// Hz between the horizontal lines on pitch graphs.
  final int pitchGridStep;
  static const defaultGridStep = 50;
  static const gridStepChoices = [25, 50, 100];
  factory VoicePreferences.forGoal(VoiceGoal goal) => VoicePreferences(
    onboardingComplete: true,
    goal: goal,
    lower: goal.lower,
    upper: goal.upper,
  );
  final bool onboardingComplete, showFormants, showPitchBands;
  final AppAppearance appearance;
  final bool showSpectrogram;

  /// The 0–100 resonance score and Darker ↔ Brighter bar above the
  /// resonance graph.
  final bool showResonanceMeter;

  /// Whether the first-time note about the resonance meter (an estimate, and
  /// where to switch it off) has been answered.
  final bool resonanceNoticeSeen;
  final VoiceGoal goal;
  final List<PracticeGoal> practiceGoals;
  final int audioConsentVersion;
  final DateTime? audioConsentAcceptedAt;
  bool get hasAudioConsent =>
      audioConsentVersion == localAudioAgreementVersion &&
      audioConsentAcceptedAt != null;

  VoicePreferences withAudioConsent(DateTime acceptedAt) => VoicePreferences(
    onboardingComplete: onboardingComplete,
    goal: goal,
    lower: lower,
    upper: upper,
    showFormants: showFormants,
    showPitchBands: showPitchBands,
    appearance: appearance,
    showSpectrogram: showSpectrogram,
    showResonanceMeter: showResonanceMeter,
    resonanceNoticeSeen: resonanceNoticeSeen,
    practiceGoals: practiceGoals,
    audioConsentVersion: localAudioAgreementVersion,
    audioConsentAcceptedAt: acceptedAt.toUtc(),
    pitchGridStep: pitchGridStep,
  );

  VoicePreferences withGoals(List<PracticeGoal> goals, {bool? complete}) =>
      VoicePreferences(
        onboardingComplete: complete ?? onboardingComplete,
        goal: goal,
        lower: lower,
        upper: upper,
        showFormants: showFormants,
        showPitchBands: showPitchBands,
        appearance: appearance,
        showSpectrogram: showSpectrogram,
        showResonanceMeter: showResonanceMeter,
        resonanceNoticeSeen: resonanceNoticeSeen,
        practiceGoals: List.unmodifiable(goals),
        audioConsentVersion: audioConsentVersion,
        audioConsentAcceptedAt: audioConsentAcceptedAt,
        pitchGridStep: pitchGridStep,
      );

  VoicePreferences withGridStep(int step) => VoicePreferences(
    onboardingComplete: onboardingComplete,
    goal: goal,
    lower: lower,
    upper: upper,
    showFormants: showFormants,
    showPitchBands: showPitchBands,
    appearance: appearance,
    showSpectrogram: showSpectrogram,
    showResonanceMeter: showResonanceMeter,
    resonanceNoticeSeen: resonanceNoticeSeen,
    practiceGoals: practiceGoals,
    audioConsentVersion: audioConsentVersion,
    audioConsentAcceptedAt: audioConsentAcceptedAt,
    pitchGridStep: gridStepChoices.contains(step) ? step : defaultGridStep,
  );

  /// The answer to the first-time resonance note: keep or hide the meter.
  VoicePreferences withResonanceMeter(bool show) => VoicePreferences(
    onboardingComplete: onboardingComplete,
    goal: goal,
    lower: lower,
    upper: upper,
    showFormants: showFormants,
    showPitchBands: showPitchBands,
    appearance: appearance,
    showSpectrogram: showSpectrogram,
    showResonanceMeter: show,
    resonanceNoticeSeen: true,
    practiceGoals: practiceGoals,
    audioConsentVersion: audioConsentVersion,
    audioConsentAcceptedAt: audioConsentAcceptedAt,
    pitchGridStep: pitchGridStep,
  );
  final double? lower, upper;

  static bool validRange(double? lower, double? upper) =>
      lower != null &&
      upper != null &&
      lower.isFinite &&
      upper.isFinite &&
      lower >= 65 &&
      upper <= 600 &&
      lower < upper;

  String encode() => jsonEncode({
    'version': 1,
    'complete': onboardingComplete,
    'goal': goal.name,
    'lower': lower,
    'upper': upper,
    'formants': showFormants,
    'bands': showPitchBands,
    'appearance': appearance.name,
    'spectrogram': showSpectrogram,
    'resonanceMeter': showResonanceMeter,
    'resonanceNotice': resonanceNoticeSeen,
    'practiceGoals': practiceGoals.map((g) => g.name).toList(),
    'audioConsentVersion': audioConsentVersion,
    'audioConsentAcceptedAt': audioConsentAcceptedAt?.toUtc().toIso8601String(),
    'gridStep': pitchGridStep,
  });

  factory VoicePreferences.decode(String encoded) {
    final data = jsonDecode(encoded);
    if (data is! Map<String, dynamic> || data['version'] != 1) {
      throw const FormatException('Unsupported preferences');
    }
    final rawGoals = data['practiceGoals'] ?? <dynamic>[];
    if (rawGoals is! List ||
        rawGoals.any(
          (name) => !PracticeGoal.values.any((g) => g.name == name),
        )) {
      throw const FormatException('Invalid practice goals');
    }
    final goals = rawGoals
        .map((name) => PracticeGoal.values.firstWhere((g) => g.name == name))
        .toSet()
        .toList();
    final consentVersion = data['audioConsentVersion'] ?? 0;
    final rawConsentTime = data['audioConsentAcceptedAt'];
    final consentTime = rawConsentTime is String
        ? DateTime.tryParse(rawConsentTime)
        : null;
    if (consentVersion is! int ||
        consentVersion < 0 ||
        consentVersion > localAudioAgreementVersion ||
        (rawConsentTime != null && consentTime == null) ||
        (rawConsentTime != null &&
            rawConsentTime != consentTime?.toUtc().toIso8601String()) ||
        ((consentVersion == 0) != (consentTime == null))) {
      throw const FormatException('Invalid local audio agreement');
    }
    final goal = VoiceGoal.values
        .where((g) => g.name == data['goal'])
        .firstOrNull;
    if ((data['lower'] != null && data['lower'] is! num) ||
        (data['upper'] != null && data['upper'] is! num)) {
      throw const FormatException('Invalid range');
    }
    final lower = (data['lower'] as num?)?.toDouble();
    final upper = (data['upper'] as num?)?.toDouble();
    final appearance = data.containsKey('appearance')
        ? AppAppearance.values
              .where((a) => a.name == data['appearance'])
              .firstOrNull
        : AppAppearance.system;
    if (goal == null ||
        appearance == null ||
        (data.containsKey('spectrogram') && data['spectrogram'] is! bool) ||
        (data.containsKey('resonanceMeter') &&
            data['resonanceMeter'] is! bool) ||
        (data.containsKey('resonanceNotice') &&
            data['resonanceNotice'] is! bool) ||
        data['complete'] is! bool ||
        data['formants'] is! bool ||
        data['bands'] is! bool ||
        ((lower != null || upper != null) && !validRange(lower, upper))) {
      throw const FormatException('Invalid preferences');
    }
    return VoicePreferences(
      onboardingComplete: data['complete'],
      goal: goal,
      lower: lower,
      upper: upper,
      showFormants: data['formants'],
      showPitchBands: data['bands'],
      appearance: appearance,
      showSpectrogram: data['spectrogram'] as bool? ?? true,
      showResonanceMeter: data['resonanceMeter'] as bool? ?? true,
      // Older saves predate the note, so it shows once for them too.
      resonanceNoticeSeen: data['resonanceNotice'] as bool? ?? false,
      practiceGoals: List.unmodifiable(goals),
      audioConsentVersion: consentVersion,
      audioConsentAcceptedAt: consentTime?.toUtc(),
      // Older saves have none; unknown values fall back rather than fail.
      pitchGridStep: gridStepChoices.contains(data['gridStep'])
          ? data['gridStep'] as int
          : defaultGridStep,
    );
  }
}
