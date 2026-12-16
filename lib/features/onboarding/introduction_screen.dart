import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../../app/analysis_widgets.dart' show InfoNote;
import '../../app/design_tokens.dart';
import '../../app/voice_lab_mark.dart';
import '../../core/audio/microphone_permission_service.dart';
import '../../core/models/local_audio_agreement.dart';
import '../../core/models/voice_preferences.dart';
import '../live_analysis/pitch_bands.dart';
import '../reminders/reminder_models.dart';
import '../reminders/reminder_service.dart';
import '../reminders/reminders_screen.dart';
import 'onboarding_art.dart';

/// First-run introduction, also reopened from Settings. Nothing is saved until
/// the last page, and the local audio agreement can't be skipped.
class IntroductionScreen extends StatefulWidget {
  const IntroductionScreen({
    super.key,
    required this.initial,
    required this.onComplete,
    this.reopened = false,
    this.microphonePermission,
    this.reminders,
  });
  final VoicePreferences initial;
  final Future<void> Function(VoicePreferences) onComplete;
  final bool reopened;
  final MicrophonePermissionService? microphonePermission;

  /// Defaults to [Reminders.instance].
  final Reminders? reminders;
  @override
  State<IntroductionScreen> createState() => _IntroductionScreenState();
}

enum _Step {
  welcome,
  direction,
  live,
  practice,
  progress,
  privacy,
  reminders,
  done,
}

class _IntroductionScreenState extends State<IntroductionScreen> {
  late final Reminders reminders = widget.reminders ?? Reminders.instance;
  _Step step = _Step.welcome;
  bool saving = false;
  String? error;
  DateTime? acceptedAt;
  bool? permissionAllowed;

  /// Null until the user picks one (first run), or their current goal.
  late VoiceGoal? direction = widget.initial.onboardingComplete
      ? widget.initial.goal
      : null;
  late Set<PracticeGoal> goals = widget.initial.practiceGoals.toSet();

  /// Brought into view once a direction is chosen, so nobody wonders how to
  /// go on.
  final _directionContinue = GlobalKey();

  void chooseDirection(VoiceGoal goal) {
    setState(() => direction = goal);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _directionContinue.currentContext;
      if (!mounted || target == null) return;
      Scrollable.ensureVisible(
        target,
        // Only as far as needed, keeping the optional choices visible.
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 450),
        curve: Curves.easeInOutCubic,
      );
    });
  }

  ReminderSettings? savedReminders;
  final Set<int> reminderTimes = {18 * 60};
  Set<int> reminderDays = {...allDays};
  bool remindersOn = false;
  String? reminderError;

  bool get needsAgreement => !widget.initial.hasAudioConsent;
  bool get agreed => !needsAgreement || acceptedAt != null;

  @override
  void initState() {
    super.initState();
    acceptedAt = widget.initial.hasAudioConsent
        ? widget.initial.audioConsentAcceptedAt
        : null;
    // Existing installs keep their choices and only review the new agreement.
    if (widget.initial.onboardingComplete && needsAgreement) {
      step = _Step.privacy;
    }
    _loadReminders();
  }

  Future<void> _loadReminders() async {
    final s = await reminders.load();
    if (mounted) {
      setState(() {
        savedReminders = s;
        remindersOn = s.enabled;
      });
    }
  }

  void go(_Step next) => setState(() {
    step = next;
    error = null;
  });

  void next() => go(_Step.values[step.index + 1]);

  /// Skipping the tour still leads through the agreement (if needed).
  void skip() {
    if (widget.reopened && agreed) {
      finish();
    } else {
      go(agreed ? _Step.reminders : _Step.privacy);
    }
  }

  VoicePreferences _result() {
    final base = widget.initial;
    final goal = direction ?? base.goal;
    // A newly chosen direction brings its starting range; otherwise the
    // user's own range is kept.
    final changed =
        direction != null && (!base.onboardingComplete || goal != base.goal);
    var p = VoicePreferences(
      onboardingComplete: true,
      goal: goal,
      lower: changed ? goal.lower : base.lower,
      upper: changed ? goal.upper : base.upper,
      showFormants: base.showFormants,
      showPitchBands: base.showPitchBands,
      appearance: base.appearance,
      showSpectrogram: base.showSpectrogram,
      showResonanceMeter: base.showResonanceMeter,
      resonanceNoticeSeen: base.resonanceNoticeSeen,
      showResonanceTrend: base.showResonanceTrend,
      practiceGoals: [
        for (final g in PracticeGoal.values)
          if (goals.contains(g)) g,
      ],
      audioConsentVersion: base.audioConsentVersion,
      audioConsentAcceptedAt: base.audioConsentAcceptedAt,
      pitchGridStep: base.pitchGridStep,
    );
    if (acceptedAt != null) p = p.withAudioConsent(acceptedAt!);
    return p;
  }

  Future<void> finish() async {
    if (saving) return;
    if (!agreed) return go(_Step.privacy);
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final selected = _result();
      if (!selected.hasAudioConsent) return;
      await widget.onComplete(selected);
      if (mounted && widget.reopened) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Could not save setup. Please try again.');
      }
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
        next();
      } else {
        setState(
          () => error =
              'Microphone access is off. You can continue without it, or enable access in ${kIsWeb ? 'your browser\'s settings for this site' : 'your device privacy settings'} and retry.',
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

  Future<void> turnOnReminders() async {
    if (saving) return;
    if (reminderTimes.isEmpty || reminderDays.isEmpty) {
      setState(() => reminderError = 'Choose at least one time and one day.');
      return;
    }
    setState(() {
      saving = true;
      reminderError = null;
    });
    try {
      final granted = await reminders.notifier.requestPermission();
      if (!mounted) return;
      if (!granted) {
        setState(
          () => reminderError =
              'Notifications are off for Voice Lab. You can turn them on later in $notificationSettingsPlace, then in Settings → Practice reminders.',
        );
        return;
      }
      final current = savedReminders ?? const ReminderSettings();
      final taken = {for (final r in current.reminders) r.minuteOfDay};
      var i = 0;
      final added = [
        for (final m in reminderTimes.toList()..sort())
          if (!taken.contains(m))
            Reminder(
              id: 'onboarding-${DateTime.now().microsecondsSinceEpoch}-${i++}',
              hour: m ~/ 60,
              minute: m % 60,
              days: {...reminderDays},
            ),
      ];
      final next = current.copyWith(
        enabled: true,
        reminders: [...current.reminders, ...added],
      );
      await reminders.save(next);
      if (!mounted) return;
      setState(() {
        savedReminders = next;
        remindersOn = true;
      });
      this.next();
    } catch (_) {
      if (mounted) {
        setState(() => reminderError = 'Could not set up reminders. Retry.');
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> openReminderSettings() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => RemindersScreen(reminders: reminders)),
    );
    await _loadReminders();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final canSkip = step.index < _Step.privacy.index;
    final firstStep = widget.initial.onboardingComplete && needsAgreement
        ? _Step.privacy
        : _Step.welcome;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              // The progress bar takes whatever the button leaves, so on
              // tablets it spans the row instead of stopping halfway.
              child: LayoutBuilder(
                builder: (context, c) => Row(
                  children: [
                    SizedBox(
                      width: 48,
                      child: step.index > firstStep.index
                          ? IconButton(
                              tooltip: 'Previous page',
                              onPressed: saving
                                  ? null
                                  : () => go(_Step.values[step.index - 1]),
                              icon: const Icon(Icons.arrow_back_rounded),
                            )
                          : null,
                    ),
                    Expanded(child: _Progress(step: step.index, total: 8)),
                    const SizedBox(width: 8),
                    if (canSkip || (widget.reopened && agreed))
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: (c.maxWidth - 56) / 2,
                        ),
                        child: TextButton(
                          onPressed: saving ? null : skip,
                          child: Text(
                            widget.reopened
                                ? 'Close introduction'
                                : 'Skip onboarding',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
                          ),
                        ),
                      )
                    else
                      const SizedBox(width: 48),
                  ],
                ),
              ),
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: reduced
                    ? Duration.zero
                    : const Duration(milliseconds: 280),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween(
                      begin: const Offset(.04, 0),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: SingleChildScrollView(
                  key: ValueKey(step),
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: _page(context),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _page(BuildContext context) => switch (step) {
    _Step.welcome => _welcome(context),
    _Step.direction => _direction(context),
    _Step.live => _tour(
      context,
      art: PitchLineArt(
        band: direction?.lower == null
            ? null
            : RangeValues(direction!.lower!, direction!.upper!),
        // The shaded band is a target range: light green, as on every graph.
        bandColor: PitchBands.target(Theme.of(context).colorScheme),
      ),
      eyebrow: 'Live',
      title: 'See your pitch as you speak',
      body: direction?.lower == null
          ? 'Speak, hum or read, and watch your pitch draw a line in real time. Set a target range whenever you like and it appears as a shaded band.'
          : 'Speak, hum or read, and watch your pitch draw a line in real time. The shaded band is your ${direction!.bandLabel.toLowerCase()} starting range, ${direction!.lower!.round()}–${direction!.upper!.round()} Hz.',
      points: const [
        (Icons.music_note_rounded, 'A big live readout with the nearest note'),
        (
          Icons.blur_on_rounded,
          'Resonance tracks and a spectrogram, when you\'re curious',
        ),
        (Icons.open_in_full_rounded, 'Expand any graph to full screen'),
      ],
    ),
    _Step.practice => _tour(
      context,
      art: const ResultsArt(),
      eyebrow: 'Practice',
      title: 'Practise, then see how it went',
      body:
          'Record a session and the pitch graph fills the screen. Read the built-in passage or speak freely. When you stop, you\'ll see your average pitch and how much of the time you were too low, in range or too high.',
      points: const [
        (
          Icons.play_circle_outline_rounded,
          'Play it back with graphs that follow along',
        ),
        (Icons.piano_rounded, 'Pitch match: hear a note, then sing it back'),
        (
          Icons.record_voice_over_outlined,
          'Guided vowels for exploring resonance',
        ),
      ],
    ),
    _Step.progress => _tour(
      context,
      art: const StreakArt(),
      eyebrow: 'Progress',
      title: 'Small steps, every day',
      body:
          'A day counts toward your streak as soon as you turn on the microphone and speak, in any tool. History shows your median pitch over time, so you see the trend rather than one good or bad day.',
      points: const [
        (
          Icons.insights_rounded,
          'Median pitch per session, with your target band',
        ),
        (Icons.ios_share_rounded, 'Export sessions whenever you want a copy'),
      ],
    ),
    _Step.privacy => _privacy(context),
    _Step.reminders => _reminders(context),
    _Step.done => _done(context),
  };

  Widget _title(BuildContext context, String text) => Semantics(
    header: true,
    child: Text(
      text,
      style: Theme.of(
        context,
      ).textTheme.headlineMedium!.copyWith(fontWeight: FontWeight.w700),
    ),
  );

  Widget _eyebrow(BuildContext context, String text) => Text(
    text.toUpperCase(),
    style: Theme.of(context).textTheme.labelMedium!.copyWith(
      color: Theme.of(context).colorScheme.primary,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.1,
    ),
  );

  Widget _error(BuildContext context, String? text) => text == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Semantics(
            liveRegion: true,
            child: Text(
              text,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        );

  List<Widget> _welcome(BuildContext context) {
    final theme = Theme.of(context);
    return [
      const SizedBox(height: 24),
      const Center(child: VoiceWaveArt()),
      const SizedBox(height: 36),
      Semantics(
        header: true,
        child: Text(
          'Welcome to Voice Lab',
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineLarge!.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      const SizedBox(height: 12),
      Text(
        'A private place to explore your voice and practise at your own pace. Let\'s set things up together. It takes about a minute.',
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyLarge!.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: 32),
      FilledButton(
        onPressed: next,
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        child: const Text('Get started'),
      ),
      const SizedBox(height: 20),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (final c in const [
            VoiceLabMark.transBlue,
            VoiceLabMark.transPink,
            Color(0xFFB8C0CC),
            VoiceLabMark.transPink,
            VoiceLabMark.transBlue,
          ])
            Container(
              width: 6,
              height: 6,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(color: c, shape: BoxShape.circle),
            ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              'Made with trans and non-binary people in mind',
              style: theme.textTheme.bodySmall!.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    ];
  }

  static const _directions = [
    (
      VoiceGoal.feminize,
      'Feminizing',
      'Higher, brighter, lighter',
      Icons.north_east_rounded,
    ),
    (
      VoiceGoal.masculinize,
      'Masculinizing',
      'Lower, deeper, fuller',
      Icons.south_east_rounded,
    ),
    (
      VoiceGoal.androgynous,
      'Androgynous',
      'Somewhere in between',
      Icons.swap_vert_rounded,
    ),
    (
      VoiceGoal.explore,
      'Just exploring',
      'No target yet. See where it goes',
      Icons.explore_outlined,
    ),
  ];

  List<Widget> _direction(BuildContext context) {
    final theme = Theme.of(context);
    return [
      _eyebrow(context, 'About you'),
      const SizedBox(height: 8),
      _title(context, 'Which way is your voice heading?'),
      const SizedBox(height: 8),
      Text(
        'This sets a starting pitch range. You can fine-tune it or change direction any time in Settings.',
        style: theme.textTheme.bodyLarge!.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: 20),
      LayoutBuilder(
        builder: (context, c) {
          final twoColumns =
              c.maxWidth >= 440 &&
              MediaQuery.textScalerOf(context).scale(1) <= 1.3;
          final cards = [
            for (final (goal, title, subtitle, icon) in _directions)
              _DirectionCard(
                goal: goal,
                title: title,
                subtitle: subtitle,
                icon: icon,
                selected: direction == goal,
                onTap: () => chooseDirection(goal),
              ),
          ];
          if (!twoColumns) {
            return Column(
              children: [
                for (final card in cards) ...[card, const SizedBox(height: 10)],
              ],
            );
          }
          return Column(
            children: [
              for (var i = 0; i < cards.length; i += 2) ...[
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: cards[i]),
                      const SizedBox(width: 10),
                      Expanded(child: cards[i + 1]),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],
            ],
          );
        },
      ),
      const SizedBox(height: 4),
      Text(
        'Pitch is only one part of how a voice is heard, and these ranges describe sound, not who you are.',
        style: theme.textTheme.bodySmall!.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: 24),
      Text(
        'What would you like to work on? (optional)',
        style: theme.textTheme.titleSmall,
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final g in PracticeGoal.values)
            FilterChip(
              label: Text(g.label),
              selected: goals.contains(g),
              onSelected: (on) =>
                  setState(() => on ? goals.add(g) : goals.remove(g)),
            ),
        ],
      ),
      const SizedBox(height: 28),
      FilledButton(
        key: _directionContinue,
        onPressed: direction == null ? null : next,
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        child: Text(direction == null ? 'Choose one to continue' : 'Continue'),
      ),
    ];
  }

  List<Widget> _tour(
    BuildContext context, {
    required Widget art,
    required String eyebrow,
    required String title,
    required String body,
    required List<(IconData, String)> points,
  }) {
    final theme = Theme.of(context);
    return [
      art,
      const SizedBox(height: 28),
      _eyebrow(context, eyebrow),
      const SizedBox(height: 8),
      _title(context, title),
      const SizedBox(height: 12),
      Text(body, style: theme.textTheme.bodyLarge),
      const SizedBox(height: 20),
      for (final (icon, text) in points)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: .1),
                  borderRadius: BorderRadius.circular(LabRadius.panel),
                ),
                child: Icon(icon, size: 19, color: theme.colorScheme.primary),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
            ],
          ),
        ),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: next,
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        child: const Text('Continue'),
      ),
    ];
  }

  List<Widget> _privacy(BuildContext context) {
    final theme = Theme.of(context);
    final asking = needsAgreement && permissionAllowed != true;
    return [
      const PrivacyArt(),
      const SizedBox(height: 20),
      _eyebrow(context, 'Privacy'),
      const SizedBox(height: 8),
      _title(context, 'Your recordings, your choice'),
      const SizedBox(height: 16),
      for (final (icon, title, text) in const [
        (
          Icons.phone_iphone_rounded,
          'Stays on this device',
          'All analysis happens here. No accounts, uploads, ads, analytics or model training.',
        ),
        (
          Icons.mic_none_rounded,
          'Microphone only when you press Start',
          'Allowing the microphone doesn\'t start recording. It turns off when you stop or leave.',
        ),
        (
          Icons.delete_outline_rounded,
          'You decide what\'s kept',
          'Live analysis is never saved. Practice recordings stay until you discard or delete them.',
        ),
      ])
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: theme.colorScheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleSmall),
                    const SizedBox(height: 2),
                    Text(text, style: theme.textTheme.bodyMedium),
                  ],
                ),
              ),
            ],
          ),
        ),
      const SizedBox(height: 6),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(LabRadius.panel),
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        child: needsAgreement
            ? Text(localAudioAgreementText, style: theme.textTheme.bodyMedium)
            : const Text(
                'Your local audio agreement is already saved. Microphone access is still controlled by ${kIsWeb ? 'your browser\'s settings for this site' : 'your device settings'}.',
              ),
      ),
      const SizedBox(height: 10),
      Text(
        'Recordings are stored encrypted on this device. Export happens only when you choose it.',
        style: theme.textTheme.bodySmall!.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      _error(context, error),
      const SizedBox(height: 24),
      FilledButton(
        onPressed: saving ? null : (asking ? agreeAndRequest : next),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        child: Text(
          saving
              ? 'Setting up…'
              : !asking
              ? 'Continue'
              : permissionAllowed == false
              ? 'Retry microphone permission'
              : 'Agree and enable microphone',
        ),
      ),
      if (asking && permissionAllowed == false) ...[
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: saving ? null : next,
          child: const Text('Continue without microphone'),
        ),
      ],
    ];
  }

  String _time(BuildContext context, int m) =>
      MaterialLocalizations.of(context).formatTimeOfDay(
        TimeOfDay(hour: m ~/ 60, minute: m % 60),
        alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
      );

  static const _presets = [
    (9 * 60, 'Morning', Icons.wb_twilight_rounded),
    (12 * 60 + 30, 'Midday', Icons.light_mode_outlined),
    (18 * 60, 'Evening', Icons.wb_sunny_outlined),
    (21 * 60, 'Night', Icons.nights_stay_outlined),
  ];

  List<Widget> _reminders(BuildContext context) {
    final theme = Theme.of(context);
    final supported = reminders.notifier.supported;
    final existing = savedReminders;
    final alreadyOn = existing != null && existing.enabled;
    final custom = reminderTimes.where((m) => !_presets.any((p) => p.$1 == m));
    return [
      const Center(child: BellArt()),
      const SizedBox(height: 20),
      _eyebrow(context, 'Reminders'),
      const SizedBox(height: 8),
      _title(context, 'Want a gentle nudge to practise?'),
      const SizedBox(height: 8),
      Text(
        'Short, regular practice helps most. Pick when you\'d like a reminder. You can add more times, change days or write your own messages later.',
        style: theme.textTheme.bodyLarge!.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      if (kIsWeb && supported) ...[
        const SizedBox(height: 12),
        const InfoNote(text: remindersInBrowser),
      ],
      const SizedBox(height: 20),
      if (!supported) ...[
        Text(remindersUnavailable),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: next,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          child: const Text('Continue'),
        ),
      ] else if (alreadyOn) ...[
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(LabRadius.panel),
            border: Border.all(color: theme.colorScheme.outlineVariant),
          ),
          child: Row(
            children: [
              Icon(
                Icons.check_circle_rounded,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Reminders are on: ${existing.reminders.where((r) => r.enabled).length} times, ${existing.weeklyCount} a week.',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: next,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          child: const Text('Continue'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: openReminderSettings,
          child: const Text('Change reminders'),
        ),
      ] else ...[
        Text('When?', style: theme.textTheme.titleSmall),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (m, label, icon) in _presets)
              FilterChip(
                avatar: Icon(
                  icon,
                  size: 18,
                  color: reminderTimes.contains(m)
                      ? theme.colorScheme.surface
                      : theme.colorScheme.onSurface,
                ),
                label: Text('$label · ${_time(context, m)}'),
                selected: reminderTimes.contains(m),
                showCheckmark: false,
                onSelected: (on) => setState(() {
                  on ? reminderTimes.add(m) : reminderTimes.remove(m);
                  reminderError = null;
                }),
              ),
            for (final m in custom.toList()..sort())
              InputChip(
                label: Text(_time(context, m)),
                selected: true,
                showCheckmark: false,
                onDeleted: () => setState(() => reminderTimes.remove(m)),
                deleteButtonTooltipMessage: 'Remove ${_time(context, m)}',
              ),
            ActionChip(
              avatar: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Another time'),
              onPressed: () async {
                final picked = await showTimePicker(
                  context: context,
                  helpText: 'Reminder time',
                  initialTime: const TimeOfDay(hour: 15, minute: 0),
                );
                if (picked != null) {
                  setState(
                    () => reminderTimes.add(picked.hour * 60 + picked.minute),
                  );
                }
              },
            ),
          ],
        ),
        const SizedBox(height: 18),
        Text('Which days?', style: theme.textTheme.titleSmall),
        const SizedBox(height: 10),
        DayPicker(
          days: reminderDays,
          onChanged: (v) => setState(() {
            reminderDays = v;
            reminderError = null;
          }),
        ),
        _error(context, reminderError),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: saving ? null : turnOnReminders,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          icon: const Icon(Icons.notifications_active_outlined),
          label: Text(saving ? 'Setting up…' : 'Turn on reminders'),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextButton(
                onPressed: saving ? null : next,
                child: const Text('Not now'),
              ),
            ),
            Expanded(
              child: TextButton(
                onPressed: saving ? null : openReminderSettings,
                child: const Text('More options'),
              ),
            ),
          ],
        ),
      ],
    ];
  }

  List<Widget> _done(BuildContext context) {
    final theme = Theme.of(context);
    final goal = direction ?? widget.initial.goal;
    final result = _result();
    final range = VoicePreferences.validRange(result.lower, result.upper)
        ? '${result.lower!.round()}–${result.upper!.round()} Hz'
        : 'Set it any time in Settings';
    final title = _directions.firstWhere((d) => d.$1 == goal).$2;
    final r = savedReminders;
    final reminderText = r != null && r.enabled && r.weeklyCount > 0
        ? '${r.reminders.where((x) => x.enabled).length} times, ${r.weeklyCount} a week'
        : 'Off. Turn them on in Settings';
    final mic = needsAgreement && permissionAllowed != true
        ? 'Off. Allow it in your ${kIsWeb ? 'browser\'s site settings' : 'device settings'}'
        : 'Ready when you press Start';
    return [
      const Center(child: CelebrationArt()),
      const SizedBox(height: 16),
      Semantics(
        header: true,
        child: Text(
          'You\'re all set',
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineLarge!.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        'Go at your own pace. Be kind to your voice: if anything feels tight or tired, take a break.',
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyLarge!.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: 24),
      DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(LabRadius.panel),
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        child: Column(
          children: [
            for (final (i, (icon, label, value)) in [
              (Icons.multiline_chart_rounded, title, range),
              (Icons.notifications_none_rounded, 'Reminders', reminderText),
              (Icons.mic_none_rounded, 'Microphone', mic),
            ].indexed) ...[
              if (i > 0) const Divider(height: 1),
              ListTile(
                leading: Icon(icon, color: theme.colorScheme.primary),
                title: Text(label),
                subtitle: Text(value),
              ),
            ],
          ],
        ),
      ),
      _error(context, error),
      const SizedBox(height: 24),
      FilledButton(
        onPressed: saving ? null : finish,
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        child: Text(
          saving
              ? 'Setting up…'
              : widget.reopened
              ? 'Done'
              : 'Start practising',
        ),
      ),
    ];
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.step, required this.total});
  final int step, total;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Step ${step + 1} of $total',
      excludeSemantics: true,
      child: Row(
        children: [
          for (var i = 0; i < total; i++)
            Expanded(
              child: AnimatedContainer(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 250),
                height: 5,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(
                  color: i <= step ? colors.primary : colors.outlineVariant,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DirectionCard extends StatelessWidget {
  const _DirectionCard({
    required this.goal,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
  });
  final VoiceGoal goal;
  final String title, subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tone = PitchBands.goalColor(goal, theme.colorScheme);
    final range = goal.lower == null
        ? 'Your own range'
        : '${goal.lower!.round()}–${goal.upper!.round()} Hz';
    return Semantics(
      button: true,
      selected: selected,
      label: '$title. $subtitle. $range',
      excludeSemantics: true,
      child: Material(
        color: selected
            ? tone.withValues(alpha: .1)
            : theme.colorScheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? tone : theme.colorScheme.outlineVariant,
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: tone.withValues(alpha: .15),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, color: tone),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleMedium!.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(subtitle, style: theme.textTheme.bodyMedium),
                      const SizedBox(height: 6),
                      Text(
                        range,
                        style: theme.textTheme.labelMedium!.copyWith(
                          color: tone,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                AnimatedOpacity(
                  opacity: selected ? 1 : 0,
                  duration: const Duration(milliseconds: 150),
                  child: Icon(Icons.check_circle_rounded, color: tone),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
