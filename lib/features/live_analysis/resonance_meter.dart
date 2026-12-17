import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/stable_analysis_text.dart';
import '../../core/models/resonance.dart';
import '../../core/models/voice_preferences.dart';
import 'analysis_view_source.dart';

/// Rolling resonance reading for a live or replayed source: the
/// vowel-normalised reading over the last [windowUs] of voiced frames.
class LiveResonanceMeter extends StatelessWidget {
  const LiveResonanceMeter({
    super.key,
    required this.source,
    this.goal,
    this.windowUs = 3000000,
    this.compact = false,
    this.large = false,
  });
  final AnalysisViewSource source;
  final VoiceGoal? goal;
  final int windowUs;
  final bool compact;

  /// The score as big as Live's pitch readout, for wide windows.
  final bool large;

  static double? rollingShift(AnalysisViewSource source, int windowUs) {
    final frames = source.history;
    if (frames.isEmpty) return null;
    final now = source.timelineUs ?? frames.last.timestampUs;
    final window = <ResonanceFrame>[];
    for (var i = frames.length - 1; i >= 0; i--) {
      final f = frames[i];
      if (f.timestampUs > now) continue;
      if (now - f.timestampUs > windowUs) break;
      if (f.silent || f.clipped || f.f0 == null) continue;
      window.add((formants: f.formants, f0: f.f0));
    }
    return Resonance.reading(window);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: source,
    builder: (context, _) => ResonanceMeter(
      shift: rollingShift(source, windowUs),
      goal: goal,
      compact: compact,
      large: large,
      waiting: source.current?.noisy == true
          ? resonanceWaitingStates[0]
          : source.active
          ? resonanceWaitingStates[1]
          : source.timelineUs != null
          ? resonanceWaitingStates[2]
          : resonanceWaitingStates[3],
    ),
  );
}

/// Messages the live meter shows instead of a reading.
const resonanceWaitingStates = [
  'Too noisy for a reading • try a quieter spot',
  'Keep speaking or hold a vowel…',
  'No resonance reading at this point',
  'Start to see your resonance',
];

/// Darker ↔ brighter meter for one resonance reading.
class ResonanceMeter extends StatelessWidget {
  const ResonanceMeter({
    super.key,
    required this.shift,
    this.goal,
    this.waiting = 'No resonance reading yet',
    this.compact = false,
    this.large = false,
  });

  /// Vowel-normalised log shift, or null when there's no reading.
  final double? shift;
  final VoiceGoal? goal;
  final String waiting;
  final bool compact;

  /// The score as big as Live's pitch readout, for wide windows.
  final bool large;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final s = shift;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final description = s == null
        ? waiting
        : '${Resonance.word(s)} • ${Resonance.percent(s) >= 0 ? '+' : ''}${Resonance.percent(s)}% vs average';
    return Semantics(
      label: s == null
          ? 'Resonance: $waiting'
          : 'Resonance ${Resonance.score(s).round()} out of 100, ${Resonance.word(s).toLowerCase()}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Wraps under the number at large text sizes instead of overflowing;
          // the number itself shrinks to fit a very narrow screen.
          LayoutBuilder(
            builder: (context, box) => Wrap(
              spacing: 12,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.maxWidth),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        StableAnalysisText(
                          s == null ? '—' : '${Resonance.score(s).round()}',
                          sizingTexts: const ['—', '100'],
                          reserveWidth: true,
                          style: large
                              ? theme.textTheme.displaySmall!.copyWith(
                                  fontSize: 56,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -1,
                                  height: 1.05,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                )
                              : (compact
                                        ? theme.textTheme.headlineSmall
                                        : theme.textTheme.displaySmall)!
                                    .copyWith(
                                      fontWeight: FontWeight.w700,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                        ),
                        const SizedBox(width: 4),
                        Text('/ 100', style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                ),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.maxWidth),
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    // Every message reserves the same space, so the page never moves.
                    child: StableAnalysisText(
                      description,
                      sizingTexts: [
                        waiting,
                        ...resonanceWaitingStates,
                        for (final w in ['Darker', 'In between', 'Brighter'])
                          for (final p in ['+100', '-100'])
                            '$w • $p% vs average',
                      ],
                      reserveWidth: true,
                      style: theme.textTheme.bodyMedium!.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, box) {
              double x(double shift) =>
                  Resonance.score(shift) / 100 * box.maxWidth;
              final labelRoom = math.max(0.0, box.maxWidth - 120);
              final markerSize = compact ? 14.0 : 18.0;
              // Room for the labels under the bar at any text size.
              final small = theme.textTheme.labelSmall!;
              final line =
                  MediaQuery.textScalerOf(context).scale(small.fontSize ?? 11) *
                  (small.height ?? 1.45);
              return SizedBox(
                height: markerSize + 6 + math.max(16, line),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: 0,
                      right: 0,
                      top: markerSize / 2 - 4,
                      child: Container(
                        height: 8,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(4),
                          gradient: LinearGradient(
                            colors: [
                              Color.alphaBlend(
                                colors.onSurface.withValues(alpha: .55),
                                colors.surface,
                              ),
                              colors.secondary.withValues(alpha: .55),
                              colors.secondary,
                            ],
                          ),
                        ),
                      ),
                    ),
                    for (final (value, label, emphasised) in [
                      (
                        Resonance.typicalMasculine,
                        'Typical masculine',
                        goal == VoiceGoal.masculinize,
                      ),
                      (
                        Resonance.typicalFeminine,
                        'Typical feminine',
                        goal == VoiceGoal.feminize,
                      ),
                    ]) ...[
                      Positioned(
                        left: x(value) - 1,
                        top: markerSize / 2 - 8,
                        child: Container(
                          width: 2,
                          height: 16,
                          color: colors.onSurfaceVariant.withValues(
                            alpha: emphasised ? .9 : .45,
                          ),
                        ),
                      ),
                      // The darker mark's label ends at its mark and the
                      // brighter one starts at its mark, so they never meet.
                      // A meter narrower than a label starts both at 0.
                      Positioned(
                        left: value < 0
                            ? (x(value) - 124).clamp(0.0, labelRoom)
                            : (x(value) + 4).clamp(0.0, labelRoom),
                        width: 120,
                        top: markerSize + 4,
                        child: Text(
                          label,
                          textAlign: value < 0
                              ? TextAlign.right
                              : TextAlign.left,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall!.copyWith(
                            color: colors.onSurfaceVariant.withValues(
                              alpha: emphasised ? 1 : .7,
                            ),
                            fontWeight: emphasised ? FontWeight.w700 : null,
                          ),
                        ),
                      ),
                    ],
                    if (s != null)
                      AnimatedPositioned(
                        duration: reduced
                            ? Duration.zero
                            : const Duration(milliseconds: 350),
                        curve: Curves.easeOutCubic,
                        left: x(s) - markerSize / 2,
                        top: 0,
                        child: Container(
                          width: markerSize,
                          height: markerSize,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: colors.secondary,
                            border: Border.all(color: colors.surface, width: 3),
                            boxShadow: [
                              BoxShadow(
                                color: colors.shadow.withValues(alpha: .25),
                                blurRadius: 4,
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Darker',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall,
                ),
              ),
              Expanded(
                child: Text(
                  'Brighter',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: theme.textTheme.labelSmall,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
