import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/analysis_widgets.dart';
import '../../app/design_tokens.dart';
import '../../core/models/voice_preferences.dart';
import '../guided_vowels/guided_vowel_panel.dart';
import '../live_analysis/analysis_charts.dart';
import '../live_analysis/formant_history_chart.dart';
import '../live_analysis/live_analysis_controller.dart';
import '../live_analysis/live_scroll_clock.dart' show ChartStyle;
import '../live_analysis/microphone_control.dart';
import '../live_analysis/resonance_meter.dart';
import '../live_analysis/resonance_notice.dart';
import '../melody/melody_exercises.dart';
import '../melody/melody_panel.dart';
import '../melody/melody_player.dart';
import '../pitch_match/pitch_match_panel.dart';
import '../pitch_match/tone_player.dart';
import '../practice_sessions/practice_log.dart';
import '../practice_sessions/session_models.dart' show PitchDistribution;
import 'daily_routine.dart';
import 'routine_settings_screen.dart';

/// How the routine ended: closed early, finished, or on to record the
/// reading.
enum RoutineExit { closed, finished, read }

/// The guided daily routine, one timed step at a time. The microphone is
/// only on when you press Start; each step's timer runs while it listens.
class DailyRoutineScreen extends StatefulWidget {
  const DailyRoutineScreen({
    super.key,
    required this.controller,
    required this.preferences,
    this.onPreferencesChanged,
    this.practiceLog,
    this.routineLog,
    this.now,
    this.settings = const RoutineSettings(),
    this.settingsStore,
    this.tonePlayer,
    this.melodyPlayer,
  });
  final LiveAnalysisController controller;

  /// Length and steps; changed here with Adjust routine.
  final RoutineSettings settings;
  final RoutineSettingsStore? settingsStore;

  /// For tests; the pitch-match step plays tones with it.
  final TonePlayer? tonePlayer;

  /// For tests; the glides step plays its line with it.
  final MelodyPlayer? melodyPlayer;
  final VoicePreferences preferences;
  final Future<void> Function(VoicePreferences)? onPreferencesChanged;
  final PracticeLog? practiceLog;
  final RoutineLog? routineLog;
  final DateTime Function()? now;

  /// Practice shorter than this isn't logged.
  static const minimumLogged = Duration(seconds: 30);

  @override
  State<DailyRoutineScreen> createState() => _DailyRoutineScreenState();
}

class _DailyRoutineScreenState extends State<DailyRoutineScreen>
    with WidgetsBindingObserver {
  late final RangeValues? range =
      VoicePreferences.validRange(
        widget.preferences.lower,
        widget.preferences.upper,
      )
      ? RangeValues(widget.preferences.lower!, widget.preferences.upper!)
      : null;
  late RoutineSettings settings = widget.settings;
  late List<RoutineStep> steps = _steps();

  /// Time spent on each step, kept if the routine is adjusted midway.
  final elapsed = <RoutinePart, Duration>{};
  late VoicePreferences preferences = widget.preferences;
  late final DateTime started = _now();
  int index = 0;
  Duration practised = Duration.zero;
  Timer? _ticker;
  bool _logged = false;

  /// Voiced and in-range time in the current step, from live frames.
  Duration voiced = Duration.zero, inRange = Duration.zero;
  int? _lastFrameUs;

  LiveAnalysisController get controller => widget.controller;
  DateTime _now() => (widget.now ?? DateTime.now)();
  RoutineStep get step => steps[index];
  bool get last => index == steps.length - 1;
  Duration get stepElapsed => elapsed[step.part] ?? Duration.zero;

  List<RoutineStep> _steps() =>
      DailyRoutine.steps(widget.preferences.goal, range, settings: settings);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    controller.addListener(_frame);
    _ticker = Timer.periodic(const Duration(milliseconds: 250), _tick);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    controller.removeListener(_frame);
    _ticker?.cancel();
    unawaited(controller.stop());
    _log();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(controller.stop());
  }

  void _tick(Timer _) {
    if (!controller.active || step.view == RoutineView.reading) return;
    const dt = Duration(milliseconds: 250);
    setState(() {
      elapsed[step.part] = stepElapsed + dt;
      practised += dt;
    });
  }

  /// Counts each new frame once for the in-range share.
  void _frame() {
    final f = controller.current;
    if (f == null || f.timestampUs == _lastFrameUs) return;
    _lastFrameUs = f.timestampUs;
    if (step.view != RoutineView.target || !controller.active) return;
    final hz = PitchDistribution.clearPitch(f);
    if (hz == null) return;
    final hop = Duration(microseconds: f.hopSize * 1000000 ~/ f.analysisRate);
    voiced += hop;
    final r = range;
    if (r != null && hz >= r.start && hz <= r.end) inRange += hop;
  }

  /// Logs the practice once (streak and weekly minutes), if long enough.
  void _log() {
    if (_logged || practised < DailyRoutineScreen.minimumLogged) return;
    _logged = true;
    unawaited(
      (widget.practiceLog ?? PracticeLog())
          .record(
            'routine-${started.microsecondsSinceEpoch}',
            started,
            practised.inMicroseconds,
          )
          .catchError((Object _) {}),
    );
  }

  void go(int next) {
    setState(() {
      index = next.clamp(0, steps.length - 1);
      voiced = inRange = Duration.zero;
    });
    if (step.view == RoutineView.reading) unawaited(controller.stop());
  }

  Future<void> finish(RoutineExit exit) async {
    await controller.stop();
    _log();
    await (widget.routineLog ?? RoutineLog()).markDone(_now());
    if (mounted) Navigator.of(context).pop(exit);
  }

  /// Opens Adjust routine; the current step stays if it's still on. The
  /// microphone (and so the step's timer) stops while you adjust.
  Future<void> adjust() async {
    await controller.stop();
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RoutineSettingsScreen(
          initial: settings,
          store: widget.settingsStore,
          onChanged: (value) {
            if (!mounted) return;
            final current = step.part;
            setState(() {
              settings = value;
              steps = _steps();
              final same = steps.indexWhere((s) => s.part == current);
              index = same >= 0 ? same : index.clamp(0, steps.length - 1);
              if (same < 0) voiced = inRange = Duration.zero;
            });
          },
        ),
      ),
    );
  }

  void chooseResonanceMeter(bool keep) {
    setState(() => preferences = preferences.withResonanceMeter(keep));
    unawaited(widget.onPreferencesChanged?.call(preferences));
    if (!keep) showResonanceHidden(context);
  }

  /// Skip to next, Next step once the step's time is done, or Finish on
  /// the last step. The reading step has its own buttons.
  Widget? _forward(BuildContext context, bool done) {
    if (step.view == RoutineView.reading) return null;
    // Narrow phones and large text get the short words, so the title keeps
    // its room beside Close and Adjust.
    final short =
        MediaQuery.sizeOf(context).width /
            MediaQuery.textScalerOf(context).scale(1) <
        380;
    final label = last
        ? 'Finish'
        : done
        ? (short ? 'Next' : 'Next step')
        : (short ? 'Skip' : 'Skip to next');
    void onPressed() =>
        last ? unawaited(finish(RoutineExit.finished)) : go(index + 1);
    const padding = EdgeInsets.symmetric(horizontal: LabSpace.md + 2);
    if (!done) {
      return OutlinedButton(
        style: OutlinedButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: padding,
        ),
        onPressed: onPressed,
        child: Text(label),
      );
    }
    return FilledButton.icon(
      style: FilledButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: padding,
      ),
      onPressed: onPressed,
      icon: Icon(last ? Icons.check_rounded : Icons.arrow_forward_rounded),
      label: Text(label),
    );
  }

  static String clock(Duration d) {
    final s = d.inSeconds.clamp(0, 5999);
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final total = Duration(seconds: step.seconds);
    final done = stepElapsed >= total;
    final reading = step.view == RoutineView.reading;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Daily routine'),
        leading: IconButton(
          tooltip: 'Close routine',
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).pop(RoutineExit.closed),
        ),
        actions: [
          IconButton(
            tooltip: 'Adjust routine',
            icon: const Icon(Icons.tune_rounded),
            onPressed: adjust,
          ),
          ?_forward(context, done),
          const SizedBox(width: LabSpace.md),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding:
              LabSpace.page +
              EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 880),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      // Always there (disabled on the first step), so the
                      // bar doesn't shift; nudged to line up with Close.
                      Transform.translate(
                        offset: const Offset(-LabSpace.sm, 0),
                        child: IconButton(
                          tooltip: 'Previous step',
                          visualDensity: VisualDensity.compact,
                          onPressed: index > 0 ? () => go(index - 1) : null,
                          icon: const Icon(Icons.arrow_back_rounded),
                        ),
                      ),
                      Expanded(
                        child: Semantics(
                          label: 'Step ${index + 1} of ${steps.length}',
                          child: ExcludeSemantics(
                            child: Row(
                              children: [
                                for (var i = 0; i < steps.length; i++)
                                  Expanded(
                                    child: Container(
                                      height: 4,
                                      margin: const EdgeInsets.symmetric(
                                        horizontal: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: i <= index
                                            ? scheme.primary
                                            : scheme.surfaceContainerHighest,
                                        borderRadius: BorderRadius.circular(2),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  // The 40 px back button already spaces the bar from the text.
                  const SizedBox(height: LabSpace.xs),
                  Text(
                    'Step ${index + 1} of ${steps.length} · about ${routineDuration(step.seconds)}',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: LabSpace.xs),
                  Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            step.title,
                            style: theme.textTheme.headlineMedium,
                          ),
                        ),
                      ),
                      if (!reading)
                        Semantics(
                          label: done
                              ? 'Step time done'
                              : '${clock(total - stepElapsed)} left',
                          excludeSemantics: true,
                          child: _StepClock(
                            fraction:
                                stepElapsed.inMilliseconds /
                                total.inMilliseconds,
                            text: done ? 'Done' : clock(total - stepElapsed),
                            done: done,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: LabSpace.md),
                  for (var i = 0; i < step.steps.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: LabSpace.sm),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 24,
                            child: Text(
                              '${i + 1}.',
                              style: theme.textTheme.bodyLarge!.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              step.steps[i],
                              style: theme.textTheme.bodyLarge,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (index == 0) ...[
                    const SizedBox(height: LabSpace.xs),
                    const InfoNote(
                      text:
                          'Stop and rest if anything hurts or your voice feels tired. A little every day works better than a lot at once.',
                    ),
                  ],
                  const SizedBox(height: LabSpace.md),
                  if (reading) _reading(context) else _live(context),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _live(BuildContext context) {
    final theme = Theme.of(context);
    final showMeter = preferences.showResonanceMeter;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (step.view == RoutineView.pitchMatch)
          // Its own card, with the note picker and Play tone.
          PitchMatchPanel(
            controller: controller,
            goal: range,
            tonePlayer: widget.tonePlayer,
          )
        else if (step.view == RoutineView.glides)
          // Its own card, with the slides, start note and Begin.
          MelodyPanel(
            controller: controller,
            goal: range,
            exercises: MelodyExercises.glides,
            player: widget.melodyPlayer,
          )
        else if (step.view == RoutineView.vowels)
          LabCard(
            child: ListenableBuilder(
              listenable: controller,
              builder: (context, _) =>
                  GuidedVowelPanel(frame: controller.current),
            ),
          )
        else
          LabCard(
            child: LayoutBuilder(
              builder: (context, constraints) => switch (step.view) {
                RoutineView.resonance => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (showMeter) ...[
                      if (!preferences.resonanceNoticeSeen) ...[
                        ResonanceNotice(onChoice: chooseResonanceMeter),
                        const SizedBox(height: LabSpace.md),
                      ],
                      LiveResonanceMeter(
                        source: controller,
                        goal: preferences.goal,
                      ),
                      const SizedBox(height: LabSpace.lg),
                    ],
                    FormantHistoryChart(
                      controller: controller,
                      height: ChartStyle.height(constraints.maxWidth) * .8,
                    ),
                    const SizedBox(height: LabSpace.sm),
                    Text(
                      'F1 / F2 / F3 • estimated frequency over time',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
                _ => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AnalysisChart(
                      controller: controller,
                      goal: range,
                      showPitchBands: preferences.showPitchBands,
                      gridStep: ChartStyle.compactGridStep,
                      height: ChartStyle.height(constraints.maxWidth),
                    ),
                    if (step.view == RoutineView.target) ...[
                      const SizedBox(height: LabSpace.sm),
                      // Counted by [_frame], which listens first.
                      ListenableBuilder(
                        listenable: controller,
                        builder: (context, _) => Text(
                          _targetText(),
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                    ],
                  ],
                ),
              },
            ),
          ),
        const SizedBox(height: LabSpace.md),
        MicrophoneControl(
          controller: controller,
          showPitchBands: preferences.showPitchBands,
        ),
      ],
    );
  }

  String _targetText() {
    final seconds = voiced.inMilliseconds / 1000;
    if (range == null) {
      return seconds < 1
          ? 'Your voiced time shows here as you speak.'
          : 'Voiced so far: ${seconds.toStringAsFixed(0)} s';
    }
    if (seconds < 1) return 'Your time in your range shows here as you speak.';
    final share = (inRange.inMilliseconds / voiced.inMilliseconds * 100)
        .round();
    return 'In your range: $share% of ${seconds.toStringAsFixed(0)} s of voice';
  }

  Widget _reading(BuildContext context) {
    final theme = Theme.of(context);
    final minutes = practised.inSeconds / 60;
    return LabCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(
            Icons.menu_book_outlined,
            size: 36,
            color: FeatureColors.growth(context),
          ),
          const SizedBox(height: LabSpace.md),
          Text(
            practised < DailyRoutineScreen.minimumLogged
                ? 'Last step: record your reading.'
                : 'Nice work: ${minutes < 1 ? 'under a minute' : '${minutes.round()} min'} of practice so far. Last step: record your reading.',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: LabSpace.sm),
          Text(
            'The reading opens in a practice session. When you save it, it goes to History, where you can compare it with earlier days.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: LabSpace.lg),
          Wrap(
            spacing: LabSpace.md,
            runSpacing: LabSpace.sm,
            children: [
              FilledButton.icon(
                onPressed: () => finish(RoutineExit.read),
                icon: const Icon(Icons.mic_rounded),
                label: const Text('Record the reading'),
              ),
              TextButton(
                onPressed: () => finish(RoutineExit.finished),
                child: const Text('Finish without recording'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The step's remaining time with a ring that fills as it runs.
class _StepClock extends StatelessWidget {
  const _StepClock({
    required this.fraction,
    required this.text,
    required this.done,
  });
  final double fraction;
  final String text;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox.square(
      dimension: 64,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: CircularProgressIndicator(
              value: fraction.clamp(0, 1),
              strokeWidth: 5,
              backgroundColor: scheme.surfaceContainerHighest,
            ),
          ),
          done
              ? Icon(Icons.check_rounded, color: scheme.primary)
              : Text(
                  text,
                  style: Theme.of(context).textTheme.labelLarge!.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
        ],
      ),
    );
  }
}
