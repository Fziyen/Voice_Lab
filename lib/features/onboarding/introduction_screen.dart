import 'package:flutter/material.dart';
import '../../core/models/voice_preferences.dart';
import '../../core/models/local_audio_agreement.dart';
import '../../core/audio/microphone_permission_service.dart';
import 'personal_goals_screen.dart';

class IntroductionScreen extends StatefulWidget {
  const IntroductionScreen({
    super.key,
    required this.initial,
    required this.onComplete,
    this.reopened = false,
    this.microphonePermission,
  });
  final VoicePreferences initial;
  final Future<void> Function(VoicePreferences) onComplete;
  final bool reopened;
  final MicrophonePermissionService? microphonePermission;
  @override
  State<IntroductionScreen> createState() => _IntroductionScreenState();
}

class _IntroductionScreenState extends State<IntroductionScreen> {
  int step = 0;
  bool saving = false;
  String? error;
  DateTime? acceptedAt;
  bool? permissionAllowed;
  bool get needsAgreement => !widget.initial.hasAudioConsent;
  @override
  void initState() {
    super.initState();
    acceptedAt = widget.initial.hasAudioConsent
        ? widget.initial.audioConsentAcceptedAt
        : null;
    // Existing installs retain their choices and only review the new agreement.
    if (widget.initial.onboardingComplete && needsAgreement) {
      step = pages.length - 1;
    }
  }

  late List<PracticeGoal> goals = widget.initial.practiceGoals;
  static const pages = [
    (
      Icons.graphic_eq_rounded,
      'Welcome to Voice Lab',
      'Explore your voice, practise at your own pace, and understand how your voice changes over time. You decide what feels right for you.',
    ),
    (
      Icons.multiline_chart_rounded,
      'Explore your voice',
      'Pitch describes how high or low voiced sound is. Experimental formants describe vowel-related frequency bands. A spectrogram shows frequency patterns over time. These measurements do not determine gender.',
    ),
    (
      Icons.menu_book_rounded,
      'Practise your way',
      'Record a practice session and switch between live graphs and distraction-free reading without interrupting recording. Pause when you need to; Stop opens your results.',
    ),
    (
      Icons.play_circle_outline,
      'Listen and review',
      'Review pitch statistics, available formant estimates and graphs alongside your recording. Pitch-range percentages describe valid voiced time in your chosen frequency ranges, not the gender of your voice.',
    ),
    (
      Icons.shield_outlined,
      'Your recordings, your choice',
      'Analysis runs on this device. Live analysis is temporary. Starting Practice writes a local audio draft so you can listen back. Save keeps a session in History; Discard or Delete removes it. Reference samples are saved only when you choose Save sample.',
    ),
  ];
  Future<void> persist() async {
    var selected = widget.initial.withGoals(goals, complete: true);
    if (acceptedAt != null) selected = selected.withAudioConsent(acceptedAt!);
    if (!selected.hasAudioConsent) return;
    try {
      await widget.onComplete(selected);
      if (mounted && widget.reopened) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Could not save setup. Please try again.');
      }
    }
  }

  Future<void> finish() async {
    if (saving) return;
    if (needsAgreement && acceptedAt == null) {
      setState(() => step = pages.length - 1);
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await persist();
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> agreeAndRequest() async {
    if (saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    // This explicit action accepts the displayed agreement, not the OS dialog.
    acceptedAt ??= DateTime.now().toUtc();
    try {
      permissionAllowed =
          await (widget.microphonePermission ??
                  RecordMicrophonePermissionService())
              .request();
      if (!mounted) return;
      if (permissionAllowed == true) {
        await persist();
      } else {
        setState(
          () => error =
              'Microphone access is off. You can continue without it, or enable access in your device privacy settings and retry.',
        );
      }
    } catch (_) {
      permissionAllowed = false;
      if (mounted) {
        setState(
          () => error =
              'Could not request microphone access. Retry, or continue without the microphone.',
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final page = pages[step];
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 12,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('Introduction • ${step + 1} of ${pages.length}'),
                      if (step < pages.length - 1 || !needsAgreement)
                        TextButton(
                          onPressed: saving
                              ? null
                              : needsAgreement
                              ? () => setState(() => step = pages.length - 1)
                              : finish,
                          child: Text(
                            widget.reopened
                                ? 'Close introduction'
                                : 'Skip onboarding',
                          ),
                        ),
                      if (step > 0)
                        TextButton.icon(
                          onPressed: saving
                              ? null
                              : () => setState(() => step--),
                          icon: const Icon(Icons.arrow_back),
                          label: const Text('Previous page'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Icon(
                      page.$1,
                      size: 52,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Semantics(
                    header: true,
                    child: Text(
                      page.$2,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(page.$3, style: Theme.of(context).textTheme.bodyLarge),
                  if (step == 0) ...[
                    const SizedBox(height: 24),
                    OutlinedButton(
                      onPressed: saving
                          ? null
                          : () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => PersonalGoalsScreen(
                                  initial: goals,
                                  onSave: (value) async {
                                    setState(() => goals = value);
                                  },
                                ),
                              ),
                            ),
                      child: const Text('Personalise practice (optional)'),
                    ),
                  ],
                  if (step == pages.length - 1) ...[
                    const SizedBox(height: 20),
                    if (needsAgreement)
                      Text(
                        localAudioAgreementText,
                        style: Theme.of(context).textTheme.bodyLarge,
                      )
                    else
                      const Text(
                        'Your local audio agreement is already saved. Microphone access is still controlled by your device settings.',
                      ),
                    const SizedBox(height: 12),
                    const Text(
                      'No accounts, automatic uploads, advertising, analytics or model training. Voice Lab uses audio only for the tools you choose. Device backups may include local files; recordings are not app-encrypted. Export happens only when you choose it.',
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Enabling microphone permission does not start recording. Capture starts only when you press Start or Start recording.',
                    ),
                  ],
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: saving
                        ? null
                        : step != pages.length - 1
                        ? () => setState(() => step++)
                        : needsAgreement && permissionAllowed != true
                        ? agreeAndRequest
                        : finish,
                    child: Text(
                      saving
                          ? 'Setting up…'
                          : step != pages.length - 1
                          ? 'Continue'
                          : !needsAgreement
                          ? 'Done'
                          : permissionAllowed == true
                          ? 'Finish setup'
                          : permissionAllowed == false
                          ? 'Retry microphone permission'
                          : 'Agree and enable microphone',
                    ),
                  ),
                  if (step == pages.length - 1 &&
                      needsAgreement &&
                      permissionAllowed == false)
                    OutlinedButton(
                      onPressed: saving ? null : finish,
                      child: const Text('Continue without microphone'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
