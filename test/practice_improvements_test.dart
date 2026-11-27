import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/lab_select.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/core/models/voice_preferences.dart';
import 'package:voice_trainer/features/live_analysis/analysis_charts.dart';
import 'package:voice_trainer/features/live_analysis/live_scroll_clock.dart';
import 'package:voice_trainer/features/practice_sessions/session_graphs.dart';
import 'package:voice_trainer/features/practice_sessions/session_models.dart';
import 'package:voice_trainer/features/practice_sessions/session_result_cards.dart';
import 'analysis_layout_stability_test.dart' show ReadoutSource;
import 'test_doubles.dart';

Map<String, dynamic> _summaryWith(Map<double, int> hzToUs) {
  final d = PitchDistribution(const PitchCategories());
  for (final e in hzToUs.entries) {
    d.histogram[((e.key - 65) * 10).round()] += e.value;
    d.durations[0] += e.value;
  }
  return d.summary(10000000);
}

void main() {
  test('summary stores a 1 Hz histogram of voiced time', () {
    final s = _summaryWith({150: 1000000, 150.04: 500000, 300: 250000});
    final bins = s['hz_histogram_1'] as List<int>;
    expect(bins.length, 536);
    expect(bins[85], 1500000);
    expect(bins[235], 250000);
    expect(bins.fold<int>(0, (a, b) => a + b), 1750000);
  });

  test('target range shares split below / in / above and sum to 100', () {
    final s = _summaryWith({120: 1000000, 200: 2000000, 260: 1000000});
    expect(targetRangeShares(s, 180, 230), [25, 50, 25]);
    // Too high only.
    expect(targetRangeShares(s, 100, 150), [0, 25, 75]);
    // Old sessions and tiny recordings are unavailable, never guessed.
    expect(targetRangeShares({'mean_hz': 180}, 100, 150), isNull);
    expect(targetRangeShares(_summaryWith({200: 100000}), 100, 150), isNull);
    expect(targetRangeShares(s, 200, 200), isNull);
  });

  testWidgets('results show the share of time too high', (tester) async {
    final session = PracticeSession(
      id: 'r',
      created: DateTime(2026, 11, 27),
      rate: 48000,
      channels: 1,
      segments: const [],
      categories: const PitchCategories(),
      summary: _summaryWith({120: 1000000, 200: 2000000, 260: 1000000}),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: VoiceLabTheme.light,
        home: Scaffold(
          body: SingleChildScrollView(
            child: TargetRangeShare(
              session: session,
              goal: const RangeValues(180, 230),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Too high'), findsOneWidget);
    expect(find.text('Too low'), findsOneWidget);
    expect(find.text('In range'), findsOneWidget);
    expect(find.text('Time in your range (180–230 Hz)'), findsOneWidget);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TargetRangeShare(session: session)),
      ),
    );
    expect(find.textContaining('Set your pitch range in Settings'), findsOne);
  });

  testWidgets('practice pitch view fills all the space it is given', (
    tester,
  ) async {
    final source = ReadoutSource()..publish(testFrame(f0: 200));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 700,
            child: PitchFullView(
              source: source,
              preferences: const VoicePreferences(lower: 180, upper: 230),
            ),
          ),
        ),
      ),
    );
    final chart = tester.getSize(find.byType(AnalysisChart));
    final box = tester.getSize(find.byType(PitchFullView));
    // Only the one-line readout sits above the chart.
    expect(chart.height, greaterThan(box.height - 70));
    expect(
      tester.widget<AnalysisChart>(find.byType(AnalysisChart)).expanded,
      true,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(source.shutdown);
  });

  test('every pitch graph shares one scale and even ticks', () {
    final source = ReadoutSource();
    expect(AnalysisChart(controller: source).maxPitch, ChartStyle.maxPitch);
    expect(
      AnalysisChart(controller: source, expanded: true).maxPitch,
      ChartStyle.maxPitch,
    );
    final ticks = ChartStyle.ticks(100, 450, 240, 24, [50, 100, 200]);
    expect(ticks, [100, 150, 200, 250, 300, 350, 400, 450]);
    final few = ChartStyle.ticks(100, 450, 80, 24, [50, 100, 200]);
    expect(few, [200, 400]);
    final spacing = {
      for (var i = 1; i < ticks.length; i++) ticks[i] - ticks[i - 1],
    };
    expect(spacing.length, 1);
  });

  testWidgets('select opens its menu below the field and picks a value', (
    tester,
  ) async {
    var value = 'a';
    await tester.pumpWidget(
      MaterialApp(
        theme: VoiceLabTheme.light,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Padding(
              padding: const EdgeInsets.all(40),
              child: Column(
                children: [
                  LabSelect<String>(
                    label: 'Letter',
                    value: value,
                    options: const [('a', 'Alpha'), ('b', 'Bravo')],
                    onChanged: (v) => setState(() => value = v),
                  ),
                  const Text('Text below'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final field = tester.getRect(find.byType(LabSelect<String>));
    await tester.tap(find.byType(LabSelect<String>));
    await tester.pumpAndSettle();
    final option = tester.getRect(find.text('Bravo').last);
    expect(option.top, greaterThanOrEqualTo(field.bottom));
    // The current value stays readable while the menu is open.
    expect(find.text('Alpha'), findsNWidgets(2));
    await tester.tap(find.text('Bravo').last);
    await tester.pumpAndSettle();
    expect(value, 'b');
    expect(find.text('Bravo'), findsOneWidget);
  });
}
