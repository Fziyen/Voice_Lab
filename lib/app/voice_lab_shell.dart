import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../core/audio/record_audio_capture_service.dart';
import '../core/models/voice_preferences.dart';
import '../core/platform/app_updates.dart';
import '../core/platform/incoming_files.dart';
import '../features/history/history_screen.dart';
import '../features/home/home_screen.dart';
import '../features/live_analysis/live_analysis_controller.dart';
import '../features/live_analysis/live_analysis_screen.dart';
import '../features/practice_sessions/audio_picker.dart';
import '../features/practice_sessions/passages.dart';
import '../features/practice_sessions/practice_log.dart';
import '../features/practice_sessions/practice_preferences.dart';
import '../features/practice_sessions/practice_session_controller.dart';
import '../features/practice_sessions/practice_session_screen.dart';
import '../features/practice_sessions/session_models.dart';
import '../features/practice_sessions/session_replay_controller.dart';
import '../features/practice_sessions/session_repository.dart';
import '../features/reference_samples/reference_samples_screen.dart';
import '../features/reminders/reminder_models.dart';
import '../features/reminders/reminder_service.dart';
import '../features/routine/daily_routine.dart';
import '../features/routine/daily_routine_screen.dart';
import 'voice_lab_mark.dart';
import 'website_link.dart';

/// Root navigation. Every destination change stops the microphone; Home never
/// starts it.
///
/// Destinations: 0 Home · 1 Live · 2 History · 3 Settings. Live and Settings
/// are workspaces of the same analysis screen.
class VoiceLabShell extends StatefulWidget {
  const VoiceLabShell({
    super.key,
    this.controller,
    this.sessionRepository,
    required this.preferences,
    required this.onPreferencesChanged,
    this.pickAudio,
    this.replayFactory,
    this.incoming,
    this.updates,
    this.now,
    this.web = kIsWeb,
  });

  /// Running in a browser, where the website is one step back.
  final bool web;
  final LiveAnalysisController? controller;

  /// Today's date and time for Home (store screenshots); the clock by default.
  final DateTime Function()? now;

  /// Files shared to Voice Lab from other apps (the platform's by default on
  /// iPhone and Android).
  final IncomingFiles? incoming;

  /// Looks for new versions (the platform's by default on Mac and Windows).
  final AppUpdates? updates;

  /// Chooses an audio file to import (the system picker by default).
  final AudioPicker? pickAudio;

  /// Builds the replay for reviewed sessions (tests inject a fake player).
  final SessionReplayController Function(String path, PracticeSession session)?
  replayFactory;
  final SessionRepository? sessionRepository;
  final VoicePreferences preferences;
  final Future<void> Function(VoicePreferences) onPreferencesChanged;
  @override
  State<VoiceLabShell> createState() => _VoiceLabShellState();
}

class _VoiceLabShellState extends State<VoiceLabShell>
    with WidgetsBindingObserver {
  late final controller =
      widget.controller ??
      LiveAnalysisController(
        RecordAudioCaptureService(),
        inputBoost: LiveAnalysisController.liveInputBoost(),
      );
  late final IncomingFiles? incoming =
      widget.incoming ?? (IncomingFiles.supported ? IncomingFiles() : null);
  late final AppUpdates? updates =
      widget.updates ?? (AppUpdates.supported ? AppUpdates() : null);
  StreamSubscription<void>? _arrivals;

  /// Shared files waiting their turn: each imports once nothing else is open.
  final waiting = <PickedAudio>[];
  Timer? _retryImport;
  int destination = 0, workspace = 0, liveMode = 0;
  bool openingReferences = false;
  bool openingSession = false;
  int historyRevision = 0;
  Future<SessionRepository>? repository;

  /// Lets the user choose an audio file and opens it as an analysed session.
  Future<void> importAudio() async {
    if (openingSession) return;
    final picked = await (widget.pickAudio ?? pickAudioFile)();
    if (picked == null || !mounted) return;
    try {
      await openSession(null, null, picked);
    } finally {
      unawaited(releasePickedFiles());
    }
  }

  /// Collects files shared to Voice Lab and imports them in turn. A file
  /// shared during a recording or review waits until that screen closes.
  Future<void> _collectShared({bool sweep = false}) async {
    final inc = incoming;
    if (inc == null) return;
    final files = await inc.take();
    if (sweep) {
      unawaited(inc.sweep(keep: [...waiting, ...files].map((f) => f.path)));
    }
    if (files.isEmpty) return;
    if (!mounted) {
      for (final f in files) {
        unawaited(inc.release(f));
      }
      return;
    }
    waiting.addAll(files);
    if (_busy) {
      final label = files.length == 1
          ? '“${files.single.sessionName}”'
          : '${files.length} recordings';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$label will import when you leave this screen'),
        ),
      );
    }
    _importShared();
  }

  bool get _busy => openingSession || openingRoutine || openingReferences;

  /// Imports the next waiting file when nothing else is open; tried again
  /// whenever a session, the routine or the references close.
  void _importShared() {
    _retryImport?.cancel();
    if (waiting.isEmpty || !mounted || _busy) return;
    // Something else is on top (a dialog or a sheet): look again shortly.
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) {
      _retryImport = Timer(const Duration(seconds: 2), _importShared);
      return;
    }
    final next = waiting.removeAt(0);
    unawaited(
      openSession(null, null, next).whenComplete(() => incoming?.release(next)),
    );
  }

  void _afterScreen() {
    if (waiting.isNotEmpty) Future.microtask(_importShared);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the app that shared a file: collect it even if the
    // platform's nudge was missed.
    if (state == AppLifecycleState.resumed) unawaited(_collectShared());
  }

  /// Converts and analyses [picked] with a progress dialog. True when the
  /// session is ready to review; otherwise explains why and returns false.
  Future<bool> _import(
    PracticeSessionController practice,
    PickedAudio picked,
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
    await practice.importAudio(picked.path, picked.sessionName);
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
    PickedAudio? imported,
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
      // A split view that already shows what was asked for stays.
      if (display != null &&
          !(prefs.liveDisplay == SessionDisplay.split &&
              display.pane != null &&
              prefs.splitShows(display.pane!))) {
        prefs.liveDisplay = display;
      }
      final passages = await PassageLibrary.load();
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
      final exit = await Navigator.of(context).push(
        MaterialPageRoute<PracticeExit>(
          builder: (_) => PracticeSessionScreen(
            controller: practice!,
            practicePreferences: prefs,
            defaultText: passages.rainbow,
            passages: passages,
            preferences: widget.preferences,
            onPreferencesChanged: widget.onPreferencesChanged,
            replayFactory: widget.replayFactory,
          ),
        ),
      );
      if (mounted && exit != null) _afterSession(exit, practice.session?.name);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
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
            const SnackBar(
              content: Text(
                'Practice cleanup could not finish. Close this app before starting another recording.',
              ),
            ),
          );
        }
      }
      practice?.dispose();
      openingSession = false;
      _afterScreen();
      // Practice today may silence the rest of today's reminders.
      unawaited(Reminders.instance.refresh());
      if (mounted) setState(() => historyRevision++);
    }
  }

  bool openingRoutine = false;

  /// The guided daily routine; its last step records a reading.
  Future<void> openRoutine() async {
    if (openingRoutine || openingSession) return;
    openingRoutine = true;
    try {
      await controller.stop();
      final store = RoutineSettingsStore();
      final settings = await store.load();
      if (!mounted) return;
      final exit = await Navigator.of(context).push(
        MaterialPageRoute<RoutineExit>(
          builder: (_) => DailyRoutineScreen(
            controller: controller,
            preferences: widget.preferences,
            onPreferencesChanged: widget.onPreferencesChanged,
            settings: settings,
            settingsStore: store,
          ),
        ),
      );
      if (mounted) setState(() => historyRevision++);
      if (mounted && exit == RoutineExit.finished) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Daily routine done for today')),
        );
      }
      if (mounted && exit == RoutineExit.read) {
        await openSession(null, SessionDisplay.reading);
      }
    } finally {
      openingRoutine = false;
      _afterScreen();
      // A routine today may silence the rest of today's reminders.
      unawaited(Reminders.instance.refresh());
    }
  }

  /// A save goes straight to History, where the session now is.
  void _afterSession(PracticeExit exit, String? name) {
    if (exit != PracticeExit.deleted) select(_history);
    final label = name == null ? 'Session' : '“$name”';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(switch (exit) {
          PracticeExit.saved => '$label saved to History',
          PracticeExit.edited => 'Changes to $label saved',
          PracticeExit.deleted => '$label deleted',
        }),
      ),
    );
  }

  bool expanded = false;
  static const icons = [
    Icons.home_outlined,
    Icons.multiline_chart_rounded,
    Icons.insights_outlined,
    Icons.settings_outlined,
  ];
  static const selectedIcons = [
    Icons.home_rounded,
    Icons.multiline_chart_rounded,
    Icons.insights_rounded,
    Icons.settings_rounded,
  ];
  static const labels = ['Home', 'Live', 'History', 'Settings'];
  static const _home = 0, _live = 1, _history = 2, _settings = 3;

  /// [mode] selects the Live workspace mode (0 Live, 1 Vowels, 3 Pitch match,
  /// 4 Melody).
  void select(int value, {int? mode}) {
    final modeChanged = mode != null && mode != liveMode;
    if (destination == value && !modeChanged) return;
    FocusScope.of(context).unfocus();
    unawaited(controller.stop());
    setState(() {
      destination = value;
      expanded = false;
      if (mode != null) liveMode = mode;
      if (value == _live) workspace = liveMode;
      if (value == _settings) workspace = 2;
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
            audioConsentAcceptedAt: widget.preferences.hasAudioConsent
                ? widget.preferences.audioConsentAcceptedAt
                : null,
          ),
        ),
      );
    } finally {
      openingReferences = false;
      _afterScreen();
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
    PracticeLog.recorded.addListener(_practised);
    WidgetsBinding.instance.addObserver(this);
    final inc = incoming;
    if (inc != null) {
      inc.listen();
      _arrivals = inc.arrived.listen((_) => unawaited(_collectShared()));
      // Files shared before the app was ready (or while onboarding).
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(_collectShared(sweep: true)),
      );
    }
    unawaited(updates?.start());
    final launch = Reminders.instance.consumeLaunchAction();
    if (launch != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        launch == ReminderAction.start
            ? unawaited(_startFromReminder())
            : select(_home);
      });
    }
  }

  /// Practice today may silence the rest of today's reminders.
  void _practised() => unawaited(Reminders.instance.refresh());

  /// A reminder tap opens Home (unless a recording is open).
  void _openFromReminder() {
    if (mounted && !openingSession) select(_home);
  }

  /// Begin practice opens the daily routine or a practice session, as
  /// chosen in Practice reminders (always a session while the routine is
  /// off).
  Future<void> _startFromReminder() async {
    if (!mounted || openingSession || openingRoutine) return;
    select(_home);
    final settings = await Reminders.instance.load();
    final routine = await RoutineSettingsStore().load();
    if (!mounted) return;
    unawaited(
      settings.beginOpens == ReminderStart.routine && routine.enabled
          ? openRoutine()
          : openSession(),
    );
  }

  @override
  void dispose() {
    Reminders.instance.taps.removeListener(_openFromReminder);
    Reminders.instance.starts.removeListener(_startFromReminder);
    PracticeLog.recorded.removeListener(_practised);
    WidgetsBinding.instance.removeObserver(this);
    _retryImport?.cancel();
    unawaited(_arrivals?.cancel());
    if (widget.incoming == null) incoming?.close();
    if (widget.updates == null) updates?.dispose();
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
      final width = constraints.maxWidth, height = constraints.maxHeight;
      // The side rail on wide windows, and on a phone held sideways, where
      // a bottom bar under the microphone bar would leave the page a strip.
      final desktop =
          (width >= 840 && height >= 420 ||
              width >= 560 && width > height && height < 500) &&
          !expanded;
      final reduced = MediaQuery.disableAnimationsOf(context);
      // Live and Settings share the analysis workspace.
      final stackIndex = switch (destination) {
        _home => 0,
        _live || _settings => 1,
        _ => 2,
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
              onMelody: () => select(1, mode: 4),
              onSession: openSession,
              onRoutine: openRoutine,
              onHistory: () => select(_history),
              onReferences: openReferences,
              repository: widget.sessionRepository,
              now: widget.now,
              revision: historyRevision,
              goals: widget.preferences.practiceGoals,
              goal: goal,
              showResonance: widget.preferences.showResonanceTrend,
              onReading: () => openSession(null, SessionDisplay.reading),
              onSpectrogram: () =>
                  openSession(null, SessionDisplay.spectrogram),
              onRecent: openSession,
              updates: updates,
              // The side rail has its own way back.
              onWebsite: widget.web && !desktop
                  ? () => unawaited(openWebsite(context))
                  : null,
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
              onPracticeSession: openSession,
              updates: updates,
              onExpansionChanged: (value) => setState(() => expanded = value),
              onWorkspaceSelected: (value) =>
                  value == 2 ? select(_settings) : select(_live, mode: value),
            ),
          ),
          ExcludeFocus(
            excluding: stackIndex != 2,
            child: HistoryScreen(
              key: ValueKey(historyRevision),
              active: destination == _history,
              repository: widget.sessionRepository,
              goal: goal,
              showResonance: widget.preferences.showResonanceTrend,
              onAnalyse: () => select(1, mode: 0),
              onOpen: openSession,
              onImport: importAudio,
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
                          trailingAtBottom: true,
                          trailing: widget.web
                              ? WebsiteRailButton(
                                  extended:
                                      constraints.maxWidth >= 1100 &&
                                      !compactLabels,
                                  onPressed: () =>
                                      unawaited(openWebsite(context)),
                                )
                              : null,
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
