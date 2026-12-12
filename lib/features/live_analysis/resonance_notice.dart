import 'package:material_ui/material_ui.dart';

import '../../app/design_tokens.dart';

/// First-time note above the resonance meter: what the reading is (an
/// estimate, best for comparing your own practice), and whether to keep it.
/// [onChoice] gets true to keep the meter, false to hide it.
class ResonanceNotice extends StatelessWidget {
  const ResonanceNotice({super.key, required this.onChoice});
  final ValueChanged<bool> onChoice;

  static const title = 'About the resonance meter';
  static const body =
      'It’s an estimate worked out from your formants, so treat it as a '
      'guide rather than an exact measurement. A reading can be a few points '
      'off, more so with a higher voice, a noisy room or a different '
      'microphone, and big pitch changes can nudge it. It’s most useful for '
      'comparing your own practice, recorded the same way. It describes '
      'sound, not gender.';
  static const settingsHint =
      'You can change this anytime in Settings › Graphs.';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.secondaryContainer.withValues(alpha: .45),
          border: Border.all(color: scheme.outlineVariant),
          borderRadius: BorderRadius.circular(LabRadius.panel),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            LabSpace.md,
            LabSpace.md,
            LabSpace.md,
            LabSpace.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 18,
                    color: scheme.onSecondaryContainer,
                  ),
                  const SizedBox(width: LabSpace.sm),
                  Expanded(
                    child: Text(
                      title,
                      style: theme.textTheme.titleSmall,
                      semanticsLabel: title,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: LabSpace.sm),
              Text(body, style: theme.textTheme.bodySmall),
              const SizedBox(height: LabSpace.sm),
              Text(
                'Keep showing the meter?',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: LabSpace.xs),
              Wrap(
                spacing: LabSpace.sm,
                runSpacing: LabSpace.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton.tonal(
                    onPressed: () => onChoice(true),
                    child: const Text('Keep it'),
                  ),
                  TextButton(
                    onPressed: () => onChoice(false),
                    child: const Text('Hide it'),
                  ),
                ],
              ),
              Text(
                settingsHint,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Confirms hiding the meter and says where to bring it back.
void showResonanceHidden(BuildContext context) {
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    const SnackBar(
      content: Text(
        'Resonance meter hidden. Turn it back on in Settings › Graphs.',
      ),
    ),
  );
}
