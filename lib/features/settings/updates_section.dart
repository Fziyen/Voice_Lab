import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/analysis_widgets.dart';
import '../../app/design_tokens.dart';
import '../../core/platform/app_updates.dart';
import 'legal_screens.dart';

/// Updates for the Mac and Windows downloads; other platforms don't show it.
class UpdatesSection extends StatelessWidget {
  const UpdatesSection({super.key, required this.updates});
  final AppUpdates updates;

  Future<void> _check(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    if (await updates.check()) return;
    messenger.showSnackBar(
      const SnackBar(
        content: Text(
          'Couldn’t check for updates. The latest version is at voicelab.site',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: updates,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: LabSpace.xl),
        const SectionLabel('Updates'),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [
                SwitchListTile.adaptive(
                  title: const Text('Check for updates automatically'),
                  subtitle: const Text(
                    'Goes online once a day, when Voice Lab opens. Your '
                    'recordings stay on this computer.',
                  ),
                  value: updates.automatic,
                  onChanged: (v) => unawaited(updates.setAutomatic(v)),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.system_update_alt_rounded),
                  title: const Text('Check for updates now'),
                  subtitle: const AppVersionText(),
                  onTap: () => unawaited(_check(context)),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
