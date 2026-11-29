import 'package:flutter/material.dart';
import 'legal_screens.dart';
import 'app_icon_picker.dart';
import '../../core/platform/app_icon_service.dart';
import '../../app/lab_select.dart';
import '../practice_sessions/practice_settings_screen.dart';
import '../reminders/reminders_screen.dart';
import '../../core/models/analysis_frame.dart' show dspEngineVersion;
import '../../app/analysis_widgets.dart';
import '../../app/design_tokens.dart';
import '../../core/models/voice_preferences.dart';

class SettingsSections extends StatelessWidget {
  const SettingsSections({
    super.key,
    required this.appearance,
    required this.onAppearanceChanged,
    required this.onReferences,
  });
  final AppAppearance appearance;
  final ValueChanged<AppAppearance> onAppearanceChanged;
  final VoidCallback onReferences;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      LabCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PanelHeading(
              title: 'Appearance',
              icon: Icons.palette_outlined,
            ),
            const SizedBox(height: LabSpace.lg),
            LabSelect<AppAppearance>(
              label: 'Theme',
              value: appearance,
              options: const [
                (AppAppearance.system, 'System theme'),
                (AppAppearance.light, 'Light theme'),
                (AppAppearance.dark, 'Dark theme'),
                (AppAppearance.amoled, 'AMOLED black'),
              ],
              onChanged: onAppearanceChanged,
            ),
            const SizedBox(height: LabSpace.md),
            const Text(
              'System follows your device. Reduced-motion preferences turn off theme and navigation animations.',
            ),
          ],
        ),
      ),
      const SizedBox(height: LabSpace.lg),
      LabCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PanelHeading(
              title: 'Audio and analysis',
              icon: Icons.mic_none_rounded,
            ),
            const SizedBox(height: LabSpace.md),
            const Text(
              'Live input: system default requested. Actual hardware route and rate are not independently observed.',
            ),
            const SizedBox(height: LabSpace.md),
            const Text(
              'Native pitch analysis: minimum 65 Hz / maximum 600 Hz. These limits are fixed; your personal target and graph scale do not change them.',
            ),
            const SizedBox(height: LabSpace.md),
            const Text(
              'Formant ceiling: 5 kHz. Live LPC settings are fixed. Periodicity is an uncalibrated algorithm statistic, not a confidence percentage.',
            ),
            const SizedBox(height: LabSpace.md),
            OutlinedButton.icon(
              onPressed: onReferences,
              icon: const Icon(Icons.settings_voice_outlined),
              label: const Text('Configure reference microphone'),
            ),
            const SizedBox(height: LabSpace.sm),
            const Text(
              'Input selection is available in consented reference capture on supported adapters. Live input selection is not yet exposed.',
            ),
          ],
        ),
      ),
      const SizedBox(height: LabSpace.lg),
    ],
  );
}

class PrivacySettings extends StatelessWidget {
  const PrivacySettings({super.key, required this.onReferences});
  final VoidCallback onReferences;
  @override
  Widget build(BuildContext context) => LabCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const PanelHeading(
          title: 'Privacy and local recordings',
          icon: Icons.shield_outlined,
        ),
        const SizedBox(height: LabSpace.md),
        const Text(
          'The one-time setup covers microphone use and local recordings. Voice Lab does not upload audio or use it for advertising, analytics or model training. Start begins capture; Stop releases the microphone. Save keeps a recording and Delete removes it. Device backups may include local files.',
        ),
        const SizedBox(height: LabSpace.md),
        OutlinedButton(
          onPressed: onReferences,
          child: const Text('Manage or delete local references'),
        ),
        const SizedBox(height: LabSpace.sm),
        const Text(
          'Delete controls are inside the reference manager. Saved practice sessions can be deleted in History. Validated baseline storage remains unavailable.',
        ),
      ],
    ),
  );
}

/// Presentation only; the existing workspace owns edits, validation and saves.
class VoiceSettingsScreen extends StatelessWidget {
  const VoiceSettingsScreen({
    super.key,
    required this.preferences,
    required this.lower,
    required this.upper,
    required this.onGoalChanged,
    required this.onAppearanceChanged,
    required this.onApply,
    required this.onClear,
    required this.onFormantsChanged,
    required this.onBandsChanged,
    required this.onSpectrogramChanged,
    required this.onReferences,
    required this.onRetry,
    this.onGridStepChanged,
    this.appIconService,
    this.rangeError,
    this.saveError,
    this.onIntroduction,
    this.onPersonalGoals,
    this.onStorage,
  });
  final VoicePreferences preferences;
  final TextEditingController lower, upper;
  final ValueChanged<VoiceGoal> onGoalChanged;
  final ValueChanged<AppAppearance> onAppearanceChanged;
  final ValueChanged<bool> onFormantsChanged,
      onBandsChanged,
      onSpectrogramChanged;
  final ValueChanged<int>? onGridStepChanged;

  /// For tests; defaults to the platform channel.
  final AppIconService? appIconService;
  final VoidCallback onApply, onClear, onReferences, onRetry;
  final String? rangeError, saveError;
  final VoidCallback? onIntroduction, onPersonalGoals, onStorage;
  Widget _card(List<Widget> children, {EdgeInsets? padding}) => Card(
    clipBehavior: Clip.antiAlias,
    child: Padding(
      padding: padding ?? const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );

  Widget _row(
    BuildContext context, {
    required IconData icon,
    required String title,
    String? subtitle,
    VoidCallback? onTap,
    Color? color,
  }) => ListTile(
    leading: Icon(icon, color: color),
    title: Text(title),
    subtitle: subtitle == null ? null : Text(subtitle),
    trailing: const Icon(Icons.chevron_right_rounded),
    onTap: onTap,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final error = TextStyle(color: theme.colorScheme.error);
    const gap = SizedBox(height: LabSpace.xl);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: LabSpace.sm),
        Semantics(
          header: true,
          child: Text('Settings', style: theme.textTheme.headlineMedium),
        ),
        const SizedBox(height: LabSpace.xl),
        const SectionLabel('Your pitch range'),
        _card([
          LabSelect<VoiceGoal>(
            label: 'Voice direction',
            value: preferences.goal,
            options: [for (final v in VoiceGoal.values) (v, v.label)],
            onChanged: onGoalChanged,
          ),
          const SizedBox(height: LabSpace.sm),
          Text(
            'This sets a starting range you can adjust. Pitch alone doesn\'t determine how a voice is heard.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: LabSpace.lg),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: lower,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Lower Hz'),
                ),
              ),
              const SizedBox(width: LabSpace.md),
              Expanded(
                child: TextField(
                  controller: upper,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Upper Hz'),
                  onSubmitted: (_) => onApply(),
                ),
              ),
            ],
          ),
          const SizedBox(height: LabSpace.md),
          Wrap(
            spacing: LabSpace.sm,
            runSpacing: LabSpace.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton(
                onPressed: onApply,
                child: const Text('Apply range'),
              ),
              TextButton(onPressed: onClear, child: const Text('Clear range')),
            ],
          ),
          if (rangeError != null) ...[
            const SizedBox(height: LabSpace.sm),
            Text(rangeError!, style: error),
          ],
          const SizedBox(height: LabSpace.sm),
          Text(
            preferences.lower == null
                ? 'No range set. Your goals are yours to choose.'
                : 'Current range: ${preferences.lower!.toStringAsFixed(0)}–${preferences.upper!.toStringAsFixed(0)} Hz',
            style: theme.textTheme.bodySmall,
          ),
        ]),
        gap,
        const SectionLabel('Appearance'),
        _card([
          LabSelect<AppAppearance>(
            label: 'Theme',
            value: preferences.appearance,
            options: const [
              (AppAppearance.system, 'System theme'),
              (AppAppearance.light, 'Light theme'),
              (AppAppearance.dark, 'Dark theme'),
              (AppAppearance.amoled, 'AMOLED black'),
            ],
            onChanged: onAppearanceChanged,
          ),
          const SizedBox(height: LabSpace.lg),
          AppIconPicker(service: appIconService),
          const SizedBox(height: LabSpace.lg),
          LabSelect<int>(
            label: 'Pitch graph lines',
            value: preferences.pitchGridStep,
            options: [
              for (final s in VoicePreferences.gridStepChoices)
                (s, 'Every $s Hz'),
            ],
            onChanged: (v) => onGridStepChanged?.call(v),
          ),
          const SizedBox(height: LabSpace.xs),
          Text(
            'For full-screen pitch graphs. Small graphs use a line every 100 Hz.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: LabSpace.sm),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Show pitch reference bands'),
            subtitle: const Text('Coloured lower, middle and higher guides'),
            value: preferences.showPitchBands,
            onChanged: onBandsChanged,
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Show live spectrogram'),
            subtitle: const Text('Your sound across frequencies, in Live'),
            value: preferences.showSpectrogram,
            onChanged: onSpectrogramChanged,
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Show formant tracks'),
            subtitle: const Text('Formant dots over the spectrogram'),
            value: preferences.showFormants,
            onChanged: onFormantsChanged,
          ),
          if (saveError != null) ...[
            const SizedBox(height: LabSpace.sm),
            Text(saveError!, style: error),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: onRetry,
                child: const Text('Retry saving'),
              ),
            ),
          ],
        ]),
        gap,
        const SectionLabel('Practice'),
        _card(padding: const EdgeInsets.symmetric(vertical: 6), [
          _row(
            context,
            icon: Icons.flag_outlined,
            title: 'Personal practice goals',
            subtitle: preferences.practiceGoals.isEmpty
                ? 'Choose what you want to work on'
                : preferences.practiceGoals.map((g) => g.label).join(' · '),
            onTap: onPersonalGoals,
          ),
          const Divider(indent: 56),
          _row(
            context,
            icon: Icons.notifications_none_rounded,
            title: 'Practice reminders',
            subtitle: 'Choose the days and times to be reminded',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const RemindersScreen()),
            ),
          ),
          const Divider(indent: 56),
          _row(
            context,
            icon: Icons.menu_book_outlined,
            title: 'Reading text & pitch bands',
            subtitle: 'Change the passage and where the bands sit',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const PracticeSettingsScreen(),
              ),
            ),
          ),
        ]),
        gap,
        const SectionLabel('Recordings & privacy'),
        _card(padding: const EdgeInsets.symmetric(vertical: 6), [
          _row(
            context,
            icon: Icons.folder_outlined,
            title: 'Manage practice recordings',
            subtitle: 'Saved sessions and unfinished drafts',
            onTap: onStorage,
          ),
          const Divider(indent: 56),
          _row(
            context,
            icon: Icons.graphic_eq_rounded,
            title: 'Manage or delete local references',
            subtitle: 'Your private vowel recordings',
            onTap: onReferences,
          ),
          const Divider(indent: 56),
          _row(
            context,
            icon: Icons.settings_voice_outlined,
            title: 'Configure reference microphone',
            subtitle: 'Pick an input for reference recordings',
            onTap: onReferences,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: Text(
              'Voice Lab never uploads audio or uses it for ads, analytics or training. '
              'Live analysis is never saved; practice recordings stay until you delete them. '
              'Device backups may include local files.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        ]),
        gap,
        const SectionLabel('About'),
        _card(padding: const EdgeInsets.symmetric(vertical: 6), [
          ListTile(
            leading: const Icon(Icons.replay_rounded),
            title: const Text('Reopen introduction'),
            onTap: onIntroduction,
          ),
          const Divider(indent: 56),
          _row(
            context,
            icon: Icons.privacy_tip_outlined,
            title: 'Privacy policy',
            subtitle: 'Nothing is collected; recordings stay on this device',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const PrivacyPolicyScreen(),
              ),
            ),
          ),
          const Divider(indent: 56),
          _row(
            context,
            icon: Icons.description_outlined,
            title: 'Licenses',
            subtitle: appLegalese,
            onTap: () => showOpenSourceLicenses(context),
          ),
          const Divider(indent: 56),
          Theme(
            data: theme.copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              leading: const Icon(Icons.code_rounded),
              title: const Text('Technical details'),
              subtitle: AppVersionText(suffix: ' · $dspEngineVersion'),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final line in const [
                  'Pitch: YIN on a 50 ms window every 20 ms, 65–600 Hz. Pitches above 600 Hz are reported as unavailable rather than an octave low.',
                  'Pitch line: every 20 ms frame is drawn. A segment starts once two frames agree; a 3-frame median removes isolated octave errors and 25 ms smoothing removes jitter. Jumps over seven semitones need three consistent frames. Gaps up to 600 ms (consonants, a quick breath, a comma) are bridged; longer pauses break the line. Dots mark every frame, or every Nth frame by time when frames are closer than a dot apart.',
                  'Numeric readouts update every 0.5 s and hold the last value for up to 1.5 s during pauses. Stop, clipping and capture loss clear immediately.',
                  'Resonance: formants from the poles of a pitch-adaptive LPC model (5 kHz ceiling), only on voice-like frames. Validated on 1,668 Hillenbrand (1995) recordings: 90–98% within 10% of hand-checked values. The meter is a vowel-normalised log-mean shift (12 vowel templates), median of the last 3 s. Formants describe sound, not gender or vocal size. Periodicity is an uncalibrated statistic, not a confidence percentage.',
                  'Live input uses the system default microphone.',
                  'Keyboard: Tab / Shift+Tab move between controls. In recording review, Alt+P plays or pauses and Alt+Left/Right seeks 15 seconds.',
                ]) ...[
                  Text(line, style: theme.textTheme.bodySmall),
                  const SizedBox(height: LabSpace.sm),
                ],
              ],
            ),
          ),
        ]),
      ],
    );
  }
}
