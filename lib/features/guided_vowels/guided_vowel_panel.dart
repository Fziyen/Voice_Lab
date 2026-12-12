import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/analysis_widgets.dart';
import '../../app/design_tokens.dart';
import '../../app/paced_readout.dart';
import '../../app/stable_analysis_text.dart';
import '../../core/models/analysis_frame.dart';
import '../../core/models/baseline_quality_gate.dart';
import '../../core/models/formant_window_gate.dart';

class GuidedVowelPanel extends StatefulWidget {
  const GuidedVowelPanel({
    super.key,
    required this.frame,
    this.onCollectReference,
    this.onVowelChanged,
  });
  final AnalysisFrame? frame;
  final ValueChanged<String>? onCollectReference;
  final ValueChanged<String>? onVowelChanged;
  @override
  State<GuidedVowelPanel> createState() => _GuidedVowelPanelState();
}

class _GuidedVowelPanelState extends State<GuidedVowelPanel> {
  final gate = FormantWindowGate();
  final baselineGate = BaselineQualityGate();
  void addFrame(AnalysisFrame? frame) {
    gate.add(frame);
    baselineGate.add(
      frame,
      analysisKey: '$dspEngineVersion/ceiling5000/order0/window50/$vowel',
    );
  }

  String vowel = 'a';
  int selectionTime = -1;
  @override
  void initState() {
    super.initState();
    addFrame(widget.frame);
  }

  @override
  void didUpdateWidget(covariant GuidedVowelPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.frame == null) {
      selectionTime = -1;
      gate.reset();
      baselineGate.reset();
    } else if (widget.frame!.timestampUs > selectionTime) {
      addFrame(widget.frame);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final frame = widget.frame;
    final formants = frame != null && frame.timestampUs > selectionTime
        ? frame.formants
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PanelHeading(
          title: 'Guided Vowel',
          icon: Icons.spa_outlined,
          accent: colors.secondary,
        ),
        const SizedBox(height: LabSpace.sm),
        Text(
          'Choose a vowel and sustain it comfortably. Compare the same vowel only. Stop if you feel discomfort.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: LabSpace.lg),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<String>(
            expandedInsets: EdgeInsets.zero,
            segments: const [
              ButtonSegment(value: 'a', label: Text('/a/')),
              ButtonSegment(value: 'i', label: Text('/i/')),
              ButtonSegment(value: 'u', label: Text('/u/')),
            ],
            style: SegmentedButton.styleFrom(
              minimumSize: const Size(48, 56),
              selectedBackgroundColor: colors.secondary.withValues(alpha: .16),
              selectedForegroundColor: colors.secondary,
              textStyle: Theme.of(context).textTheme.titleLarge!.copyWith(
                fontSize: 20,
                fontWeight: FontWeight.w600,
              ),
              side: BorderSide(color: colors.outlineVariant),
            ),
            selected: {vowel},
            onSelectionChanged: (values) => setState(() {
              vowel = values.first;
              widget.onVowelChanged?.call(vowel);
              selectionTime = widget.frame?.timestampUs ?? -1;
              gate.reset();
              baselineGate.reset();
            }),
          ),
        ),
        const SizedBox(height: LabSpace.lg),
        StableAnalysisText(
          'Selected /$vowel/ • ${formants == null ? 'Waiting for supported estimates' : 'Measured'}',
          sizingTexts: ['Selected /$vowel/ • Waiting for supported estimates'],
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        FormantValues(
          formants: formants,
          expireMissing: frame?.silent == true || frame?.f0 == null,
          retainMissing:
              frame != null &&
              frame.timestampUs > selectionTime &&
              !frame.clipped,
        ),
        const SizedBox(height: LabSpace.lg),
        // Full width, like the formant tiles above it.
        Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: colors.surfaceContainer,
            border: Border.all(color: colors.outlineVariant),
            borderRadius: BorderRadius.circular(LabRadius.control),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Estimate steadiness',
                  style: Theme.of(
                    context,
                  ).textTheme.labelMedium!.copyWith(color: colors.secondary),
                ),
                const SizedBox(height: 6),
                // Fixed space for the longest state, so the page doesn't move.
                StableAnalysisText(
                  gate.label,
                  sizingTexts: const [
                    'Unavailable',
                    'Collecting a one-second window',
                    'Estimates vary across this window',
                    'Estimates are steady across this window',
                  ],
                ),
                const SizedBox(height: 4),
                StableAnalysisText(
                  gate.snapshots > 0
                      ? '${gate.spanMs} ms observed • ${gate.snapshots} display snapshots'
                      : '',
                  sizingTexts: const [
                    '9999 ms observed • 999 display snapshots',
                  ],
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        const InfoNote(
          text:
              'Steady estimates can still be inaccurate. This check does not establish formant quality.',
        ),
        const SizedBox(height: LabSpace.lg),
        if (widget.onCollectReference != null) ...[
          OutlinedButton.icon(
            onPressed: () => widget.onCollectReference!(vowel),
            icon: const Icon(Icons.mic_none),
            label: const Text('Collect reference samples'),
          ),
          const SizedBox(height: LabSpace.sm),
          Text(
            'Optional, consented local recordings for independent validation. Live analysis stops before opening the recorder.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: LabSpace.lg),
        ],
        Text(
          'Baseline check (research)',
          style: Theme.of(context).textTheme.labelMedium,
        ),
        const SizedBox(height: 6),
        StableAnalysisText(
          baselineGate.label,
          sizingTexts: const [
            'Need supported voiced formants',
            'Need a more periodic signal',
            'Input level outside the research window',
            'Wide harmonic spacing relative to F1 — research check withheld',
            'Collecting a two-second research window',
            'Formant estimates vary across this window',
            'Candidate window — accuracy still unvalidated',
          ],
        ),
        StableAnalysisText(
          baselineGate.snapshots > 0
              ? '${baselineGate.spanMs} ms • ${baselineGate.snapshots} snapshots'
              : '',
          sizingTexts: const ['9999 ms • 999 snapshots'],
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        const SizedBox(
          width: double.infinity,
          child: FilledButton(onPressed: null, child: Text('Save my baseline')),
        ),
        const SizedBox(height: 10),
        Text(
          'Baseline saving needs further validation. It is unavailable, and no baseline is stored.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 10),
        const InfoNote(
          text:
              'Reference measurements and differences are unavailable until a same-vowel baseline quality gate has been validated. Saved reference recordings do not automatically become baselines.',
        ),
      ],
    );
  }
}

class FormantValues extends StatelessWidget {
  const FormantValues({
    super.key,
    required this.formants,
    this.retainMissing = false,
    this.expireMissing = true,
  });
  final bool retainMissing, expireMissing;
  final List<double>? formants;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final colors = Theme.of(context).colorScheme;
      final values = formants;
      final supported =
          values != null &&
          values.length == 3 &&
          values.every((f) => f.isFinite && f > 0 && f <= 5000) &&
          values[0] < values[1] &&
          values[1] < values[2];
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final columns = (constraints.maxWidth / (90 * math.max(1, scale)))
          .floor()
          .clamp(1, 3);
      final width = (constraints.maxWidth - (columns - 1) * 10) / columns;
      return PacedReadout<List<double>>(
        value: supported ? values : null,
        retainMissing: retainMissing && values == null,
        expireMissing: expireMissing,
        builder: (context, displayed) => Wrap(
          spacing: 10,
          runSpacing: 10,
          children: List.generate(
            3,
            (i) => SizedBox(
              width: width,
              child: Semantics(
                label: 'Estimated formant ${i + 1}',
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surfaceContainer,
                    border: Border.all(color: colors.outlineVariant),
                    borderRadius: BorderRadius.circular(LabRadius.control),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'F${i + 1}',
                          style: Theme.of(context).textTheme.labelMedium!
                              .copyWith(color: colors.onSurfaceVariant),
                        ),
                        const SizedBox(height: 6),
                        StableAnalysisText(
                          displayed == null
                              ? '—'
                              : '${displayed[i].toStringAsFixed(0)} Hz',
                          sizingTexts: const ['5000 Hz'],
                          style: Theme.of(context).textTheme.titleLarge!
                              .copyWith(
                                fontSize: 21,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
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
    },
  );
}
