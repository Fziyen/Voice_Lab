import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/adaptive_control_dock.dart';
import '../../app/analysis_widgets.dart';
import '../../app/design_tokens.dart';
import '../../app/fill_layout.dart';
import '../../app/paced_readout.dart';
import '../../app/stable_analysis_text.dart';
import '../../core/audio/record_audio_capture_service.dart';
import '../../core/models/voice_preferences.dart';
import '../../core/platform/app_updates.dart';
import '../guided_vowels/guided_vowel_panel.dart';
import '../melody/melody_panel.dart';
import '../onboarding/introduction_screen.dart';
import '../onboarding/personal_goals_screen.dart';
import '../pitch_match/pitch_match_logic.dart';
import '../pitch_match/pitch_match_panel.dart';
import '../reference_samples/reference_samples_screen.dart';
import '../settings/backup_screen.dart';
import '../settings/recording_storage_screen.dart';
import '../settings/settings_sections.dart';
import 'analysis_charts.dart';
import 'formant_history_chart.dart';
import 'intonation_readout.dart';
import 'live_analysis_controller.dart';
import 'live_scroll_clock.dart';
import 'microphone_control.dart';
import 'quiet_mic_notice.dart';
import 'resonance_meter.dart';
import 'resonance_notice.dart';

class LiveAnalysisScreen extends StatefulWidget {
  const LiveAnalysisScreen({
    super.key,
    this.controller,
    this.preferences = const VoicePreferences(onboardingComplete: true),
    this.onPreferencesChanged,
    this.embedded = false,
    this.workspaceDestination = 0,
    this.onWorkspaceSelected,
    this.onExpansionChanged,
    this.onPracticeSession,
    this.updates,
  });

  /// For Settings on Mac and Windows; null hides it.
  final AppUpdates? updates;
  final LiveAnalysisController? controller;
  final VoicePreferences preferences;
  final Future<void> Function(VoicePreferences)? onPreferencesChanged;
  final bool embedded;
  final int workspaceDestination;
  final ValueChanged<int>? onWorkspaceSelected;
  final ValueChanged<bool>? onExpansionChanged;
  final VoidCallback? onPracticeSession;
  @override
  State<LiveAnalysisScreen> createState() => _LiveAnalysisScreenState();
}

class _LiveAnalysisScreenState extends State<LiveAnalysisScreen>
    with WidgetsBindingObserver {
  late final LiveAnalysisController controller =
      widget.controller ??
      LiveAnalysisController(
        RecordAudioCaptureService(),
        inputBoost: LiveAnalysisController.liveInputBoost(),
      );
  final lower = TextEditingController(), upper = TextEditingController();
  RangeValues? goal;
  String? goalError;
  int destination = 0;
  bool showFormants = true;
  bool showSpectrogram = true;
  bool showResonanceMeter = true;
  bool resonanceNoticeSeen = false;
  bool showResonanceTrend = true;
  int gridStep = VoicePreferences.defaultGridStep;
  AppAppearance appearance = AppAppearance.system;
  bool showPitchBands = true, expandedPitch = false;
  bool expandedResonance = false, expandedSpectrogram = false;
  VoiceGoal voiceGoal = VoiceGoal.explore;
  String? preferencesError;
  int preferenceRevision = 0;
  bool _openingReferences = false;
  final _guidedVowelKey = GlobalKey();

  /// Wide, tall-enough windows (desktop, tablets): Analysis and Vowels fill
  /// the window instead of scrolling. Set on every build.
  bool dashboard = false;
  static const dashboardMaxWidth = 1480.0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    destination = widget.workspaceDestination;
    adoptPreferences(widget.preferences);
  }

  void adoptPreferences(VoicePreferences saved) {
    appearance = saved.appearance;
    showSpectrogram = saved.showSpectrogram;
    showResonanceMeter = saved.showResonanceMeter;
    resonanceNoticeSeen = saved.resonanceNoticeSeen;
    showResonanceTrend = saved.showResonanceTrend;
    gridStep = saved.pitchGridStep;
    voiceGoal = saved.goal;
    showFormants = saved.showFormants;
    showPitchBands = saved.showPitchBands;
    goal = VoicePreferences.validRange(saved.lower, saved.upper)
        ? RangeValues(saved.lower!, saved.upper!)
        : null;
    goalError = null;
    syncGoalFields();
  }

  @override
  void didUpdateWidget(covariant LiveAnalysisScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.workspaceDestination != oldWidget.workspaceDestination) {
      destination = widget.workspaceDestination;
      expandedPitch = false;
    }
    // Preferences can change elsewhere; adopt them so a later toggle can't
    // write back stale values.
    if (!identical(widget.preferences, oldWidget.preferences) &&
        widget.preferences.encode() != currentPreferences.encode()) {
      adoptPreferences(widget.preferences);
    }
  }

  /// The answer to the first-time resonance note.
  void chooseResonanceMeter(bool keep) {
    setState(() {
      showResonanceMeter = keep;
      resonanceNoticeSeen = true;
    });
    unawaited(persistPreferences());
    if (!keep) showResonanceHidden(context);
  }

  void syncGoalFields() {
    lower.text = goal?.start.toStringAsFixed(0) ?? '';
    upper.text = goal?.end.toStringAsFixed(0) ?? '';
  }

  /// [expandedPitch] means "a graph is expanded"; the other two say which
  /// one when it isn't pitch.
  void setExpanded(
    bool value, {
    bool resonance = false,
    bool spectrogram = false,
  }) {
    setState(() {
      expandedPitch = value;
      expandedResonance = value && resonance;
      expandedSpectrogram = value && spectrogram;
    });
    widget.onExpansionChanged?.call(value);
  }

  Future<void> persistPreferences() async {
    final revision = ++preferenceRevision;
    final value = currentPreferences;
    try {
      await widget.onPreferencesChanged?.call(value);
      if (mounted && revision == preferenceRevision) {
        setState(() => preferencesError = null);
      }
    } catch (_) {
      if (mounted && revision == preferenceRevision) {
        setState(
          () => preferencesError =
              'Changes work for this session, but could not be saved. Try again.',
        );
      }
    }
  }

  void chooseGoal(VoiceGoal value) {
    setState(() {
      voiceGoal = value;
      // Explore keeps the current range.
      if (value.lower != null) {
        goal = RangeValues(value.lower!, value.upper!);
      }
      goalError = null;
      syncGoalFields();
    });
    unawaited(persistPreferences());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(controller.stop());
  }

  void selectDestination(int value) {
    if (value == destination) return;
    FocusScope.of(context).unfocus();
    if (widget.embedded) {
      widget.onWorkspaceSelected?.call(value);
      return;
    }
    // Changing tools stops the microphone; navigation never restarts it.
    unawaited(controller.stop());
    setState(() => destination = value);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.controller == null) {
      controller.dispose();
    } else {
      unawaited(controller.stop());
    }
    lower.dispose();
    upper.dispose();
    super.dispose();
  }

  Widget page(List<Widget> children, String key) => SingleChildScrollView(
    key: PageStorageKey(key),
    padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1100),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [captureNotice(), ...children],
        ),
      ),
    ),
  );

  /// A microphone problem, or the offer to boost a quiet one, above the page.
  Widget captureNotice() => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final boost = controller.quietBoostOffer;
      final failed =
          controller.state == CaptureState.denied ||
          controller.state == CaptureState.error;
      if (!failed && boost == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: failed
            ? ErrorState(message: controller.message)
            : QuietMicNotice(
                boostDb: boost!,
                onChoice: (yes) => unawaited(
                  yes
                      ? controller.acceptQuietBoost()
                      : controller.declineQuietBoost(),
                ),
              ),
      );
    },
  );

  Widget columns(Widget first, Widget second) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth < 780 ||
          MediaQuery.textScalerOf(context).scale(1) > 1.5) {
        return Column(children: [first, const SizedBox(height: 14), second]);
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: first),
          const SizedBox(width: 18),
          Expanded(child: second),
        ],
      );
    },
  );

  TextSpan pitchValueSpan(String value, double size) => TextSpan(
    children: [
      TextSpan(
        text: value,
        style: TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w600,
          letterSpacing: -1,
          color: Theme.of(context).colorScheme.onSurface,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      TextSpan(
        text: ' Hz',
        style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w500,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    ],
  );

  /// Note name and position relative to the target range.
  Widget pitchContext(double? hz) {
    final colors = Theme.of(context).colorScheme;
    final g = goal;
    final note = hz == null
        ? 'A#4'
        : PitchNotes.name(PitchNotes.midi(hz).round());
    final (label, color) = g == null
        ? (null, colors.onSurfaceVariant)
        : hz == null || hz < g.start
        ? ('Below your range', colors.onSurfaceVariant)
        : hz > g.end
        ? ('Above your range', colors.onSurfaceVariant)
        : ('In your range', colors.primary);
    Widget row(String n, String? l, Color c) => Wrap(
      spacing: 8,
      runSpacing: 4,
      // Each pill reserves its widest value, so the row always wraps the same way.
      children: [
        StableBox(
          sizing: const [StatusPill(label: 'A#4')],
          child: StatusPill(label: n),
        ),
        if (l != null)
          StableBox(
            sizing: [
              for (final v in [
                'Below your range',
                'Above your range',
                'In your range',
              ])
                StatusPill(label: v, color: c),
            ],
            child: StatusPill(label: l, color: c),
          ),
      ],
    );
    final pills = StableBox(
      sizing: [
        for (final l in [
          'Below your range',
          'Above your range',
          'In your range',
        ])
          row('A#4', g == null ? null : l, color),
      ],
      child: row(note, label, color),
    );
    return hz == null
        ? ExcludeSemantics(child: Opacity(opacity: 0, child: pills))
        : pills;
  }

  /// A card's contents; on the dashboard its graph takes the spare height.
  Widget cardColumn(bool fill, List<Widget> children) => fill
      ? FillColumn(children: children)
      : Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        );

  /// [fill]: the dashboard card, whose graph takes the height it is given.
  Widget pitchCard({bool compact = false, bool fill = false}) => LabCard(
    child: cardColumn(fill, [
      PanelHeading(
        title: 'Pitch',
        icon: Icons.multiline_chart_rounded,
        accent: FeatureColors.pitch(context),
        trailing: compact
            ? null
            : IconButton(
                tooltip: 'Expand pitch graph',
                onPressed: () => setExpanded(true),
                icon: const Icon(Icons.open_in_full_rounded, size: 20),
              ),
      ),
      const SizedBox(height: 4),
      ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final frame = controller.current, f0 = frame?.f0;
          final size = compact
              ? 36.0
              : fill
              ? 56.0
              : 44.0;
          final status = StableAnalysisText(
            frame?.signalLabel ??
                (controller.active
                    ? 'Listening • waiting for voiced sound'
                    : 'Unavailable • microphone off'),
            sizingTexts: pitchSignalStates,
            style: Theme.of(context).textTheme.bodySmall,
          );
          Widget number(double? value) => StableAnalysisText.rich(
            pitchValueSpan(
              value == null ? '—' : value.toStringAsFixed(1),
              size,
            ),
            sizingSpans: [pitchValueSpan('600.0', size)],
            reserveWidth: fill,
            style: const TextStyle(height: 1.05),
          );
          final readout = Semantics(
            label: 'Current pitch',
            child: PacedReadout<double>(
              value: frame?.silent == true || frame?.clipped == true
                  ? null
                  : f0,
              retainMissing:
                  controller.active && frame != null && !frame.clipped,
              expireMissing:
                  controller.current?.silent == true ||
                  controller.current?.f0 == null,
              resetKey: controller,
              // The dashboard sets the note, range and status beside the
              // number when the card has room, under it otherwise. Only the
              // width decides, so changing values never move it.
              builder: (context, value) => fill
                  ? LayoutBuilder(
                      builder: (context, box) {
                        final details = [
                          pitchContext(value),
                          const SizedBox(height: 6),
                          status,
                          if (goal != null)
                            Text(
                              'Your range: ${goal!.start.toStringAsFixed(0)}–${goal!.end.toStringAsFixed(0)} Hz',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                        ];
                        final scaler = MediaQuery.textScalerOf(context);
                        final widest = TextPainter(
                          text: TextSpan(
                            style: DefaultTextStyle.of(
                              context,
                            ).style.merge(const TextStyle(height: 1.05)),
                            children: [pitchValueSpan('600.0', size)],
                          ),
                          textDirection: Directionality.of(context),
                          textScaler: scaler,
                        )..layout();
                        final room =
                            box.maxWidth - widest.width - 20 >=
                            190 * scaler.scale(1);
                        widest.dispose();
                        if (!room) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [number(value), ...details],
                          );
                        }
                        return Row(
                          children: [
                            number(value),
                            const SizedBox(width: 20),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: details,
                              ),
                            ),
                          ],
                        );
                      },
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        number(value),
                        if (!compact) pitchContext(value),
                      ],
                    ),
            ),
          );
          if (fill) return readout;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [readout, const SizedBox(height: 6), status],
          );
        },
      ),
      if (fill) ...[
        const SizedBox(height: 14),
        Fill(
          minHeight: 140,
          child: LayoutBuilder(
            builder: (context, constraints) => AnalysisChart(
              controller: controller,
              goal: goal,
              showPitchBands: showPitchBands,
              // Tall graphs get the finer lines of the full-screen one.
              gridStep: constraints.maxHeight >= 420
                  ? gridStep
                  : ChartStyle.compactGridStep,
              height: constraints.maxHeight,
              exactHeight: true,
            ),
          ),
        ),
        const SizedBox(height: 10),
        IntonationReadout(source: controller),
      ] else if (!compact) ...[
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) => AnalysisChart(
            controller: controller,
            goal: goal,
            showPitchBands: showPitchBands,
            gridStep: ChartStyle.compactGridStep,
            height: ChartStyle.height(constraints.maxWidth),
          ),
        ),
        const SizedBox(height: 8),
        IntonationReadout(source: controller),
      ],
      if (goal != null && !fill) ...[
        const SizedBox(height: 10),
        Text(
          'Your range: ${goal!.start.toStringAsFixed(0)}–${goal!.end.toStringAsFixed(0)} Hz',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    ]),
  );

  /// [fill]: the dashboard card, whose graph takes the height it is given.
  Widget spectrumCard({bool readouts = true, bool fill = false}) => LabCard(
    child: cardColumn(fill, [
      PanelHeading(
        title: 'Resonance',
        icon: Icons.blur_on_rounded,
        accent: Theme.of(context).colorScheme.secondary,
        trailing: readouts
            ? IconButton(
                tooltip: 'Expand resonance graph',
                onPressed: () => setExpanded(true, resonance: true),
                icon: const Icon(Icons.open_in_full_rounded, size: 20),
              )
            : null,
      ),
      if (readouts) ...[
        if (showResonanceMeter) ...[
          const SizedBox(height: 12),
          if (!resonanceNoticeSeen) ...[
            ResonanceNotice(onChoice: chooseResonanceMeter),
            const SizedBox(height: 12),
          ],
          LiveResonanceMeter(source: controller, goal: voiceGoal, large: fill),
          const SizedBox(height: 14),
        ] else
          const SizedBox(height: 12),
        ListenableBuilder(
          listenable: controller,
          builder: (context, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FormantValues(
                formants: controller.current?.formants,
                expireMissing:
                    controller.current?.silent == true ||
                    controller.current?.f0 == null,
                retainMissing:
                    controller.active &&
                    controller.current != null &&
                    !controller.current!.clipped,
              ),
              const SizedBox(height: 8),
              StableAnalysisText(
                controller.current?.formants == null
                    ? controller.current?.noisy == true
                          ? 'Too noisy for resonance • try a quieter spot'
                          : controller.active
                          ? 'Unavailable • insufficient supported signal'
                          : 'Unavailable • microphone off'
                    : 'Measured • from the last voiced moment',
                sizingTexts: formantSignalStates,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 12),
      if (fill)
        Fill(
          minHeight: readouts ? 150 : 120,
          child: readouts
              ? FormantHistoryChart(controller: controller, fill: true)
              : LayoutBuilder(
                  builder: (context, constraints) => AnalysisChart(
                    controller: controller,
                    spectrogram: true,
                    showFormants: showFormants,
                    height: constraints.maxHeight,
                    exactHeight: true,
                  ),
                ),
        )
      else
        readouts
            ? LayoutBuilder(
                builder: (context, constraints) => FormantHistoryChart(
                  controller: controller,
                  height: ChartStyle.height(constraints.maxWidth),
                ),
              )
            : AnalysisChart(
                controller: controller,
                spectrogram: true,
                showFormants: showFormants,
                height: ChartStyle.spectrogramHeight,
              ),
      const SizedBox(height: 10),
      if (fill && readouts)
        // One line for the caption and the link where they fit, so the
        // graph keeps the height.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 4,
          children: [
            Text(
              'F1 / F2 / F3 • estimated frequency over time',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            InlineAction(
              onPressed: () => selectDestination(1),
              icon: Icons.arrow_forward_rounded,
              label: 'Explore with a vowel',
            ),
          ],
        )
      else
        Text(
          readouts
              ? 'F1 / F2 / F3 • estimated frequency over time'
              : 'Spectrogram • −90 to −15 dBFS${showFormants ? ' • amber formant dots' : ''}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      if (readouts && !fill) ...[
        const SizedBox(height: 4),
        InlineAction(
          onPressed: () => selectDestination(1),
          icon: Icons.arrow_forward_rounded,
          label: 'Explore with a vowel',
        ),
      ] else if (!readouts) ...[
        const SizedBox(height: 12),
        const InfoNote(
          text:
              'Recent sound includes vowel changes. Compare the same vowel only.',
        ),
      ],
    ]),
  );

  Widget spectrogramCard({bool fill = false}) {
    final chart = fill
        ? Fill(
            minHeight: 96,
            child: LayoutBuilder(
              builder: (context, constraints) => AnalysisChart(
                controller: controller,
                spectrogram: true,
                showFormants: showFormants,
                height: constraints.maxHeight,
                exactHeight: true,
              ),
            ),
          )
        : AnalysisChart(
            controller: controller,
            spectrogram: true,
            showFormants: showFormants,
            height: ChartStyle.spectrogramHeight,
          );
    return LabCard(
      child: cardColumn(fill, [
        PanelHeading(
          title: 'Spectrogram',
          icon: Icons.graphic_eq_rounded,
          accent: FeatureColors.spectrum(context),
          trailing: IconButton(
            tooltip: 'Expand spectrogram',
            onPressed: () => setExpanded(true, spectrogram: true),
            icon: const Icon(Icons.open_in_full_rounded, size: 20),
          ),
        ),
        const SizedBox(height: 12),
        chart,
        const SizedBox(height: 8),
        Text(
          '0–5 kHz • −90 to −15 dBFS${showFormants ? ' • amber formant dots' : ''}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ]),
    );
  }

  /// Wide windows: the page fills the window instead of scrolling, unless
  /// the window is too short to give each graph a usable height.
  Widget dashboardFrame(String key, Widget columns) => LayoutBuilder(
    builder: (context, viewport) => SingleChildScrollView(
      key: PageStorageKey(key),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: dashboardMaxWidth,
            minHeight: math.max(0, viewport.maxHeight - 22),
          ),
          child: FillColumn(
            stretch: true,
            children: [
              captureNotice(),
              Fill(child: columns),
            ],
          ),
        ),
      ),
    ),
  );

  /// Pitch and the spectrogram share the left column, resonance (with its
  /// meter and formant values) has the right one, so both end level.
  Widget dashboardPage() => dashboardFrame(
    'live-dashboard',
    EvenColumns(
      gap: 18,
      children: [
        FillColumn(
          stretch: true,
          children: [
            Fill(flex: 3, child: pitchCard(fill: true)),
            if (showSpectrogram) ...[
              const SizedBox(height: 14),
              Fill(flex: 2, child: spectrogramCard(fill: true)),
            ],
          ],
        ),
        spectrumCard(fill: true),
      ],
    ),
  );

  Widget livePage() => dashboard
      ? dashboardPage()
      : page([
          columns(pitchCard(), spectrumCard()),
          if (showSpectrogram) ...[
            const SizedBox(height: 14),
            spectrogramCard(),
          ],
          const SizedBox(height: 8),
          const Align(alignment: Alignment.centerLeft, child: aboutNumbers),
        ], 'live');

  static const aboutNumbers = AboutButton(
    title: 'About these numbers',
    paragraphs: [
      'Pitch is how high or low your voice sounds, measured as the frequency your vocal folds vibrate at. The line shows the last eight seconds; it breaks where you pause.',
      'The coloured bands are rough practice guides, not a verdict on anyone\'s voice. Set your own range in Settings.',
      'Melody, under the pitch graph, is how much your pitch moves rather than how high it is: its range (in semitones, between your 10th and 90th percentile) and how many semitones it travels per second, over the last eight seconds. The same melody scores the same at any pitch. What you say changes it, so compare like with like, for example the built-in reading passage.',
      'Resonance is how bright or dark your voice sounds, from the first three formants (F1–F3). The meter compares fairly across vowels by matching each sound to one of 12 vowel patterns, then measuring how far your formants sit above or below it. It is built to follow resonance rather than pitch, though large pitch changes can still nudge it a little. It uses the last three seconds of speech, so keep talking or hold a vowel.',
      'Tested on synthetic voices with known formants and on 1,668 recordings of men, women and children. The "typical" marks are adult averages from those recordings. Use the same microphone and a quiet room for fair comparisons.',
      'All analysis happens on this device. Live analysis is never saved.',
    ],
  );

  Widget guidedVowel() => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => GuidedVowelPanel(
      key: _guidedVowelKey,
      frame: controller.current,
      onCollectReference: collectReference,
    ),
  );

  Widget vowelsPage() => dashboard
      ? vowelsDashboard()
      : page([
          columns(
            LabCard(child: guidedVowel()),
            Column(
              children: [
                pitchCard(compact: true),
                const SizedBox(height: 14),
                spectrumCard(readouts: false),
              ],
            ),
          ),
        ], 'vowels');

  /// Wide windows: the vowel guide on the left (scrolling inside its card
  /// when the window is short), pitch and a spectrogram that fills the rest
  /// on the right.
  Widget vowelsDashboard() => dashboardFrame(
    'vowels-dashboard',
    EvenColumns(
      gap: 18,
      children: [
        Fill(
          minHeight: 320,
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: SingleChildScrollView(
              primary: false,
              padding: const EdgeInsets.all(LabSpace.lg),
              child: guidedVowel(),
            ),
          ),
        ),
        FillColumn(
          stretch: true,
          children: [
            pitchCard(compact: true),
            const SizedBox(height: 14),
            Fill(child: spectrumCard(readouts: false, fill: true)),
          ],
        ),
      ],
    ),
  );

  Widget pitchMatchPage() {
    final panel = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: PitchMatchPanel(controller: controller, goal: goal),
      ),
    );
    if (!dashboard) return page([panel], 'match');
    // One small card: sit it in the middle of a big window rather than at
    // the top of an empty one.
    return LayoutBuilder(
      builder: (context, viewport) => SingleChildScrollView(
        key: const PageStorageKey('match'),
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 40),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: math.max(0, viewport.maxHeight - 46),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [captureNotice(), panel],
          ),
        ),
      ),
    );
  }

  /// Wide windows give the line the height the window has to spare, up to
  /// a comfortable size, instead of leaving it empty below the card.
  Widget melodyPage() => LayoutBuilder(
    builder: (context, viewport) => page([
      Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: dashboard ? 960 : 760),
          child: MelodyPanel(
            controller: controller,
            goal: goal,
            graphHeight: dashboard
                ? (viewport.maxHeight - 500).clamp(240.0, 520.0)
                : null,
          ),
        ),
      ),
    ], 'melody'),
  );

  /// Live, Vowels, Pitch match and Melody share one microphone; switching
  /// stops it.
  Widget modeSwitch() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
    child: Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: dashboard ? dashboardMaxWidth : 1100,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final icons =
                constraints.maxWidth >= 520 &&
                MediaQuery.textScalerOf(context).scale(1) <= 1.3;
            Widget? icon(IconData data) => icons ? Icon(data) : null;
            // Four modes share a phone's width: "Pitch match" is "Match"
            // there, and labels shrink rather than cut off at large text.
            final narrow = constraints.maxWidth < 520;
            Widget label(String text) => FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(text, maxLines: 1, softWrap: false),
            );
            // The dashboard keeps the switch at its natural width rather
            // than stretched across the window.
            final switcher = SegmentedButton<int>(
              showSelectedIcon: false,
              expandedInsets: dashboard ? null : EdgeInsets.zero,
              segments: [
                ButtonSegment(
                  value: 0,
                  icon: icon(Icons.multiline_chart_rounded),
                  label: label('Analysis'),
                ),
                ButtonSegment(
                  value: 1,
                  icon: icon(Icons.waves_rounded),
                  label: label('Vowels'),
                ),
                ButtonSegment(
                  value: 3,
                  icon: icon(Icons.music_note_rounded),
                  tooltip: narrow ? 'Pitch match' : null,
                  label: narrow
                      ? Semantics(
                          label: 'Pitch match',
                          child: ExcludeSemantics(child: label('Match')),
                        )
                      : label('Pitch match'),
                ),
                ButtonSegment(
                  value: 4,
                  icon: icon(Icons.show_chart_rounded),
                  label: label('Melody'),
                ),
              ],
              selected: {destination},
              onSelectionChanged: (v) => selectDestination(v.first),
            );
            if (!dashboard) return switcher;
            // Centred, with Analysis's notes at the right end of the row
            // instead of under the graphs. Room is kept either side for the
            // notes' icon; at large text the segments share what is left.
            return Row(
              children: [
                const Spacer(),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: math.max(0, constraints.maxWidth - 2 * 48),
                  ),
                  child: switcher,
                ),
                Expanded(
                  child: destination == 0
                      ? LayoutBuilder(
                          builder: (context, side) => Align(
                            alignment: Alignment.centerRight,
                            child: side.maxWidth >= 210
                                ? aboutNumbers
                                : AboutButton(
                                    title: aboutNumbers.title,
                                    paragraphs: aboutNumbers.paragraphs,
                                    iconOnly: true,
                                  ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );

  Future<void> collectReference(String vowel) async {
    if (_openingReferences) return;
    _openingReferences = true;
    try {
      await controller.stop();
      if (!mounted || controller.state != CaptureState.stopped) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => ReferenceSamplesScreen(
            vowel: vowel,
            audioConsentAcceptedAt: widget.preferences.hasAudioConsent
                ? widget.preferences.audioConsentAcceptedAt
                : null,
          ),
        ),
      );
    } finally {
      _openingReferences = false;
    }
  }

  void applyGoal() {
    final lo = double.tryParse(lower.text), hi = double.tryParse(upper.text);
    setState(() {
      if (lo == null ||
          hi == null ||
          !lo.isFinite ||
          !hi.isFinite ||
          lo < 65 ||
          hi > 600 ||
          lo >= hi) {
        goalError =
            'Enter an increasing range within the analysis limits (65–600 Hz).';
      } else {
        goal = RangeValues(lo, hi);
        goalError = null;
        // A hand-typed range that differs from the preset is personal.
        if (voiceGoal.lower != lo || voiceGoal.upper != hi) {
          voiceGoal = VoiceGoal.explore;
        }
      }
    });
    if (goalError == null) unawaited(persistPreferences());
  }

  VoicePreferences get currentPreferences => VoicePreferences(
    onboardingComplete: true,
    goal: voiceGoal,
    lower: goal?.start,
    upper: goal?.end,
    showFormants: showFormants,
    showPitchBands: showPitchBands,
    appearance: appearance,
    showSpectrogram: showSpectrogram,
    showResonanceMeter: showResonanceMeter,
    resonanceNoticeSeen: resonanceNoticeSeen,
    showResonanceTrend: showResonanceTrend,
    practiceGoals: widget.preferences.practiceGoals,
    audioConsentVersion: widget.preferences.audioConsentVersion,
    audioConsentAcceptedAt: widget.preferences.audioConsentAcceptedAt,
    pitchGridStep: gridStep,
  );

  // As wide as Home and History, so switches stay near their labels.
  Widget settingsPage() => page([
    Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 880),
        child: VoiceSettingsScreen(
          inputBoost: controller.inputBoostStore,
          updates: widget.updates,
          preferences: currentPreferences,
          lower: lower,
          upper: upper,
          rangeError: goalError,
          saveError: preferencesError,
          onIntroduction: () async {
            await controller.stop();
            if (!mounted) return;
            await Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => IntroductionScreen(
                  initial: currentPreferences,
                  reopened: true,
                  onComplete: (value) async {
                    await widget.onPreferencesChanged?.call(value);
                  },
                ),
              ),
            );
          },
          onPersonalGoals: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => PersonalGoalsScreen(
                initial: currentPreferences.practiceGoals,
                onSave: (goals) async {
                  await widget.onPreferencesChanged?.call(
                    currentPreferences.withGoals(goals),
                  );
                },
              ),
            ),
          ),
          onStorage: () async {
            await controller.stop();
            if (mounted) {
              await Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => const RecordingStorageScreen(),
                ),
              );
            }
          },
          onBackup: () async {
            await controller.stop();
            if (mounted) {
              await Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => const BackupScreen()),
              );
            }
          },
          onGoalChanged: chooseGoal,
          onApply: applyGoal,
          onClear: () {
            setState(() {
              goal = null;
              goalError = null;
              lower.clear();
              upper.clear();
            });
            unawaited(persistPreferences());
          },
          onAppearanceChanged: (value) {
            setState(() => appearance = value);
            unawaited(persistPreferences());
          },
          onFormantsChanged: (value) {
            setState(() => showFormants = value);
            unawaited(persistPreferences());
          },
          onBandsChanged: (value) {
            setState(() => showPitchBands = value);
            unawaited(persistPreferences());
          },
          onSpectrogramChanged: (value) {
            setState(() => showSpectrogram = value);
            unawaited(persistPreferences());
          },
          onResonanceMeterChanged: (value) {
            setState(() {
              showResonanceMeter = value;
              // Choosing in Settings answers the first-time note too.
              resonanceNoticeSeen = true;
            });
            unawaited(persistPreferences());
          },
          onResonanceTrendChanged: (value) {
            setState(() => showResonanceTrend = value);
            unawaited(persistPreferences());
          },
          onGridStepChanged: (value) {
            setState(() => gridStep = value);
            unawaited(persistPreferences());
          },
          onReferences: () => collectReference('a'),
          onRetry: persistPreferences,
        ),
      ),
    ),
  ], 'settings');

  Widget captureDock() => AdaptiveControlDock(
    child: MicrophoneControl(
      controller: controller,
      showPitchBands: showPitchBands,
      // Status and Start together under the centred content, not spread to
      // either side of it.
      maxWidth: dashboard ? 440 : 740,
    ),
  );

  Widget expandedPitchView() => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            IconButton(
              tooltip: 'Exit expanded pitch graph',
              onPressed: () => setExpanded(false),
              icon: const Icon(Icons.fullscreen_exit_rounded),
            ),
            ListenableBuilder(
              listenable: controller,
              builder: (context, _) => PacedReadout<double>(
                value:
                    controller.current?.silent == true ||
                        controller.current?.clipped == true
                    ? null
                    : controller.current?.f0,
                retainMissing:
                    controller.active &&
                    controller.current != null &&
                    !controller.current!.clipped,
                expireMissing:
                    controller.current?.silent == true ||
                    controller.current?.f0 == null,
                resetKey: controller,
                builder: (context, value) => StableAnalysisText(
                  value == null ? '— Hz' : '${value.toStringAsFixed(1)} Hz',
                  sizingTexts: const ['600.0 Hz'],
                  reserveWidth: true,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ),
            const Text('65–450 Hz'),
          ],
        ),
      ),
      Expanded(
        child: LayoutBuilder(
          builder: (context, constraints) => AnalysisChart(
            controller: controller,
            goal: goal,
            showPitchBands: showPitchBands,
            gridStep: gridStep,
            expanded: true,
            edgeToEdge: true,
            height: constraints.maxHeight,
          ),
        ),
      ),
      if (MediaQuery.sizeOf(context).height >= 500 &&
          MediaQuery.textScalerOf(context).scale(1) <= 1.3)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
          child: Text(
            'Smoothed trace • editable pitch guides${goal == null ? '' : ' • target ${goal!.start.toStringAsFixed(0)}–${goal!.end.toStringAsFixed(0)} Hz'}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      captureDock(),
    ],
  );

  Widget expandedSpectrogramView() => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        child: Row(
          children: [
            IconButton(
              tooltip: 'Exit expanded spectrogram',
              onPressed: () => setExpanded(false),
              icon: const Icon(Icons.fullscreen_exit_rounded),
            ),
            Expanded(
              child: Text(
                'Spectrogram',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            Text('0–5 kHz', style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
      Expanded(
        child: LayoutBuilder(
          builder: (context, constraints) => AnalysisChart(
            controller: controller,
            spectrogram: true,
            expanded: true,
            showFormants: showFormants,
            height: constraints.maxHeight,
          ),
        ),
      ),
      if (MediaQuery.sizeOf(context).height >= 500 &&
          MediaQuery.textScalerOf(context).scale(1) <= 1.3)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
          child: Text(
            '−90 to −15 dBFS${showFormants ? ' • amber formant dots' : ''}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      captureDock(),
    ],
  );

  Widget expandedResonanceView() => Column(
    children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            IconButton(
              tooltip: 'Exit expanded resonance graph',
              onPressed: () => setExpanded(false),
              icon: const Icon(Icons.fullscreen_exit_rounded),
            ),
            Expanded(
              child: Text(
                'Resonance',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
          ],
        ),
      ),
      // The meter only when the graph keeps most of the screen.
      if (showResonanceMeter &&
          MediaQuery.sizeOf(context).height >= 560 &&
          MediaQuery.textScalerOf(context).scale(1) <= 1.5)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: LiveResonanceMeter(source: controller, goal: voiceGoal),
        ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) =>
              MediaQuery.sizeOf(context).height >= 500 &&
                  MediaQuery.textScalerOf(context).scale(1) <= 1.3
              ? FormantValues(
                  formants: controller.current?.formants,
                  expireMissing:
                      controller.current?.silent == true ||
                      controller.current?.f0 == null,
                  retainMissing:
                      controller.active &&
                      controller.current != null &&
                      !controller.current!.clipped,
                )
              : PacedReadout<List<double>>(
                  value: controller.current?.formants,
                  retainMissing:
                      controller.active &&
                      controller.current != null &&
                      !controller.current!.clipped,
                  expireMissing:
                      controller.current?.silent == true ||
                      controller.current?.f0 == null,
                  resetKey: controller,
                  builder: (context, values) => StableAnalysisText(
                    [
                      for (var i = 0; i < 3; i++)
                        'F${i + 1}: ${values == null ? '—' : values[i].toStringAsFixed(0)} Hz',
                    ].join(' • '),
                    sizingTexts: const [
                      'F1: 5000 Hz • F2: 5000 Hz • F3: 5000 Hz',
                    ],
                  ),
                ),
        ),
      ),
      const SizedBox(height: 12),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: FormantHistoryChart(controller: controller, expanded: true),
        ),
      ),
      captureDock(),
    ],
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final desktop =
          constraints.maxWidth >= 900 ||
          (constraints.maxWidth >= 600 && constraints.maxHeight < 500);
      // The same width test as two columns ([columns]), but only in windows
      // tall enough to fill: phones on their side keep the scrolling page.
      final pageWidth =
          constraints.maxWidth - (desktop && !widget.embedded ? 81 : 0) - 32;
      dashboard =
          pageWidth >= 780 &&
          constraints.maxHeight >= 520 &&
          MediaQuery.textScalerOf(context).scale(1) <= 1.5;
      final content = Column(
        children: [
          if (widget.embedded && destination != 2) modeSwitch(),
          Expanded(
            child: IndexedStack(
              index: destination,
              children: [
                for (final entry in [
                  livePage(),
                  vowelsPage(),
                  settingsPage(),
                  pitchMatchPage(),
                  melodyPage(),
                ].indexed)
                  ExcludeFocus(
                    excluding: destination != entry.$1,
                    child: TickerMode(
                      enabled: destination == entry.$1,
                      child: entry.$2,
                    ),
                  ),
              ],
            ),
          ),
          if (destination != 2) captureDock(),
        ],
      );
      final standardView = Scaffold(
        bottomNavigationBar: desktop || widget.embedded
            ? null
            : NavigationBar(
                selectedIndex: destination >= 3 ? 0 : destination,
                onDestinationSelected: selectDestination,
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.multiline_chart_rounded),
                    label: 'Live',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.spa_outlined),
                    label: 'Vowels',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.tune_rounded),
                    label: 'Settings',
                  ),
                ],
              ),
        body: SafeArea(
          child: desktop && !widget.embedded
              ? Row(
                  children: [
                    NavigationRail(
                      selectedIndex: destination >= 3 ? 0 : destination,
                      labelType: NavigationRailLabelType.all,
                      onDestinationSelected: selectDestination,
                      destinations: const [
                        NavigationRailDestination(
                          icon: Icon(Icons.multiline_chart_rounded),
                          label: Text('Live'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.spa_outlined),
                          label: Text('Vowels'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.tune_rounded),
                          label: Text('Settings'),
                        ),
                      ],
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(child: content),
                  ],
                )
              : content,
        ),
      );
      // Expanding is a view change: vowel selection and scroll state stay mounted.
      return PopScope(
        canPop: !expandedPitch,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && expandedPitch) setExpanded(false);
        },
        child: IndexedStack(
          index: expandedPitch ? 1 : 0,
          children: [
            ExcludeFocus(
              excluding: expandedPitch,
              child: TickerMode(enabled: !expandedPitch, child: standardView),
            ),
            Scaffold(
              body: SafeArea(
                child: expandedSpectrogram
                    ? expandedSpectrogramView()
                    : expandedResonance
                    ? expandedResonanceView()
                    : expandedPitchView(),
              ),
            ),
          ],
        ),
      );
    },
  );
}
