import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/adaptive_control_dock.dart';
import '../../app/analysis_widgets.dart';
import '../../app/design_tokens.dart';
import '../../app/measurement_summary.dart';
import '../../app/review_keyboard_controls.dart';
import '../../core/models/voice_preferences.dart';
import 'practice_preferences.dart';
import 'practice_session_controller.dart';
import 'session_graphs.dart';
import 'session_models.dart';
import 'session_replay_controller.dart';
import 'session_result_cards.dart';

class SessionResultsView extends StatefulWidget {
  const SessionResultsView({
    super.key,
    required this.controller,
    required this.replay,
    required this.preferences,
    required this.practicePreferences,
    required this.onDiscard,
    required this.onSaved,
    this.onResonanceChoice,
  });
  final PracticeSessionController controller;
  final SessionReplayController replay;
  final VoicePreferences preferences;
  final PracticePreferences practicePreferences;
  final VoidCallback onDiscard;

  /// Called after the Save / Edit & Save button saved successfully, with
  /// whether the session had already been saved before.
  final void Function(bool wasSaved) onSaved;

  /// Answers the first-time resonance note (null: the note isn't shown).
  final ValueChanged<bool>? onResonanceChoice;
  @override
  State<SessionResultsView> createState() => SessionResultsViewState();
}

/// Label of the save action: a new recording is saved, a reopened one edited.
String saveLabel(PracticeSessionController c) =>
    c.saved ? 'Edit & Save' : 'Save Session';

class SessionResultsViewState extends State<SessionResultsView> {
  late final name = TextEditingController(
        text: widget.controller.session!.name,
      ),
      notes = TextEditingController(text: widget.controller.session!.notes);
  SessionDisplay mode = SessionDisplay.all;
  String? settingsError;
  final replaySectionKey = GlobalKey();
  final saveSectionKey = GlobalKey();

  String get _name =>
      name.text.trim().isEmpty ? 'Practice session' : name.text.trim();

  /// True when the name or notes differ from what is stored.
  bool get edited {
    final s = widget.controller.session!;
    return _name != s.name || notes.text != s.notes;
  }

  /// Saves a new recording, or the name and notes of a saved one. True when
  /// it worked; a failure shows in the results' attention banner.
  Future<bool> saveNow() async {
    final c = widget.controller;
    if (c.busy) return false;
    // Saving never waits on the audio player: a stuck native player used to
    // make Save do nothing.
    unawaited(widget.replay.pause());
    final before = c.error;
    if (c.saved) {
      await c.updateNotes(name.text, notes.text);
    } else {
      await c.save(name.text, notes.text);
    }
    return c.saved && identical(c.error, before);
  }

  void review(SessionDisplay display) {
    setState(() {
      mode = display;
      widget.practicePreferences.replayDisplay = display;
    });
    persistLayout();
    reveal(replaySectionKey);
  }

  void reveal(GlobalKey section) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = section.currentContext;
      if (mounted && target != null) {
        Scrollable.ensureVisible(
          target,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 220),
        );
      }
    });
  }

  @override
  void initState() {
    super.initState();
    mode = widget.practicePreferences.replayDisplay;
  }

  Future<void> persistLayout() async {
    try {
      await widget.practicePreferences.save();
      if (mounted) setState(() => settingsError = null);
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              settingsError = 'Replay layout works now but could not be saved.',
        );
      }
    }
  }

  @override
  void dispose() {
    name.dispose();
    notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller, s = c.session!, r = widget.replay;
    return ReviewKeyboardControls(
      toggle: () {
        if (!r.busy) r.playing ? r.pause() : r.play();
      },
      backward: () {
        if (!r.busy) r.seek(r.positionUs - 15000000);
      },
      forward: () {
        if (!r.busy) r.seek(r.positionUs + 15000000);
      },
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1120),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (c.error != null)
                        ExpansionTile(
                          key: const PageStorageKey(
                            'recording-needs-attention',
                          ),
                          tilePadding: EdgeInsets.zero,
                          title: Text(
                            'Recording needs attention',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                          subtitle: const Text(
                            'Your recording is still available.',
                          ),
                          children: [Text(c.error!)],
                        ),
                      Text(
                        'Practice session results',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 8),
                      // Length, state and date on one line.
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          StatusPill(
                            label: sessionTime(s.durationUs),
                            icon: Icons.schedule_rounded,
                          ),
                          if (s.imported)
                            const StatusPill(
                              label: 'Imported file',
                              icon: Icons.audio_file_rounded,
                            ),
                          StatusPill(
                            label: c.saved
                                ? 'Saved on this device'
                                : 'Ready to review',
                            icon: c.saved
                                ? Icons.check_circle_outline_rounded
                                : Icons.headphones_rounded,
                          ),
                          Text(
                            sessionDate(s.created),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      InlineAction(
                        onPressed: () => reveal(saveSectionKey),
                        icon: Icons.bookmark_outline_rounded,
                        label: c.saved ? 'Edit name & notes' : 'Name & notes',
                      ),
                      if (s.interruption != null) ...[
                        const SizedBox(height: 12),
                        const InfoNote(
                          text:
                              'Recording interrupted. You can review the audio captured so far.',
                        ),
                      ],
                      if (s.importSource?.limited == true) ...[
                        const SizedBox(height: 12),
                        const InfoNote(
                          text:
                              'This file is phone quality or heavily compressed, so resonance may read a little darker or less steadily than it would in the app. Pitch isn’t affected.',
                        ),
                      ],
                      const SizedBox(height: 12),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final pitch = PitchResultCard(
                            session: s,
                            goal:
                                VoicePreferences.validRange(
                                  widget.preferences.lower,
                                  widget.preferences.upper,
                                )
                                ? RangeValues(
                                    widget.preferences.lower!,
                                    widget.preferences.upper!,
                                  )
                                : null,
                            direction: widget.preferences.goal,
                            onReview: () => review(SessionDisplay.pitch),
                          );
                          final resonance = ResonanceResultCard(
                            session: s,
                            goal: widget.preferences.goal,
                            showMeter: widget.preferences.showResonanceMeter,
                            onResonanceChoice:
                                widget.preferences.resonanceNoticeSeen
                                ? null
                                : widget.onResonanceChoice,
                            onReview: () => review(SessionDisplay.resonance),
                          );
                          if (constraints.maxWidth >= 760 &&
                              MediaQuery.textScalerOf(context).scale(1) <=
                                  1.5) {
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: pitch),
                                const SizedBox(width: 16),
                                Expanded(child: resonance),
                              ],
                            );
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              pitch,
                              const SizedBox(height: 16),
                              resonance,
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                      IntonationResultCard(
                        session: s,
                        onReview: () => review(SessionDisplay.pitch),
                      ),
                      const SizedBox(height: 16),
                      const MeasurementHelp(),
                      const SizedBox(height: 20),
                      ListenableBuilder(
                        listenable: r,
                        builder: (context, _) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            PanelHeading(
                              key: replaySectionKey,
                              title: 'Recording review',
                              icon: Icons.headphones_rounded,
                              accent: FeatureColors.pitch(context),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Recorded audio • ${sessionTime(r.positionUs)}',
                              style: Theme.of(context).textTheme.labelLarge,
                            ),
                            const SizedBox(height: 6),
                            if (r.error != null)
                              Text(
                                'Recording playback or analysis is unavailable. Check that the saved files still exist, then retry Play or reopen this session.',
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            const Text(
                              'Tap the waveform to listen from that point. The graphs follow your playback.',
                            ),
                            const SizedBox(height: 12),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(
                                LabRadius.control,
                              ),
                              child: SizedBox(
                                height: 90,
                                child: Semantics(
                                  label:
                                      'Recorded waveform; use seek slider for accessible navigation',
                                  child: Builder(
                                    builder: (waveContext) => GestureDetector(
                                      onTapDown: (d) {
                                        final window = r.window;
                                        final box =
                                            waveContext.findRenderObject()
                                                as RenderBox?;
                                        if (window != null && box != null) {
                                          final fraction =
                                              (d.localPosition.dx /
                                                      box.size.width)
                                                  .clamp(0.0, 1.0);
                                          r.seek(
                                            window.waveStartUs +
                                                ((window.waveEndUs -
                                                            window
                                                                .waveStartUs) *
                                                        fraction)
                                                    .round(),
                                          );
                                        }
                                      },
                                      child: CustomPaint(
                                        painter: _WavePainter(
                                          r,
                                          Theme.of(context).colorScheme,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            if (r.window != null)
                              Text(
                                '${sessionTime(r.window!.waveStartUs)} – ${sessionTime(r.window!.waveEndUs)}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ResultDetails(
                              title: 'Waveform navigation',
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    OutlinedButton.icon(
                                      onPressed: () => r.seek(
                                        r.positionUs -
                                            (r.viewSeconds * 500000).round(),
                                      ),
                                      icon: const Icon(
                                        Icons.chevron_left_rounded,
                                      ),
                                      label: const Text('Earlier'),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: () => r.seek(
                                        r.positionUs +
                                            (r.viewSeconds * 500000).round(),
                                      ),
                                      icon: const Icon(
                                        Icons.chevron_right_rounded,
                                      ),
                                      label: const Text('Later'),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: () =>
                                          r.zoom(r.viewSeconds / 2),
                                      icon: const Icon(Icons.zoom_in_rounded),
                                      label: const Text('Zoom in'),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: () =>
                                          r.zoom(r.viewSeconds * 2),
                                      icon: const Icon(Icons.zoom_out_rounded),
                                      label: const Text('Zoom out'),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Showing ${r.viewSeconds.toStringAsFixed(0)} seconds. The right edge of each graph is the playback position.',
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      DisplaySelector(
                        mode: mode,
                        reading: false,
                        onChanged: (v) {
                          setState(() {
                            mode = v;
                            widget.practicePreferences.replayDisplay = v;
                          });
                          persistLayout();
                        },
                      ),
                      if (mode == SessionDisplay.custom)
                        GraphToggles(
                          mask: widget.practicePreferences.replayMask,
                          onChanged: (v) async {
                            setState(
                              () => widget.practicePreferences.replayMask = v,
                            );
                            try {
                              await widget.practicePreferences.save();
                            } catch (_) {
                              if (mounted) {
                                setState(
                                  () => settingsError =
                                      'Replay layout could not be saved.',
                                );
                              }
                            }
                          },
                        ),
                      if (settingsError != null) Text(settingsError!),
                      const SizedBox(height: 8),
                      ListenableBuilder(
                        listenable: r,
                        builder: (context, _) => Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const Text('Graph window'),
                            for (final seconds in [1.0, 2.0, 4.0, 8.0])
                              ChoiceChip(
                                label: Text('${seconds.round()} s'),
                                selected: r.historySeconds == seconds,
                                onSelected: (_) => r.graphZoom(seconds),
                              ),
                          ],
                        ),
                      ),
                      SessionGraphs(
                        source: r,
                        categories: s.categories,
                        mask: graphMask(
                          mode,
                          widget.practicePreferences.replayMask,
                        ),
                        preferences: widget.preferences,
                        onResonanceChoice: widget.onResonanceChoice,
                      ),
                      const SizedBox(height: 20),
                      LabCard(
                        key: saveSectionKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            PanelHeading(
                              title: c.saved
                                  ? 'Session details'
                                  : 'Keep this session',
                              icon: Icons.bookmark_outline_rounded,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              c.saved
                                  ? 'Change the name or notes, then Edit & Save to go back to History.'
                                  : 'Save it to your History, or discard it.',
                            ),
                            const SizedBox(height: 16),
                            TextField(
                              controller: name,
                              decoration: const InputDecoration(
                                labelText: 'Session name',
                              ),
                            ),
                            const SizedBox(height: 14),
                            TextField(
                              controller: notes,
                              minLines: 2,
                              maxLines: null,
                              decoration: const InputDecoration(
                                labelText: 'Notes (optional)',
                                hintText: 'What did you practise?',
                              ),
                            ),
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 12,
                              runSpacing: 8,
                              children: [
                                FilledButton(
                                  onPressed: c.busy
                                      ? null
                                      : () async {
                                          final wasSaved = c.saved;
                                          if (await saveNow() && mounted) {
                                            widget.onSaved(wasSaved);
                                          }
                                        },
                                  child: Text(saveLabel(c)),
                                ),
                                OutlinedButton(
                                  onPressed: c.busy ? null : widget.onDiscard,
                                  child: Text(
                                    c.saved
                                        ? 'Delete session'
                                        : 'Discard Recording',
                                  ),
                                ),
                              ],
                            ),
                            ResultDetails(
                              title: 'Recording & storage details',
                              children: [
                                ResultDetailRow(
                                  label: 'Audio size',
                                  value:
                                      '${(s.bytes / 1048576).toStringAsFixed(2)} MiB',
                                ),
                                const Text(
                                  'Audio and measurements stay on this device, stored encrypted.',
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          ListenableBuilder(
            listenable: r,
            builder: (context, _) =>
                _PlaybackDock(replay: r, durationUs: s.durationUs),
          ),
        ],
      ),
    );
  }
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.replay, this.colors) : super(repaint: replay);
  final ColorScheme colors;
  final SessionReplayController replay;
  @override
  void paint(Canvas canvas, Size size) {
    final w = replay.window;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = colors.primary.withValues(alpha: .08),
    );
    if (w == null || w.waveform.isEmpty) return;
    final paint = Paint()
      ..color = colors.primary
      ..strokeWidth = 2;
    for (var i = 0; i < w.waveform.length; i++) {
      final x = (i + .5) / w.waveform.length * size.width,
          h = w.waveform[i] * size.height * .45;
      canvas.drawLine(
        Offset(x, size.height / 2 - h),
        Offset(x, size.height / 2 + h),
        paint,
      );
    }
    final span = w.waveEndUs - w.waveStartUs;
    if (span > 0) {
      final x = (replay.positionUs - w.waveStartUs) / span * size.width;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()
          ..color = colors.tertiary
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WavePainter old) =>
      old.replay != replay || old.colors != colors;
}

class _PlaybackDock extends StatelessWidget {
  const _PlaybackDock({required this.replay, required this.durationUs});
  final SessionReplayController replay;
  final int durationUs;

  Future<void> volume(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: ListenableBuilder(
            listenable: replay,
            builder: (context, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Playback volume',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                Slider(
                  value: replay.volume,
                  label: '${(replay.volume * 100).round()}%',
                  semanticFormatterCallback: (v) =>
                      'Playback volume ${(v * 100).round()} percent',
                  onChanged: replay.setVolume,
                ),
                Text(
                  '${(replay.volume * 100).round()}%',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Done'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final r = replay;
    final colors = Theme.of(context).colorScheme;
    return AdaptiveControlDock(
      child: Material(
        color: colors.surface,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: colors.outlineVariant)),
          ),
          child: SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${sessionTime(r.positionUs)} / ${sessionTime(durationUs)}',
                              style: Theme.of(context).textTheme.labelLarge,
                            ),
                          ),
                          PopupMenuButton<String>(
                            tooltip: 'Playback options',
                            icon: const Icon(Icons.more_horiz_rounded),
                            onSelected: (value) {
                              if (value == 'stop') {
                                r.stop();
                              } else {
                                volume(context);
                              }
                            },
                            itemBuilder: (context) => [
                              PopupMenuItem(
                                value: 'stop',
                                enabled: !r.busy,
                                child: const Text('Stop playback'),
                              ),
                              const PopupMenuItem(
                                value: 'volume',
                                child: Text('Playback volume'),
                              ),
                            ],
                          ),
                        ],
                      ),
                      Slider(
                        value: r.positionUs.toDouble().clamp(
                          0,
                          durationUs.toDouble(),
                        ),
                        max: durationUs.toDouble().clamp(1, double.infinity),
                        label: sessionTime(r.positionUs),
                        semanticFormatterCallback: (v) =>
                            'Seek ${sessionTime(v.round())}',
                        onChanged: (v) => r.seek(v.round()),
                      ),
                      Row(
                        children: [
                          IconButton(
                            tooltip: 'Rewind 15 seconds',
                            onPressed: r.busy
                                ? null
                                : () => r.seek(r.positionUs - 15000000),
                            icon: const Icon(Icons.fast_rewind_rounded),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: r.busy
                                  ? null
                                  : r.playing
                                  ? r.pause
                                  : r.play,
                              icon: Icon(
                                r.playing
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                              ),
                              label: Text(r.playing ? 'Pause' : 'Play'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: 'Forward 15 seconds',
                            onPressed: r.busy
                                ? null
                                : () => r.seek(r.positionUs + 15000000),
                            icon: const Icon(Icons.fast_forward_rounded),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
