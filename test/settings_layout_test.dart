// Settings put the most-used options first, and the resonance meter can be
// hidden.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/analysis_widgets.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/core/models/voice_preferences.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_screen.dart';
import 'package:voice_trainer/features/live_analysis/resonance_meter.dart';
import 'package:voice_trainer/features/practice_sessions/session_graphs.dart';
import 'package:voice_trainer/features/settings/settings_sections.dart';
import 'layout_jitter_test.dart' show LiveSource, prefs;

void main() {
  Future<void> pumpSettings(
    WidgetTester tester, {
    VoicePreferences preferences = const VoicePreferences(
      onboardingComplete: true,
    ),
    ValueChanged<bool>? onMeter,
  }) async {
    final lower = TextEditingController(), upper = TextEditingController();
    addTearDown(lower.dispose);
    addTearDown(upper.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: VoiceLabTheme.light,
        home: Scaffold(
          body: SingleChildScrollView(
            child: VoiceSettingsScreen(
              preferences: preferences,
              lower: lower,
              upper: upper,
              onGoalChanged: (_) {},
              onAppearanceChanged: (_) {},
              onApply: () {},
              onClear: () {},
              onFormantsChanged: (_) {},
              onBandsChanged: (_) {},
              onSpectrogramChanged: (_) {},
              onReferences: () {},
              onRetry: () {},
              onResonanceMeterChanged: onMeter,
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('sections run from most used to set-once', (tester) async {
    await pumpSettings(tester);
    final order = [
      'Your pitch range',
      'Practice',
      'Graphs',
      'Appearance',
      'Recordings & privacy',
      'About',
    ];
    Finder section(String t) =>
        find.byWidgetPredicate((w) => w is SectionLabel && w.text == t);
    final tops = [for (final t in order) tester.getTopLeft(section(t)).dy];
    for (var i = 1; i < tops.length; i++) {
      expect(tops[i], greaterThan(tops[i - 1]), reason: order[i]);
    }
    // Graph options live under Graphs, not Appearance.
    final graphs = tester.getTopLeft(section('Graphs')).dy;
    final appearance = tester.getTopLeft(section('Appearance')).dy;
    for (final label in [
      'Show pitch reference bands',
      'Show live spectrogram',
      'Show formant tracks',
      'Show resonance meter',
    ]) {
      final y = tester.getTopLeft(find.text(label)).dy;
      expect(y, inExclusiveRange(graphs, appearance), reason: label);
    }
    // The privacy paragraph is gone; one row for reference recordings.
    expect(find.textContaining('never uploads audio'), findsNothing);
    expect(find.textContaining('Device backups may include'), findsNothing);
    expect(find.text('Reference recordings'), findsOneWidget);
    expect(find.text('Configure reference microphone'), findsNothing);
  });

  testWidgets('the resonance meter switch reports changes', (tester) async {
    bool? shown;
    await pumpSettings(tester, onMeter: (v) => shown = v);
    final tile = find.widgetWithText(SwitchListTile, 'Show resonance meter');
    await tester.ensureVisible(tile);
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);
    await tester.tap(tile);
    await tester.pump();
    expect(shown, isFalse);
  });

  test('the choice is saved, and older saves keep the meter', () {
    const hidden = VoicePreferences(
      onboardingComplete: true,
      showResonanceMeter: false,
    );
    expect(
      VoicePreferences.decode(hidden.encode()).showResonanceMeter,
      isFalse,
    );
    expect(hidden.withGridStep(25).showResonanceMeter, isFalse);
    expect(hidden.withGoals(const []).showResonanceMeter, isFalse);
    expect(
      hidden.withAudioConsent(DateTime.utc(2026)).showResonanceMeter,
      isFalse,
    );
    final old = hidden.encode().replaceAll(',"resonanceMeter":false', '');
    expect(old, isNot(contains('resonanceMeter')));
    expect(VoicePreferences.decode(old).showResonanceMeter, isTrue);
    expect(
      () => VoicePreferences.decode(
        hidden.encode().replaceAll(
          '"resonanceMeter":false',
          '"resonanceMeter":1',
        ),
      ),
      throwsFormatException,
    );
  });

  testWidgets('hiding it removes the meter but keeps F1–F3', (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final show in [true, false]) {
      final source = LiveSource();
      await tester.pumpWidget(
        MaterialApp(
          theme: VoiceLabTheme.light,
          home: LiveAnalysisScreen(
            controller: source,
            embedded: true,
            preferences: VoicePreferences(
              onboardingComplete: true,
              goal: prefs.goal,
              lower: prefs.lower,
              upper: prefs.upper,
              showResonanceMeter: show,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        find.byType(ResonanceMeter),
        show ? findsOneWidget : findsNothing,
        reason: 'Live card, meter shown: $show',
      );
      expect(find.textContaining('F1'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(source.shutdown);

      // Practice and replay graphs follow the same setting.
      await tester.pumpWidget(
        MaterialApp(
          theme: VoiceLabTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: SessionGraphs(
                source: LiveSource(),
                mask: 2,
                preferences: VoicePreferences(showResonanceMeter: show),
              ),
            ),
          ),
        ),
      );
      expect(
        find.byType(ResonanceMeter),
        show ? findsOneWidget : findsNothing,
        reason: 'Session graphs, meter shown: $show',
      );
    }
  });
}
