import 'dart:async';
import 'package:flutter/material.dart';
import 'voice_lab_mark.dart';
import '../core/audio/record_audio_capture_service.dart';
import '../features/practice_sessions/practice_session_controller.dart';
import '../features/practice_sessions/practice_session_screen.dart';
import '../features/practice_sessions/practice_preferences.dart';
import '../features/practice_sessions/session_repository.dart';
import '../features/practice_sessions/session_models.dart';
import '../features/practice_sessions/session_replay_controller.dart';
import '../features/practice_sessions/wav_picker.dart';
import '../core/models/voice_preferences.dart';
import '../features/home/home_screen.dart';
import '../features/history/history_screen.dart';
import '../features/live_analysis/live_analysis_controller.dart';
import '../features/live_analysis/live_analysis_screen.dart';
import '../features/practice/practice_hub_screen.dart';
import '../features/reference_samples/reference_samples_screen.dart';
import '../features/reminders/reminder_service.dart';

/// One navigation owner; the workspace retains its existing controller/state.
/// Every destination change stops input. Home navigation never starts the mic.
///
/// Destinations: 0 Home · 1 Live · 2 Practice · 3 History · 4 Settings.
/// Live hosts the Live / Vowels / Pitch match modes of the analysis workspace
/// (workspace 0 / 1 / 3); Settings is workspace 2 of the same screen.
class VoiceLabShell extends StatefulWidget {
  const VoiceLabShell({
    super.key,
    this.controller,
    this.sessionRepository,
    required this.preferences,
    required this.onPreferencesChanged,
    this.pickWav,
    this.replayFactory,
  });
  final LiveAnalysisController? controller;

  /// Chooses a WAV file to import (the system picker by default).
  final WavPicker? pickWav;

  /// Builds the replay for reviewed sessions (tests inject a fake player).
  final SessionReplayController Function(String path, PracticeSession session)?
  replayFactory;
  final SessionRepository? sessionRepository;
  final VoicePreferences preferences;
  final Future<void> Function(VoicePreferences) onPreferencesChanged;
  @override
  State<VoiceLabShell> createState() => _VoiceLabShellState();
}

class _VoiceLabShellState extends State<VoiceLabShell> {
  late final controller =
      widget.controller ?? LiveAnalysisController(RecordAudioCaptureService());
  int destination = 0, workspace = 0, liveMode = 0;
  bool openingReferences = false;
  bool openingSession = false;
  int historyRevision = 0;
  Future<SessionRepository>? repository;

  /// Lets the user choose a WAV file and opens it as an analysed session.
  Future<void> importWav() async {
    if (openingSession) return;
    final picked = await (widget.pickWav ?? pickWavFile)();
    if (picked == null || !mounted) return;
    try {
      await openSession(null, null, picked);
    } finally {
      unawaited(releasePickedFiles());
    }
  }

  /// Converts and analyses [picked] with a progress dialog. True when the
  /// session is ready to review; otherwise explains why and returns false.
  Future<bool> _import(
    PracticeSessionController practice,
    PickedWav picked,
  ) async {
    var open = true;
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => PopScope(
          canPop: false,
          child: ListenableBuilder(
            listenable: practice,
            builder: (context, _) => AlertDialog(
              title: const Text('Importing'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    picked.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 16),
                  LinearProgressIndicator(
                    value: practice.progress > 0 ? practice.progress : null,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    practice.progress < PracticeSessionController.importShare
                        ? 'Reading the audio • ${(practice.progress * 100).round()}%'
                        : 'Analysing pitch and resonance • ${(practice.progress * 100).round()}%',
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: practice.cancelAnalysis,
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ),
        ),
      ).whenComplete(() => open = false),
    );
    await practice.importWav(picked.path, name: picked.sessionName);
    if (mounted && open) Navigator.of(context, rootNavigator: true).pop();
    if (practice.state == PracticeState.results) return true;
    if (mounted) {
      final cancelled =
          practice.error?.startsWith('Analysis cancelled') ?? false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            cancelled
                ? 'Import cancelled. Nothing was kept.'
                : 'Couldn’t import ${picked.name}. ${practice.error ?? ''}',
          ),
        ),
      );
    }
    return false;
  }

  Future<void> openSession([
    SessionEntry? entry,
    SessionDisplay? display,
    PickedWav? imported,
  ]) async {
    if (openingSession) return;
    openingSession = true;
    PracticeSessionController? practice;
    try {
      await controller.stop();
      if (controller.state == CaptureState.error) {
        throw StateError(controller.message);
      }
      final repo = await (repository ??= (widget.sessionRepository == null
          ? SessionRepository.local()
          : Future.value(widget.sessionRepository!)));
      // Unreadable practice options must not block practising: use defaults.
      final prefs = await PracticePreferences.load().catchError(
        (Object _) => PracticePreferences(),
      );
      if (display != null) prefs.liveDisplay = display;
      final text = await PracticePreferences.defaultText();
      practice = PracticeSessionController(RecordAudioCaptureService(), repo);
      if (entry != null) {
        if (entry.session == null) {
          throw StateError(entry.problem ?? 'Missing recording');
        }
        await practice.open(entry.session!, isSaved: entry.saved);
      }
      if (imported != null) {
        practice.categories = prefs.categories;
        if (!mounted || !await _import(practice, imported)) return;
      }
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PracticeSessionScreen(
            controller: practice!,
            practicePreferences: prefs,
            defaultText: text,
            preferences: widget.preferences,
            replayFactory: widget.replayFactory,
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Unable to open this session. Existing recordings are kept. Retry, or check Practice settings and History.',
            ),
          ),
        );
      }
    } finally {
      try {
        await practice?.shutdown();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Practice cleanup could not finish. Close this app before starting another recording.',
              ),
            ),
          );
        }
      }
      practice?.dispose();
      openingSession = false;
      // Practice today may silence the rest of today's reminders.
      unawaited(Reminders.instance.refresh());
      if (mounted) setState(() => historyRevision++);
    }
  }

  bool expanded = false;
  static const icons = [
    Icons.home_outlined,
    Icons.multiline_chart_rounded,
    Icons.mic_none_rounded,
    Icons.insights_outlined,
    Icons.settings_outlined,
  ];
  static const selectedIcons = [
    Icons.home_rounded,
    Icons.multiline_chart_rounded,
    Icons.mic_rounded,
    Icons.insights_rounded,
    Icons.settings_rounded,
  ];
  static const labels = ['Home', 'Live', 'Practice', 'History', 'Settings'];

  /// [mode] selects the Live workspace mode (0 Live, 1 Vowels, 3 Pitch match).
  void select(int value, {int? mode}) {
    final modeChanged = mode != null && mode != liveMode;
    if (destination == value && !modeChanged) return;
    FocusScope.of(context).unfocus();
    unawaited(controller.stop());
    setState(() {
      destination = value;
      expanded = false;
      if (mode != null) liveMode = mode;
      if (value == 1) workspace = liveMode;
      if (value == 4) workspace = 2;
    });
  }

  Future<void> openReferences() async {
    if (openingReferences) return;
    openingReferences = true;
    try {
      await controller.stop();
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => ReferenceSamplesScreen(
            vowel: 'a',
            audioConsentAcceptedAt: widget.preferences.hasAudioConsent
                ? widget.preferences.audioConsentAcceptedAt
                : null,
          ),
        ),
      );
    } finally {
      openingReferences = false;
    }
  }

  RangeValues? get goal =>
      VoicePreferences.validRange(
        widget.preferences.lower,
        widget.preferences.upper,
      )
      ? RangeValues(widget.preferences.lower!, widget.preferences.upper!)
      : null;

  @override
  void initState() {
    super.initState();
    Reminders.instance.taps.addListener(_openFromReminder);
    Reminders.instance.starts.addListener(_startFromReminder);
    final launch = Reminders.instance.consumeLaunchAction();
    if (launch != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        launch == ReminderAction.start ? _startFromReminder() : select(2);
      });
    }
  }

  /// Tapping a practice reminder opens Practice (unless a recording is open).
  void _openFromReminder() {
    if (mounted && !openingSession) select(2);
  }

  /// The reminder's *Start* button opens a new practice session.
  void _startFromReminder() {
    if (!mounted || openingSession) return;
    select(2);
    unawaited(openSession());
  }

  @override
  void dispose() {
    Reminders.instance.taps.removeListener(_openFromReminder);
    Reminders.instance.starts.removeListener(_startFromReminder);
    if (widget.controller == null) {
      controller.dispose();
    } else {
      unawaited(controller.stop());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final desktop =
          constraints.maxWidth >= 840 &&
          constraints.maxHeight >= 420 &&
          !expanded;
      final reduced = MediaQuery.disableAnimationsOf(context);
      final stackIndex = switch (destination) {
        0 => 0,
        1 || 4 => 1,
        2 => 2,
        _ => 3,
      };
      Widget slot(int index, Widget child) => ExcludeFocus(
        excluding: stackIndex != index,
        child: TickerMode(enabled: stackIndex == index, child: child),
      );
      final contents = IndexedStack(
        index: stackIndex,
        children: [
          slot(
            0,
            HomeScreen(
              onAnalyse: () => select(1, mode: 0),
              onVowels: () => select(1, mode: 1),
              onPitchMatch: () => select(1, mode: 3),
              onSession: () => openSession(),
              onHistory: () => select(3),
              repository: widget.sessionRepository,
              revision: historyRevision,
              goals: widget.preferences.practiceGoals,
              onReading: () => openSession(null, SessionDisplay.reading),
              onSpectrogram: () =>
                  openSession(null, SessionDisplay.spectrogram),
              onRecent: (entry) => openSession(entry),
            ),
          ),
          slot(
            1,
            LiveAnalysisScreen(
              controller: controller,
              preferences: widget.preferences,
              onPreferencesChanged: widget.onPreferencesChanged,
              embedded: true,
              workspaceDestination: workspace,
              onPracticeSession: () => openSession(),
              onExpansionChanged: (value) => setState(() => expanded = value),
              onWorkspaceSelected: (value) =>
                  value == 2 ? select(4) : select(1, mode: value),
            ),
          ),
          slot(
            2,
            PracticeHubScreen(
              onSession: (display) => openSession(null, display),
              onImport: importWav,
              onPitchMatch: () => select(1, mode: 3),
              onVowels: () => select(1, mode: 1),
              onReferences: openReferences,
            ),
          ),
          ExcludeFocus(
            excluding: stackIndex != 3,
            child: HistoryScreen(
              key: ValueKey(historyRevision),
              active: destination == 3,
              repository: widget.sessionRepository,
              goal: goal,
              onAnalyse: () => select(1, mode: 0),
              onOpen: openSession,
              onImport: importWav,
            ),
          ),
        ],
      );
      final compactLabels = MediaQuery.textScalerOf(context).scale(1) > 1.3;
      // Captured at build: an expanded graph handles its own Back first.
      final expandedNow = expanded;
      return PopScope(
        canPop: destination == 0 && !expandedNow,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && !expandedNow && destination != 0) select(0);
        },
        child: Scaffold(
          bottomNavigationBar: desktop || expanded
              ? null
              : DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                    ),
                  ),
                  child: NavigationBar(
                    animationDuration: reduced
                        ? Duration.zero
                        : const Duration(milliseconds: 180),
                    selectedIndex: destination,
                    labelBehavior: compactLabels
                        ? NavigationDestinationLabelBehavior.onlyShowSelected
                        : NavigationDestinationLabelBehavior.alwaysShow,
                    onDestinationSelected: select,
                    destinations: [
                      for (var i = 0; i < labels.length; i++)
                        NavigationDestination(
                          icon: Icon(icons[i]),
                          selectedIcon: Icon(selectedIcons[i]),
                          label: labels[i],
                        ),
                    ],
                  ),
                ),
          body: SafeArea(
            child: Row(
              children: [
                if (desktop) ...[
                  // Scrollable rail keeps all destinations reachable in short windows.
                  SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight,
                      ),
                      child: IntrinsicHeight(
                        child: NavigationRail(
                          selectedIndex: destination,
                          labelType:
                              constraints.maxWidth >= 1100 && !compactLabels
                              ? NavigationRailLabelType.none
                              : NavigationRailLabelType.all,
                          extended:
                              constraints.maxWidth >= 1100 && !compactLabels,
                          onDestinationSelected: select,
                          leading: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const VoiceLabMark(),
                                if (constraints.maxWidth >= 1100 &&
                                    !compactLabels) ...[
                                  const SizedBox(width: 10),
                                  Text(
                                    'Voice Lab',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleMedium,
                                  ),
                                ],
                              ],
                            ),
                          ),
                          destinations: [
                            for (var i = 0; i < labels.length; i++)
                              NavigationRailDestination(
                                icon: Tooltip(
                                  message: labels[i],
                                  child: Icon(icons[i]),
                                ),
                                selectedIcon: Icon(selectedIcons[i]),
                                label: Text(labels[i]),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const VerticalDivider(width: 1),
                ],
                Expanded(child: contents),
              ],
            ),
          ),
        ),
      );
    },
  );
}
