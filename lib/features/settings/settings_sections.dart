import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/analysis_widgets.dart';
import '../../app/design_tokens.dart';
import '../../app/lab_select.dart';
import '../../core/models/analysis_frame.dart' show dspEngineVersion;
import '../../core/models/voice_preferences.dart';
import '../../core/platform/app_icon_service.dart';
import '../../core/platform/app_updates.dart';
import '../../core/storage/input_boost_store.dart';
import '../practice_sessions/practice_settings_screen.dart';
import '../reminders/reminders_screen.dart';
import '../routine/daily_routine.dart';
import '../routine/routine_settings_screen.dart';
import 'app_icon_picker.dart';
import 'legal_screens.dart';
import 'microphone_boost_section.dart';
import 'updates_section.dart';

/// Where the app's source code is published.
final sourceCodeUrl = Uri.parse('https://github.com/Fziyen/Voice_Lab');

/// Opens the source code in the browser, or says why it could not.
Future<void> openSourceCode(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  var opened = false;
  try {
    opened = await launchUrl(
      sourceCodeUrl,
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {}
  if (!opened) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Couldn\'t open a browser. The code is at $sourceCodeUrl',
        ),
      ),
    );
  }
}

/// Settings, most-used first: your range, practice, graphs, then the
/// set-once appearance choices, recordings and app details.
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
    this.onBackup,
    this.onResonanceMeterChanged,
    this.onResonanceTrendChanged,
    this.routineSettings,
    this.inputBoost,
    this.updates,
  });

  /// Looks for new versions (Mac and Windows); null hides it.
  final AppUpdates? updates;

  /// Where a quiet microphone's boost is kept (Android); null hides it.
  final InputBoostStore? inputBoost;

  /// For tests; defaults to the device's saved routine settings.
  final RoutineSettingsStore? routineSettings;
  final VoicePreferences preferences;
  final TextEditingController lower, upper;
  final ValueChanged<VoiceGoal> onGoalChanged;
  final ValueChanged<AppAppearance> onAppearanceChanged;
  final ValueChanged<bool> onFormantsChanged,
      onBandsChanged,
      onSpectrogramChanged;
  final ValueChanged<int>? onGridStepChanged;
  final ValueChanged<bool>? onResonanceMeterChanged;
  final ValueChanged<bool>? onResonanceTrendChanged;

  /// For tests; defaults to the platform channel.
  final AppIconService? appIconService;
  final VoidCallback onApply, onClear, onReferences, onRetry;
  final String? rangeError, saveError;
  final VoidCallback? onIntroduction, onPersonalGoals, onStorage, onBackup;
  Widget _card(List<Widget> children, {EdgeInsets? padding}) => Card(
    clipBehavior: Clip.antiAlias,
    child: Padding(
      // 16 px, like the list rows, so labels line up down the page.
      padding: padding ?? const EdgeInsets.all(LabSpace.lg),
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
        const SizedBox(height: LabSpace.lg),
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
          RoutineSettingsSection(store: routineSettings),
          const Divider(indent: 56),
          _row(
            context,
            icon: Icons.notifications_none_rounded,
            title: 'Practice reminders',
            subtitle: 'Choose the days and times to be reminded',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    RemindersScreen(routineSettings: routineSettings),
              ),
            ),
          ),
          const Divider(indent: 56),
          _row(
            context,
            icon: Icons.menu_book_outlined,
            title: 'Practice sessions',
            subtitle: 'Session goal, passages and pitch bands',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const PracticeSettingsScreen(),
              ),
            ),
          ),
        ]),
        gap,
        const SectionLabel('Graphs'),
        _card([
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
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Show resonance meter'),
            subtitle: const Text(
              'The 0–100 score and darker-to-brighter bar above the resonance graph',
            ),
            value: preferences.showResonanceMeter,
            onChanged: onResonanceMeterChanged,
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Show resonance in History'),
            subtitle: const Text(
              'Your resonance trend and comparison, next to pitch and intonation',
            ),
            value: preferences.showResonanceTrend,
            onChanged: onResonanceTrendChanged,
          ),
        ]),
        if (inputBoost case final store?) MicrophoneBoostSection(store: store),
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
            title: 'Reference recordings',
            subtitle: 'Your private vowel recordings and their microphone',
            onTap: onReferences,
          ),
          const Divider(indent: 56),
          _row(
            context,
            icon: Icons.backup_outlined,
            title: 'Back up & restore',
            subtitle: 'Keep your sessions when you change or reset your device',
            onTap: onBackup,
          ),
        ]),
        if (updates case final updates?) UpdatesSection(updates: updates),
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
          ListTile(
            leading: const Icon(Icons.integration_instructions_outlined),
            title: const Text('Source code'),
            subtitle: const Text('Voice Lab is open source, on GitHub'),
            trailing: const Icon(Icons.open_in_new_rounded),
            onTap: () => openSourceCode(context),
          ),
          const Divider(indent: 56),
          Theme(
            data: theme.copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              // Its own storage key: otherwise its open/closed state collides with the
              // page's scroll position and crashes Settings on rebuild.
              key: const PageStorageKey('settings-technical-details'),
              leading: const Icon(Icons.code_rounded),
              title: const Text('Technical details'),
              subtitle: const AppVersionText(suffix: ' · $dspEngineVersion'),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final line in [
                  'Pitch: YIN on a 50 ms window every 20 ms, 65–600 Hz. Pitches above 600 Hz are reported as unavailable rather than an octave low.',
                  'Intonation (melody): from the cleaned pitch line, in semitones from your own median. Range = 10th–90th percentile spread; movement = semitones travelled per second on a 100 ms contour; a phrase ends at a pause over 250 ms and its ending is the pitch change over its last 300 ms (±1 semitone). Live readings use the last 8 s and need 2 s of voice. On known melodies, range and movement are within 3% through the real engine.',
                  'Pitch line: every 20 ms frame is drawn. A segment starts once two frames agree; a 3-frame median removes isolated octave errors and 25 ms smoothing removes jitter. Jumps over seven semitones need three consistent frames. Gaps up to 600 ms (consonants, a quick breath, a comma) are bridged; longer pauses break the line. Dots mark every frame, or every Nth frame by time when frames are closer than a dot apart.',
                  'Numeric readouts update every 0.5 s and hold the last value for up to 1.5 s during pauses. Stop, clipping and capture loss clear immediately.',
                  'Resonance: formants from the poles of a pitch-adaptive LPC model (5 kHz ceiling), only on voice-like frames. On synthetic voices with known formants, the median error is under 1% for F2 and F3 and about 3% for F1; on 1,668 Hillenbrand (1995) recordings, 93–96% are within 10% of hand-checked values. The meter matches each frame to one of 12 vowel patterns and measures the log-mean shift, with F1 counting less (and less still at higher pitch) because pitch affects it most; frames that fit no vowel are left out. A reading covers the last 3 s. Formants describe sound, not gender or vocal size. Periodicity is an uncalibrated statistic, not a confidence percentage.',
                  'Live input uses the system default microphone.',
                  ?_keyboardShortcuts(),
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

/// The keyboard line for Technical details: phones and tablets leave it out,
/// and a Mac names the Option key, which the shortcuts read as Alt.
String? _keyboardShortcuts() => switch (defaultTargetPlatform) {
  TargetPlatform.android || TargetPlatform.iOS => null,
  TargetPlatform.macOS =>
    'Keyboard: Tab / Shift-Tab move between controls. In recording review, Option-P plays or pauses and Option-Left/Right Arrow seeks 5 seconds.',
  _ =>
    'Keyboard: Tab / Shift+Tab move between controls. In recording review, Alt+P plays or pauses and Alt+Left/Right seeks 5 seconds.',
};
