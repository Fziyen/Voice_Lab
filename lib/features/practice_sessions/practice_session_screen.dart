import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/adaptive_control_dock.dart';
import '../../app/analysis_widgets.dart' show destructiveButtonStyle;
import '../../app/confirm_dialog.dart';
import '../../app/lab_select.dart';
import '../../app/split_panes.dart';
import '../../core/audio/screen_awake.dart';
import '../../core/models/voice_preferences.dart';
import '../live_analysis/resonance_notice.dart';
import 'passages.dart';
import 'practice_preferences.dart';
import 'practice_recording_controls.dart';
import 'practice_session_controller.dart';
import 'session_graphs.dart';
import 'session_models.dart';
import 'session_replay_controller.dart';
import 'session_results_view.dart';
import 'session_setup.dart';

/// How a practice session screen was closed, for the screen that opened it.
enum PracticeExit {
  /// A new recording was saved.
  saved,

  /// A reopened recording's name or notes were saved.
  edited,

  /// A saved recording was deleted.
  deleted,
}

class PracticeSessionScreen extends StatefulWidget {
  const PracticeSessionScreen({
    super.key,
    required this.controller,
    required this.practicePreferences,
    required this.defaultText,
    this.passages,
    this.preferences = const VoicePreferences(),
    this.onPreferencesChanged,
    this.replayFactory,
  });
  final PracticeSessionController controller;
  final PracticePreferences practicePreferences;

  /// The Rainbow Passage's text.
  final String defaultText;

  /// The built-in passages; without them only the Rainbow Passage
  /// ([defaultText]) is offered.
  final PassageLibrary? passages;
  final VoicePreferences preferences;

  /// Saves preference changes made here (the resonance meter note).
  final Future<void> Function(VoicePreferences)? onPreferencesChanged;
  final SessionReplayController Function(String, PracticeSession)?
  replayFactory;
  @override
  State<PracticeSessionScreen> createState() => _PracticeSessionScreenState();
}

class _PracticeSessionScreenState extends State<PracticeSessionScreen>
    with WidgetsBindingObserver {
  SessionDisplay mode = SessionDisplay.all;
  final readingScroll = ScrollController();
  double readingOffset = 0;
  String? preferenceError;
  SessionReplayController? replay;
  bool exiting = false, leaving = false;
  final resultsKey = GlobalKey<SessionResultsViewState>();

  /// Preferences as changed here, so an answer to the resonance note
  /// applies at once.
  late VoicePreferences preferences = widget.preferences;

  late final PassageLibrary library =
      widget.passages ?? PassageLibrary.only(widget.defaultText);

  /// The passage on screen. Chosen once when the screen opens (so a daily
  /// passage doesn't change at midnight) and again only when you pick
  /// another one before recording.
  late ChosenPassage passage = _resolve();

  ChosenPassage _resolve() => resolvePassage(
    widget.practicePreferences.passage,
    widget.practicePreferences.own,
    library,
    DateTime.now(),
  );

  /// Answers the first-time resonance note, when this screen can save it.
  ValueChanged<bool>? get resonanceChoice =>
      widget.onPreferencesChanged == null ? null : chooseResonanceMeter;

  void chooseResonanceMeter(bool keep) {
    setState(() => preferences = preferences.withResonanceMeter(keep));
    unawaited(
      widget.onPreferencesChanged!(preferences).catchError((Object _) {}),
    );
    if (!keep) showResonanceHidden(context);
  }

  bool _awake = false, _goalShown = false;
  PracticeState? _shownState;
  bool? _shownBusy, _shownSaved;
  String? _shownError;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(changed);
    widget.controller.categories = widget.practicePreferences.categories;
    _syncAudioConsent();
    mode = widget.practicePreferences.liveDisplay;
    readingScroll.addListener(() => readingOffset = readingScroll.offset);
    changed();
  }

  @override
  void didUpdateWidget(covariant PracticeSessionScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(changed);
      replay?.dispose();
      replay = null;
      widget.controller.addListener(changed);
      widget.controller.categories = widget.practicePreferences.categories;
    }
    _syncAudioConsent();
    changed();
  }

  void _syncAudioConsent() {
    final controller = widget.controller;
    controller.consent = widget.preferences.hasAudioConsent;
    if (!controller.consent &&
        [
          PracticeState.starting,
          PracticeState.recording,
          PracticeState.paused,
        ].contains(controller.state)) {
      unawaited(
        controller.stop(
          interruption:
              'Local audio permission was withdrawn; microphone stopped.',
        ),
      );
    }
  }

  /// Grey, so it isn't read as part of the passage; the setup prompt keeps
  /// the normal colour because it asks for an action.
  Widget _recordingNotice() => widget.preferences.hasAudioConsent
      ? Text(
          'Recorded on this device. Keep it with Save Session, or choose Discard when you finish.',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        )
      : const Text('Complete the one-time audio setup before recording.');

  /// Keeps the display on while a recording is open, including while it's
  /// paused (the microphone itself also holds it while capturing).
  void _syncWakelock() {
    final want = [
      PracticeState.starting,
      PracticeState.recording,
      PracticeState.paused,
    ].contains(widget.controller.state);
    if (want == _awake) return;
    _awake = want;
    want ? ScreenAwake.hold(this) : ScreenAwake.release(this);
  }

  void _checkGoal() {
    final c = widget.controller;
    final goalUs = widget.practicePreferences.goalMinutes * 60000000;
    if (goalUs <= 0 || _goalShown) return;
    if (c.state == PracticeState.recording && c.durationUs >= goalUs) {
      _goalShown = true;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'You reached your ${widget.practicePreferences.goalMinutes}-minute goal. Keep going or stop when ready.',
            ),
          ),
        );
      }
    }
  }

  void changed() {
    final c = widget.controller;
    _syncWakelock();
    _syncResultsOrientation();
    _checkGoal();
    _noteReading();
    if (c.state == PracticeState.results &&
        (replay == null ||
            replay!.path !=
                c.repository.directory(c.session!.id, saved: c.saved).path)) {
      final previous = replay;
      if (previous != null) {
        previous.dispose();
      }
      replay = (widget.replayFactory ?? SessionReplayController.new)(
        c.repository.directory(c.session!.id, saved: c.saved).path,
        c.session!,
      );
      replay!.positionUs = previous?.positionUs ?? 0;
      unawaited(replay!.initialize());
    }
    final refresh =
        c.state != _shownState ||
        c.busy != _shownBusy ||
        c.saved != _shownSaved ||
        c.error != _shownError ||
        c.state == PracticeState.finalizing;
    _shownState = c.state;
    _shownBusy = c.busy;
    _shownSaved = c.saved;
    _shownError = c.error;
    if (mounted && refresh) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      if (widget.controller.state == PracticeState.recording ||
          widget.controller.state == PracticeState.starting) {
        unawaited(
          widget.controller.stop(
            interruption:
                'Application left the foreground; microphone stopped.',
          ),
        );
      }
      unawaited(replay?.pause() ?? Future.value());
    }
  }

  Future<bool> confirm(String label) => confirmAction(
    context,
    title: label,
    message: widget.controller.session?.imported == true
        ? 'This removes the imported copy and its analysis from this app. Your original file is not affected.'
        : 'This removes the recording and its acoustic data from this app. This cannot be undone.',
    confirm: 'Delete recording',
    destructive: true,
  );
  Future<void> discard() async {
    if (!await confirm(
          widget.controller.saved
              ? 'Delete saved session?'
              : 'Discard recording?',
        ) ||
        !mounted) {
      return;
    }
    await _discardNow();
  }

  Future<void> _discardNow() async {
    final wasSaved = widget.controller.saved;
    await replay?.close();
    await widget.controller.discard();
    if (mounted && widget.controller.state == PracticeState.closed) {
      _exit(wasSaved ? PracticeExit.deleted : null);
    }
  }

  void _exit([PracticeExit? result]) {
    // Closing the player happens in the background (and again on dispose),
    // so a slow native player never holds the screen open.
    unawaited(replay?.close() ?? Future.value());
    setState(() => exiting = true);
    Navigator.pop(context, result);
  }

  /// Saves (or saves the edits) and goes back; the opener shows History.
  Future<void> saveAndExit() async {
    final results = resultsKey.currentState;
    if (results == null) return;
    final wasSaved = widget.controller.saved;
    if (await results.saveNow() && mounted) {
      _exit(wasSaved ? PracticeExit.edited : PracticeExit.saved);
    }
  }

  /// Back from review: offers to save a new recording or unsaved edits
  /// instead of only offering to delete. Null means stay.
  Future<String?> _askBeforeLeaving() {
    final saved = widget.controller.saved;
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(saved ? 'Save your changes?' : 'Save this recording?'),
        content: Text(
          saved
              ? 'You changed the name or notes of this session.'
              : 'Save it to your History to listen back and track progress later. Discarding deletes it from this app.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Keep reviewing'),
          ),
          TextButton(
            style: saved ? null : destructiveButtonStyle(context),
            onPressed: () => Navigator.pop(context, 'discard'),
            child: Text(saved ? 'Discard changes' : 'Discard'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'save'),
            child: Text(saved ? 'Edit & Save' : 'Save'),
          ),
        ],
      ),
    );
  }

  Future<void> leave() async {
    final c = widget.controller;
    if (leaving || (c.busy && c.state != PracticeState.starting)) return;
    leaving = true;
    try {
      if (c.state == PracticeState.recording ||
          c.state == PracticeState.paused ||
          c.state == PracticeState.starting) {
        final review = await confirmAction(
          context,
          title: c.state == PracticeState.paused
              ? 'Recording paused'
              : 'Recording in progress',
          message:
              'Stay here to keep practising, or stop and review your recording. Nothing is discarded.',
          confirm: 'Stop and Review',
          cancel: 'Continue practice',
        );
        if (review && mounted) await c.stop();
        return;
      }
      final reviewing =
          c.state == PracticeState.results && resultsKey.currentState != null;
      if (reviewing && (!c.saved || resultsKey.currentState!.edited)) {
        final choice = await _askBeforeLeaving();
        if (!mounted) return;
        if (choice == 'save') {
          await saveAndExit();
        } else if (choice == 'discard') {
          c.saved ? _exit() : await _discardNow();
        }
        return;
      }
      if (c.session != null && !c.saved) {
        await discard();
        return;
      }
      if (mounted) _exit();
    } finally {
      leaving = false;
    }
  }

  /// Save in the app bar, so it is never a long scroll away. Narrow or
  /// large-text layouts get the icon alone; the labelled button stays at the
  /// end of the review.
  Widget _saveAction(BuildContext context, PracticeSessionController c) {
    final label = saveLabel(c);
    final icon = Icon(c.saved ? Icons.edit_outlined : Icons.check_rounded);
    final onPressed = c.busy ? null : saveAndExit;
    final roomy =
        MediaQuery.sizeOf(context).width >= 480 &&
        MediaQuery.textScalerOf(context).scale(1) <= 1.3;
    if (!roomy) {
      return IconButton(tooltip: label, onPressed: onPressed, icon: icon);
    }
    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: FilledButton.tonalIcon(
        onPressed: onPressed,
        icon: icon,
        label: Text(label),
      ),
    );
  }

  /// Whether the reading passage is on screen.
  bool get _passage =>
      mode == SessionDisplay.reading ||
      (mode == SessionDisplay.split &&
          widget.practicePreferences.splitShows(SplitPane.reading));

  /// The passage on screen, as the session's setup records it.
  void _noteReading() {
    if (!_passage) return;
    widget.controller.noteReading(
      SessionSetup.passageOf(passage.id, passage.text),
    );
  }

  /// Switches the view; [split] also picks the split view's panes.
  void changeMode(SessionDisplay value, {SplitPair? split}) {
    setState(() {
      mode = value;
      widget.practicePreferences.liveDisplay = value;
      if (split != null) widget.practicePreferences.splitPanes = split;
    });
    _noteReading();
    unawaited(persist());
    _restoreReading();
  }

  /// Each split pane takes the other's place, keeping its size.
  void _swapPanes() {
    final p = widget.practicePreferences;
    setState(() {
      p.splitPanes = (p.splitPanes.$2, p.splitPanes.$1);
      p.splitRatio = 1 - p.splitRatio;
    });
    unawaited(persist());
    _restoreReading();
  }

  /// A passage put back on screen opens where it was left.
  void _restoreReading() {
    if (_passage) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && readingScroll.hasClients) {
          readingScroll.jumpTo(
            readingOffset.clamp(0, readingScroll.position.maxScrollExtent),
          );
        }
      });
    }
  }

  Future<void> persist() async {
    try {
      await widget.practicePreferences.save();
      if (mounted) setState(() => preferenceError = null);
    } catch (_) {
      if (mounted) {
        setState(
          () => preferenceError =
              'Reading/layout changes work now but could not be saved.',
        );
      }
    }
  }

  /// Set once the rotate button has chosen an orientation.
  bool _orientationHeld = false;

  /// Whether the split view's panes are stacked (portrait) rather than side
  /// by side; the passage sits at the bottom of a stacked split.
  bool _splitStacked = true;

  /// Whether the split view shows its saved panes bottom first: stacked, a
  /// passage goes under the other view unless the panes were flipped. Side
  /// by side, the saved order holds (the passage on the left).
  bool _passageBelow(PracticePreferences p) =>
      (mode == SessionDisplay.split
          ? _splitStacked
          // Not shown yet: judged from the window, as the split will be.
          : !SplitPanes.sideBySide(MediaQuery.sizeOf(context))) &&
      p.splitShows(SplitPane.reading);

  /// The split view's panes as they appear, top (or left) first.
  SplitPair _shownSplit(PracticePreferences p) =>
      _passageBelow(p) ? (p.splitPanes.$2, p.splitPanes.$1) : p.splitPanes;

  /// Set while finished results hold a phone upright.
  bool _resultsUpright = false;

  static bool _isPhone(BuildContext context) =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS) &&
      (MediaQuery.maybeSizeOf(context)?.shortestSide ?? 600) < 600;

  /// The results are laid out for a phone held upright, so when a session
  /// ends on a phone that was turned sideways (by hand or with the rotate
  /// button) the screen turns back to portrait and stays there until a new
  /// recording starts or the screen is left.
  void _syncResultsOrientation() {
    bool ended() => switch (widget.controller.state) {
      PracticeState.finalizing || PracticeState.results => true,
      _ => false,
    };
    if (ended() == _resultsUpright) return;
    // After the frame: the screen size can't be read while the screen is
    // still being set up (a session can open on its results).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final now = ended();
      if (!mounted || now == _resultsUpright || !_isPhone(context)) return;
      _resultsUpright = now;
      _orientationHeld = now;
      unawaited(
        SystemChrome.setPreferredOrientations(
          now ? const [DeviceOrientation.portraitUp] : const [],
        ),
      );
    });
  }

  /// Phones only: turns the screen to landscape and back. The choice holds
  /// while this screen is open; leaving it gives rotation back to the phone.
  Widget? _rotateButton(BuildContext context) {
    final c = widget.controller;
    if (!_isPhone(context) ||
        c.state == PracticeState.finalizing ||
        (c.state == PracticeState.results && replay != null)) {
      return null;
    }
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    return IconButton(
      tooltip: landscape ? 'Turn to portrait' : 'Turn to landscape',
      icon: Icon(
        landscape
            ? Icons.stay_current_portrait_rounded
            : Icons.stay_current_landscape_rounded,
      ),
      onPressed: () {
        _orientationHeld = true;
        unawaited(
          SystemChrome.setPreferredOrientations(
            landscape
                ? const [DeviceOrientation.portraitUp]
                : const [
                    DeviceOrientation.landscapeLeft,
                    DeviceOrientation.landscapeRight,
                  ],
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    if (_orientationHeld) {
      unawaited(SystemChrome.setPreferredOrientations(const []));
    }
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.removeListener(changed);
    ScreenAwake.release(this);
    replay?.dispose();
    readingScroll.dispose();
    super.dispose();
  }

  /// The split view puts its menu (and text size) in the top bar, so the
  /// panes start right under it.
  bool _toolsOnTop() {
    final c = widget.controller;
    return mode == SessionDisplay.split &&
        c.state != PracticeState.finalizing &&
        !(c.state == PracticeState.results && replay != null);
  }

  /// On a phone on its side the recording controls join them, so the panes
  /// also reach the bottom. Portrait phones, tablets and desktop windows
  /// (tall enough) keep the bottom bar.
  bool _controlsOnTop(BuildContext context) =>
      _toolsOnTop() &&
      MediaQuery.orientationOf(context) == Orientation.landscape &&
      MediaQuery.sizeOf(context).height < 500;

  /// The top bar of the split view. Text grows to at most 1.3× in it, so
  /// everything stays on one 56 px row.
  PreferredSizeWidget _topBar(
    PracticeSessionController c,
    PracticePreferences p,
    Widget leading, {
    required bool controls,
  }) {
    final rotate = _rotateButton(context);
    // The controls are laid out first; the menu keeps at least 120 px (and
    // each button its 48) whatever the text size, and the Start or Stop
    // label shortens if the rest can't fit.
    final media = MediaQuery.of(context);
    final controlsRoom =
        media.size.width -
        media.padding.horizontal -
        48 - // back
        4 - // title spacing
        120 - // the menu at its narrowest
        (_passage ? 48 : 0) -
        (rotate == null ? 0 : 48) -
        12 - // end
        8;
    return AppBar(
      leading: leading,
      leadingWidth: 48,
      titleSpacing: 4,
      title: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: Row(
          children: [
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 280),
                child: _displayMenu(p, width: null),
              ),
            ),
            if (_passage)
              IconButton(
                tooltip: 'Reading text options',
                icon: const Icon(Icons.text_fields_rounded),
                onPressed: _readingOptions,
              ),
            ?rotate,
          ],
        ),
      ),
      actions: [
        if (controls) ...[
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: math.max(0, controlsRoom)),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: PracticeRecordingControls(
                controller: c,
                categories: p.categories,
                goalUs: p.goalMinutes * 60000000,
                compact: true,
              ),
            ),
          ),
          const SizedBox(width: 12),
        ] else
          const SizedBox(width: 8),
      ],
      // The input level runs along the bar's lower edge.
      bottom: controls
          ? PreferredSize(
              preferredSize: const Size.fromHeight(2),
              child: PracticeLevelMeter(
                controller: c,
                categories: p.categories,
                height: 2,
              ),
            )
          : null,
    );
  }

  /// The view menu; it offers every pair for the split view.
  Widget _displayMenu(PracticePreferences p, {double? width = 220}) =>
      DisplaySelector(
        mode: mode,
        onChanged: changeMode,
        width: width,
        split: _shownSplit(p),
        onSplitChanged: (pair) => changeMode(SessionDisplay.split, split: pair),
      );

  @override
  Widget build(BuildContext context) {
    final c = widget.controller, p = widget.practicePreferences;
    final toolsOnTop = _toolsOnTop();
    final onTop = _controlsOnTop(context);
    final rotate = _rotateButton(context);
    final back = IconButton(
      tooltip: 'Leave practice session',
      onPressed: c.busy && c.state != PracticeState.starting ? null : leave,
      icon: const Icon(Icons.arrow_back),
    );
    return PopScope(
      canPop: exiting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(leave());
      },
      child: Scaffold(
        appBar: toolsOnTop
            ? _topBar(c, p, back, controls: onTop)
            : AppBar(
                leading: back,
                title: Text(
                  c.state == PracticeState.results
                      ? 'Recording review'
                      : 'Practice session',
                ),
                actions: [
                  if (c.state == PracticeState.results && replay != null)
                    _saveAction(context, c),
                  ?rotate,
                ],
              ),
        body: SafeArea(
          child: c.state == PracticeState.results && replay != null
              ? SessionResultsView(
                  key: resultsKey,
                  controller: c,
                  replay: replay!,
                  preferences: preferences,
                  practicePreferences: p,
                  onDiscard: discard,
                  onResonanceChoice: resonanceChoice,
                  onSaved: (wasSaved) => _exit(
                    wasSaved ? PracticeExit.edited : PracticeExit.saved,
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (c.state != PracticeState.finalizing && !toolsOnTop)
                      _viewToolbar(),
                    Expanded(
                      child: c.state == PracticeState.finalizing
                          ? Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CircularProgressIndicator(
                                    value: c.progress > 0 ? c.progress : null,
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    'Analyzing recorded audio locally • ${(c.progress * 100).round()}%',
                                  ),
                                  TextButton(
                                    onPressed: c.cancelAnalysis,
                                    child: const Text(
                                      'Cancel analysis; keep draft',
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : switch (mode) {
                              SessionDisplay.reading => _reader(),
                              SessionDisplay.split => _split(c, p),
                              _ => _graphsView(c, p),
                            },
                    ),
                    if (preferenceError != null) Text(preferenceError!),
                    if (c.state != PracticeState.finalizing && !onTop)
                      AdaptiveControlDock(
                        child: PracticeRecordingControls(
                          controller: c,
                          categories: p.categories,
                          goalUs: p.goalMinutes * 60000000,
                        ),
                      ),
                  ],
                ),
        ),
      ),
    );
  }

  /// Recording view: pitch fills the area; other graphs follow below.
  Widget _graphsView(PracticeSessionController c, PracticePreferences p) {
    final mask = graphMask(mode, p.liveMask);
    final theme = Theme.of(context);
    final intro = <Widget>[
      if (c.state == PracticeState.ready) ...[
        Text('Practise, then listen back', style: theme.textTheme.titleLarge),
        const SizedBox(height: 2),
        _recordingNotice(),
        const SizedBox(height: 8),
      ],
      if (mode == SessionDisplay.custom) ...[
        GraphToggles(
          mask: p.liveMask,
          onChanged: (v) {
            setState(() => p.liveMask = v);
            unawaited(persist());
          },
        ),
        const SizedBox(height: 8),
      ],
    ];
    final failure = _failure(c);
    final categories = c.session?.categories ?? p.categories;
    if (mask & 1 == 0) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...intro,
            SessionGraphs(
              source: c.live,
              categories: categories,
              mask: mask,
              preferences: preferences,
              onResonanceChoice: resonanceChoice,
            ),
            ...failure,
          ],
        ),
      );
    }
    final rest = mask & ~1;
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: box.maxHeight.isFinite && box.maxHeight > 320
                  ? box.maxHeight
                  : 320,
              child: Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (intro.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: intro,
                        ),
                      ),
                    Expanded(
                      child: PitchFullView(
                        source: c.live,
                        categories: categories,
                        preferences: preferences,
                      ),
                    ),
                    if (rest != 0)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Center(
                          child: Text(
                            'Scroll for more graphs',
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      ),
                    if (failure.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: failure,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (rest != 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: SessionGraphs(
                  source: c.live,
                  categories: categories,
                  mask: rest,
                  preferences: preferences,
                  onResonanceChoice: resonanceChoice,
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// What went wrong and how to retry, under the graphs or above the passage.
  List<Widget> _failure(PracticeSessionController c) {
    final theme = Theme.of(context);
    return <Widget>[
      if (c.state == PracticeState.error) ...[
        const SizedBox(height: 8),
        Text(
          'Recording or analysis unavailable. Your existing draft is kept. Check microphone permission and available storage, then retry or discard.',
          style: TextStyle(color: theme.colorScheme.error),
        ),
        if (c.error case final detail? when detail.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: SelectableText(
              'Details: $detail',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        if (c.session?.frames != null && c.session!.frames > 0)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              onPressed: c.busy ? null : c.retryAnalysis,
              child: const Text('Retry recorded-audio analysis'),
            ),
          ),
      ],
    ];
  }

  /// Split screen: two views share the screen, stacked in portrait and side
  /// by side in wide windows. The handle between them resizes, and opens to
  /// flip them; the passage scrolls on its own. Stacked, a passage starts at
  /// the bottom.
  Widget _split(PracticeSessionController c, PracticePreferences p) =>
      LayoutBuilder(
        builder: (context, box) {
          final stacked = !SplitPanes.sideBySide(box.biggest);
          if (stacked != _splitStacked) {
            // The view menu names the panes in their on-screen order.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || stacked == _splitStacked) return;
              setState(() => _splitStacked = stacked);
              _restoreReading();
            });
          }
          final below = stacked && p.splitShows(SplitPane.reading);
          final (first, second) = below
              ? (p.splitPanes.$2, p.splitPanes.$1)
              : p.splitPanes;
          return SplitPanes(
            key: const ValueKey('practice-split'),
            ratio: below ? 1 - p.splitRatio : p.splitRatio,
            semanticLabel:
                'Resize ${first.label.toLowerCase()} and '
                '${second.label.toLowerCase()}',
            onRatioChanged: (value) {
              p.splitRatio = below ? 1 - value : value;
              unawaited(persist());
            },
            onSwap: _swapPanes,
            first: _pane(first, c, p),
            second: _pane(second, c, p),
          );
        },
      );

  Widget _pane(
    SplitPane pane,
    PracticeSessionController c,
    PracticePreferences p,
  ) => switch (pane) {
    SplitPane.reading => _reader(compact: true),
    // The divider already spaces a graph's readout from the other pane.
    SplitPane.pitch => Padding(
      padding: const EdgeInsets.only(top: 2),
      child: PitchFullView(
        source: c.live,
        categories: c.session?.categories ?? p.categories,
        preferences: preferences,
        compact: true,
      ),
    ),
    SplitPane.resonance => Padding(
      padding: const EdgeInsets.only(top: 2),
      child: ResonanceFullView(source: c.live, preferences: preferences),
    ),
    SplitPane.spectrogram => Padding(
      padding: const EdgeInsets.only(top: 2),
      child: SpectrogramFullView(source: c.live, preferences: preferences),
    ),
  };

  Widget _viewToolbar() {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: _displayMenu(widget.practicePreferences),
              ),
            ),
            if (_passage) ...[
              IconButton(
                tooltip: 'Reading text options',
                icon: const Icon(Icons.text_fields_rounded),
                onPressed: _readingOptions,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _readingOptions() async {
    final p = widget.practicePreferences;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: StatefulBuilder(
            builder: (context, updateSheet) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Reading options',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                // One text per recording: the passage is fixed once it starts.
                LabSelect<String>(
                  label: 'Passage',
                  value:
                      passageChoices(
                        p.own,
                        library,
                      ).any((o) => o.$1 == p.passage)
                      ? p.passage
                      : passage.id,
                  options: passageChoices(p.own, library),
                  onChanged: widget.controller.state != PracticeState.ready
                      ? null
                      : (v) {
                          setState(() {
                            p.passage = v;
                            passage = _resolve();
                          });
                          updateSheet(() {});
                          unawaited(persist());
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted && readingScroll.hasClients) {
                              readingScroll.jumpTo(0);
                            }
                          });
                        },
                ),
                if (widget.controller.state != PracticeState.ready) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Change the passage before you start recording.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                const SizedBox(height: 16),
                LabSelect<double>(
                  label: 'Text size',
                  value: p.fontSize,
                  options: const [
                    (18.0, 'Small'),
                    (22.0, 'Medium'),
                    (28.0, 'Large'),
                    (34.0, 'Extra large'),
                  ],
                  onChanged: (v) {
                    setState(() => p.fontSize = v);
                    updateSheet(() {});
                    unawaited(persist());
                  },
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text('Line spacing'),
                    IconButton.outlined(
                      tooltip: 'Decrease line spacing',
                      onPressed: p.lineHeight <= 1.2
                          ? null
                          : () {
                              setState(
                                () => p.lineHeight = (p.lineHeight - .1).clamp(
                                  1.2,
                                  2,
                                ),
                              );
                              updateSheet(() {});
                              unawaited(persist());
                            },
                      icon: const Icon(Icons.compress_rounded),
                    ),
                    IconButton.outlined(
                      tooltip: 'Increase line spacing',
                      onPressed: p.lineHeight >= 2
                          ? null
                          : () {
                              setState(
                                () => p.lineHeight = (p.lineHeight + .1).clamp(
                                  1.2,
                                  2,
                                ),
                              );
                              updateSheet(() {});
                              unawaited(persist());
                            },
                      icon: const Icon(Icons.expand_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Done'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The passage. [compact] trims the margins for the split view, where
  /// every line counts.
  Widget _reader({bool compact = false}) {
    final p = widget.practicePreferences;
    final failure = _failure(widget.controller);
    return Column(
      children: [
        Expanded(
          child: Scrollbar(
            controller: readingScroll,
            child: SingleChildScrollView(
              key: const PageStorageKey('practice-reader'),
              controller: readingScroll,
              padding: compact
                  ? const EdgeInsets.fromLTRB(16, 12, 16, 16)
                  : const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.controller.state == PracticeState.ready) ...[
                        _recordingNotice(),
                        SizedBox(height: compact ? 12 : 16),
                      ],
                      if (failure.isNotEmpty) ...[
                        ...failure,
                        const SizedBox(height: 16),
                      ],
                      Text(
                        passage.text,
                        style: TextStyle(
                          fontSize: p.fontSize,
                          height: p.lineHeight,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
