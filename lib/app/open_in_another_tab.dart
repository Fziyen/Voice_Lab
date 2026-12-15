import 'package:material_ui/material_ui.dart';

import 'voice_lab_theme.dart';

/// The web version, when Voice Lab is already open in another tab of this
/// browser: only one tab may use the stored recordings at a time.
class OpenInAnotherTabApp extends StatelessWidget {
  const OpenInAnotherTabApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Voice Lab',
    debugShowCheckedModeBanner: false,
    theme: VoiceLabTheme.light,
    darkTheme: VoiceLabTheme.dark,
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Voice Lab is open in another tab',
                    style: Theme.of(context).textTheme.titleLarge,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Your recordings can only be used in one tab at a time. '
                    'Switch to that tab, or close it and reload this one.',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
