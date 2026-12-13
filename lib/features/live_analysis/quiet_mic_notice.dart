import 'package:material_ui/material_ui.dart';

import '../../app/design_tokens.dart';

/// Offered in Live when the microphone hears sound but never loud enough to
/// pass the silence gate, as on some Android phones. [onChoice] gets true to
/// boost the microphone by [boostDb], false for not now.
class QuietMicNotice extends StatelessWidget {
  const QuietMicNotice({
    super.key,
    required this.boostDb,
    required this.onChoice,
  });
  final double boostDb;
  final ValueChanged<bool> onChoice;

  static const title = 'Can’t hear you?';
  static String body(double boostDb) =>
      'If you’ve been talking and Live still says No voice, this phone’s '
      'microphone is picking you up too quietly. A boost of '
      '+${boostDb.round()} dB raises its level. It won’t change your '
      'readings, only whether they appear.';
  static const settingsHint =
      'You can change this anytime in Settings › Microphone.';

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
                    Icons.mic_none_rounded,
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
              Text(body(boostDb), style: theme.textTheme.bodySmall),
              const SizedBox(height: LabSpace.xs),
              Wrap(
                spacing: LabSpace.sm,
                runSpacing: LabSpace.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton.tonal(
                    onPressed: () => onChoice(true),
                    child: const Text('Boost microphone'),
                  ),
                  TextButton(
                    onPressed: () => onChoice(false),
                    child: const Text('Not now'),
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
