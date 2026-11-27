import 'package:flutter/material.dart';
import '../../app/analysis_widgets.dart';
import '../../core/models/voice_preferences.dart';
import '../live_analysis/pitch_bands.dart';

class VoiceGoalScreen extends StatefulWidget {
  const VoiceGoalScreen({super.key, required this.onContinue});
  final Future<void> Function(VoiceGoal goal) onContinue;
  @override
  State<VoiceGoalScreen> createState() => _VoiceGoalScreenState();
}

class _VoiceGoalScreenState extends State<VoiceGoalScreen> {
  VoiceGoal? goal;
  bool saving = false;
  String? error;
  Future<void> continueWithGoal() async {
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.onContinue(goal!);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Could not save your choice. Please try again.');
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 24),
                Text(
                  'Your voice, your direction',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 12),
                const Text(
                  'What would you like to explore? Choose a starting pitch range. You can change it any time.',
                ),
                const SizedBox(height: 24),
                for (final option in VoiceGoal.values) ...[
                  Card(
                    color: goal == option
                        ? PitchBands.goalColor(
                            option,
                            Theme.of(context).colorScheme,
                          ).withValues(alpha: .15)
                        : null,
                    child: ListTile(
                      enabled: !saving,
                      onTap: () => setState(() => goal = option),
                      leading: Icon(
                        goal == option
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        color: PitchBands.goalColor(
                          option,
                          Theme.of(context).colorScheme,
                        ),
                      ),
                      title: Text(option.label),
                      subtitle: Text(
                        option.lower == null
                            ? 'No preset target'
                            : 'Starting range: ${option.lower!.toInt()}–${option.upper!.toInt()} Hz',
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                const SizedBox(height: 12),
                const InfoNote(
                  text:
                      'These are editable pitch guides, not a gender assessment. Pitch is one part of voice; resonance and expression matter too. Stay comfortable.',
                ),
                const SizedBox(height: 16),
                const Text(
                  'Your choice stays on this device. No microphone is used during setup.',
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: goal == null || saving ? null : continueWithGoal,
                  child: Text(saving ? 'Saving…' : 'Continue'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
