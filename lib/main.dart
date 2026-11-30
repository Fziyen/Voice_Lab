import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'features/reminders/reminder_service.dart';
import 'features/practice_sessions/session_repository.dart';
import 'app/voice_lab_theme.dart';
import 'core/models/voice_preferences.dart';
import 'core/audio/microphone_permission_service.dart';
import 'core/storage/voice_preferences_store.dart';
import 'features/onboarding/introduction_screen.dart';
import 'features/live_analysis/live_analysis_controller.dart';
import 'app/voice_lab_shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  registerBundledLicenses();
  runApp(const VoiceLabApp());
  // Reminders never delay or block the first frame.
  unawaited(Reminders.instance.start());
}

/// Licences of bundled third-party work that isn't a Dart package (those
/// are listed automatically), shown under Settings → Licenses.
void registerBundledLicenses() {
  LicenseRegistry.addLicense(() async* {
    for (final (name, asset) in const [
      ('DM Serif Display (font)', 'assets/fonts/OFL-DMSerifDisplay.txt'),
      ('Monocypher (encryption)', 'assets/legal/MONOCYPHER_LICENCE.md'),
    ]) {
      yield LicenseEntryWithLineBreaks([
        name,
      ], await rootBundle.loadString(asset));
    }
  });
}

class VoiceLabApp extends StatefulWidget {
  const VoiceLabApp({
    super.key,
    this.preferencesStore,
    this.controller,
    this.sessionRepository,
    this.microphonePermission,
  });
  final VoicePreferencesStore? preferencesStore;
  final LiveAnalysisController? controller;
  final SessionRepository? sessionRepository;
  final MicrophonePermissionService? microphonePermission;
  @override
  State<VoiceLabApp> createState() => _VoiceLabAppState();
}

class _VoiceLabAppState extends State<VoiceLabApp> with WidgetsBindingObserver {
  late final store = widget.preferencesStore ?? LocalVoicePreferencesStore();
  VoicePreferences? preferences;
  String? error;
  Future<void> pendingSave = Future.value();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
  }

  Future<void> load() async {
    setState(() => error = null);
    try {
      final loaded = await store.load();
      if (mounted) setState(() => preferences = loaded);
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'Could not load your preferences. Retry to keep your saved choices.',
        );
      }
    }
  }

  Future<void> restorePreferences() async {
    final confirmed = await showDialog<bool>(
      context: navigatorKey.currentContext!,
      builder: (context) => AlertDialog(
        title: const Text('Restore app preferences?'),
        content: const Text(
          'This resets appearance, personal goals, pitch target and live display preferences. Practice text and recordings are kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final defaults = VoicePreferences(
        onboardingComplete: preferences?.onboardingComplete ?? false,
        audioConsentVersion: preferences?.audioConsentVersion ?? 0,
        audioConsentAcceptedAt: preferences?.audioConsentAcceptedAt,
      );
      await save(defaults);
      if (mounted) {
        setState(() {
          preferences = defaults;
          error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Could not restore your preferences. Please retry.',
        );
      }
    }
  }

  final navigatorKey = GlobalKey<NavigatorState>();
  Future<void> save(VoicePreferences value) {
    // Preserve user action order even if the OS store is slow or a write fails.
    final next = pendingSave
        .catchError((Object _) {})
        .then((_) => store.save(value));
    pendingSave = next;
    return next;
  }

  Future<void> complete(VoicePreferences selected) async {
    if (!selected.hasAudioConsent) {
      throw StateError('First-run local audio agreement is required');
    }
    await save(selected);
    if (mounted) setState(() => preferences = selected);
  }

  Future<void> updatePreferences(VoicePreferences value) {
    setState(
      () => preferences = value,
    ); // Applied even when local saving fails.
    return save(value);
  }

  @override
  void didChangeAccessibilityFeatures() => setState(() {});

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // A new day, a time-zone change or practice elsewhere: keep reminders
    // current. Does nothing until reminders have started.
    if (state == AppLifecycleState.resumed) {
      unawaited(Reminders.instance.refresh());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Voice Lab',
    navigatorKey: navigatorKey,
    debugShowCheckedModeBanner: false,
    theme: VoiceLabTheme.light,
    darkTheme: preferences?.appearance == AppAppearance.amoled
        ? VoiceLabTheme.amoled
        : VoiceLabTheme.dark,
    highContrastTheme: VoiceLabTheme.highContrastLight,
    highContrastDarkTheme: preferences?.appearance == AppAppearance.amoled
        ? VoiceLabTheme.highContrastAmoled
        : VoiceLabTheme.highContrastDark,
    themeMode: switch (preferences?.appearance ?? AppAppearance.system) {
      AppAppearance.system => ThemeMode.system,
      AppAppearance.light => ThemeMode.light,
      AppAppearance.dark || AppAppearance.amoled => ThemeMode.dark,
    },
    themeAnimationDuration:
        WidgetsBinding
            .instance
            .platformDispatcher
            .accessibilityFeatures
            .disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 180),
    home: preferences == null
        ? Scaffold(
            body: Center(
              child: error == null
                  ? const CircularProgressIndicator()
                  : Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(error!),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: load,
                            child: const Text('Retry'),
                          ),
                          TextButton(
                            onPressed: restorePreferences,
                            child: const Text('Restore app preferences'),
                          ),
                        ],
                      ),
                    ),
            ),
          )
        : !preferences!.onboardingComplete || !preferences!.hasAudioConsent
        ? IntroductionScreen(
            initial: preferences!,
            onComplete: complete,
            microphonePermission: widget.microphonePermission,
          )
        : VoiceLabShell(
            controller: widget.controller,
            sessionRepository: widget.sessionRepository,
            preferences: preferences!,
            onPreferencesChanged: updatePreferences,
          ),
  );
}
