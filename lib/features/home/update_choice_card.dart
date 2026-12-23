import 'package:material_ui/material_ui.dart';

import '../../app/design_tokens.dart';

/// Asks once, on a Mac or PC, whether Voice Lab may look for updates.
class UpdateChoiceCard extends StatelessWidget {
  const UpdateChoiceCard({super.key, required this.onChoice});

  /// True to look for updates automatically, false to leave it off.
  final ValueChanged<bool> onChoice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.system_update_alt_rounded,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: LabSpace.md),
                Expanded(
                  child: Text(
                    'Check for updates automatically?',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: LabSpace.sm),
            Text(
              'Voice Lab would go online once a day, when you open it, to see '
              'if there’s a new version. Your recordings stay on this computer, '
              'and you choose when to install.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: LabSpace.md),
            Wrap(
              spacing: LabSpace.sm,
              runSpacing: LabSpace.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.tonal(
                  onPressed: () => onChoice(true),
                  child: const Text('Check automatically'),
                ),
                TextButton(
                  onPressed: () => onChoice(false),
                  child: const Text('No thanks'),
                ),
              ],
            ),
            const SizedBox(height: LabSpace.xs),
            Text(
              'You can change this anytime in Settings › Updates.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
