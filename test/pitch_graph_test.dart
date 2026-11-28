import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/lab_select.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/core/models/voice_preferences.dart';
import 'package:voice_trainer/features/live_analysis/analysis_charts.dart';
import 'package:voice_trainer/features/settings/settings_sections.dart';
import 'analysis_layout_stability_test.dart' show ReadoutSource;
import 'test_doubles.dart';

void main() {
  test('grid spacing is saved, and older or odd values fall back to 50', () {
    const base = VoicePreferences(onboardingComplete: true);
    expect(base.pitchGridStep, 50);
    final every25 = base.withGridStep(25);
    expect(VoicePreferences.decode(every25.encode()).pitchGridStep, 25);
    // Survives the other copy helpers.
    expect(every25.withGoals(const []).pitchGridStep, 25);
    expect(every25.withAudioConsent(DateTime.utc(2026)).pitchGridStep, 25);
    expect(base.withGridStep(33).pitchGridStep, 50);
    final legacy = base.encode().replaceFirst(',"gridStep":50', '');
    expect(legacy.contains('gridStep'), false);
    expect(VoicePreferences.decode(legacy).pitchGridStep, 50);
  });

  for (final step in VoicePreferences.gridStepChoices) {
    for (final height in [120.0, 240.0, 700.0]) {
      testWidgets('pitch graph draws cleanly every $step Hz at $height px', (
        tester,
      ) async {
        final source = ReadoutSource();
        for (var i = 0; i < 60; i++) {
          source.publish(
            testFrame(f0: 150 + 40 * (i % 10) / 10, time: i * 20000),
          );
        }
        for (final edge in [false, true]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: VoiceLabTheme.dark,
              home: Scaffold(
                body: AnalysisChart(
                  controller: source,
                  height: height,
                  gridStep: step,
                  edgeToEdge: edge,
                  expanded: edge,
                  goal: const RangeValues(165, 220),
                ),
              ),
            ),
          );
          expect(tester.takeException(), isNull);
          // Edge to edge: the graph is exactly as wide as the screen.
          expect(
            tester.getSize(find.byType(AnalysisChart)).width,
            tester.view.physicalSize.width / tester.view.devicePixelRatio,
          );
        }
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(source.shutdown);
      });
    }
  }

  testWidgets('graph line spacing can be changed in Settings', (tester) async {
    int? chosen;
    final lower = TextEditingController(), upper = TextEditingController();
    addTearDown(lower.dispose);
    addTearDown(upper.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: VoiceLabTheme.light,
        home: Scaffold(
          body: SingleChildScrollView(
            child: VoiceSettingsScreen(
              preferences: const VoicePreferences(onboardingComplete: true),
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
              onGridStepChanged: (v) => chosen = v,
            ),
          ),
        ),
      ),
    );
    final select = find.byType(LabSelect<int>);
    expect(find.text('Every 50 Hz'), findsOneWidget);
    await tester.ensureVisible(select);
    await tester.tap(select);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Every 25 Hz').last);
    await tester.pumpAndSettle();
    expect(chosen, 25);
  });
}
