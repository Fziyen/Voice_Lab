import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/features/practice_sessions/session_models.dart';
import 'package:voice_trainer/features/practice_sessions/session_result_cards.dart';

import 'practice_session_test.dart' show metadata;

Map<String, dynamic> _summary() => {
  'percentages': [2, 8, 90],
  'voiced_us': 6060000,
  'excluded_us': 12240000,
  'mean_hz': 203.6,
  'median_hz': 199.1,
  'minimum_hz': 84.5,
  'maximum_hz': 319.1,
  'experimental_formant_us': 2220000,
};

PracticeSession _session([Map<String, dynamic>? summary]) => metadata(
  categories: const PitchCategories(lower: 130, upper: 210),
  segments: const [SessionSegment('part-000000.wav', 878400)],
).copy(summary: summary ?? _summary(), engine: 'test-engine-1');

Widget _cards(
  PracticeSession session, {
  double textScale = 1,
  Brightness brightness = Brightness.dark,
  VoidCallback? pitchReview,
  VoidCallback? resonanceReview,
}) => MaterialApp(
  theme: brightness == Brightness.dark
      ? VoiceLabTheme.dark
      : VoiceLabTheme.light,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(textScaler: TextScaler.linear(textScale)),
    child: child!,
  ),
  home: Scaffold(
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PitchResultCard(session: session, onReview: pitchReview),
          const SizedBox(height: 16),
          ResonanceResultCard(session: session, onReview: resonanceReview),
        ],
      ),
    ),
  ),
);

void _viewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _reveal(WidgetTester tester, String title) async {
  await tester.ensureVisible(find.text(title));
  await tester.pumpAndSettle();
  await tester.tap(find.text(title));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('recorded cards present readable pitch and resonance summaries', (
    tester,
  ) async {
    _viewport(tester, const Size(390, 844));
    await tester.pumpWidget(_cards(_session()));
    expect(find.text('Pitch'), findsOneWidget);
    expect(find.text('Resonance'), findsOneWidget);
    for (final value in ['203.6 Hz', '199.1 Hz', '84.5 Hz', '319.1 Hz']) {
      expect(find.text(value, findRichText: true), findsOneWidget);
    }
    for (final category in [
      'Masculine pitch range',
      'Androgynous pitch range',
      'Feminine pitch range',
    ]) {
      expect(find.text(category), findsOneWidget);
    }
    for (final value in ['2%', '8%', '90%']) {
      expect(find.text(value), findsOneWidget);
    }
    expect(find.text('33.1%'), findsOneWidget);
    expect(find.text('2.22 s', findRichText: true), findsOneWidget);
    // Sessions saved before the meter existed say so instead of guessing.
    expect(
      find.text('Recorded before the resonance meter existed'),
      findsOneWidget,
    );
    expect(find.text('Experimental'), findsNothing);
    expect(find.text('Voiced time'), findsNothing);
    expect(find.text('Pitch boundaries'), findsNothing);
    expect(find.text('Formant ceiling'), findsNothing);
    expect(find.textContaining('periodicity'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('calculation details retain original measurements and settings', (
    tester,
  ) async {
    _viewport(tester, const Size(390, 844));
    await tester.pumpWidget(_cards(_session()));
    await _reveal(tester, 'How pitch is measured');
    expect(find.text('6.06 s'), findsOneWidget);
    expect(find.text('12.24 s'), findsOneWidget);
    expect(find.text('130.0 / 210.0 Hz'), findsOneWidget);
    expect(find.textContaining('0.1 Hz bins'), findsOneWidget);
    await _reveal(tester, 'About formant estimates');
    expect(find.text('test-engine-1'), findsOneWidget);
    expect(find.text('5 kHz'), findsOneWidget);
    expect(find.text('50 / 20 ms'), findsOneWidget);
    expect(find.textContaining('1,668 recordings'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('zero suitable audio has unavailable acoustic measurements', (
    tester,
  ) async {
    _viewport(tester, const Size(390, 844));
    final summary = _summary()
      ..['percentages'] = null
      ..['voiced_us'] = 0
      ..['excluded_us'] = 18300000
      ..['mean_hz'] = null
      ..['median_hz'] = null
      ..['minimum_hz'] = null
      ..['maximum_hz'] = null
      ..['experimental_formant_us'] = 0;
    await tester.pumpWidget(_cards(_session(summary)));
    final metrics = tester.widgetList<ResultMetric>(find.byType(ResultMetric));
    expect(metrics, hasLength(5));
    expect(metrics.every((metric) => metric.value == '—'), true);
    expect(
      find.text('Not enough voiced audio for pitch distribution.'),
      findsOneWidget,
    );
    expect(
      find.text('No clear vowels were measured in this recording.'),
      findsOneWidget,
    );
    expect(find.text('0.0 Hz', findRichText: true), findsNothing);
    expect(find.text('0%'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('missing and malformed figures never become acoustic numbers', (
    tester,
  ) async {
    _viewport(tester, const Size(390, 844));
    for (final session in [
      metadata(),
      _session(<String, dynamic>{}),
      _session({
        'percentages': [2, 8],
        'voiced_us': double.nan,
        'excluded_us': -1,
        'mean_hz': double.infinity,
        'median_hz': double.nan,
        'minimum_hz': -4,
        'maximum_hz': 1200,
        'experimental_formant_us': double.infinity,
      }),
      _session({
        'percentages': [2.0, 8.0, 90.0],
        'voiced_us': 'missing',
        'excluded_us': null,
        'mean_hz': '203.6',
        'experimental_formant_us': -1000,
      }),
    ]) {
      await tester.pumpWidget(_cards(session));
      expect(tester.takeException(), isNull);
      expect(
        tester
            .widgetList<ResultMetric>(find.byType(ResultMetric))
            .every((metric) => metric.value == '—'),
        true,
      );
      expect(
        find.text('Not enough voiced audio for pitch distribution.'),
        findsOneWidget,
      );
      expect(
        tester
            .widgetList<ResultCoverage>(find.byType(ResultCoverage))
            .every((coverage) => coverage.fraction == null),
        true,
      );
      expect(find.textContaining('NaN'), findsNothing);
      expect(find.textContaining('Infinity'), findsNothing);
    }
  });

  testWidgets('distribution and coverage have descriptive accessibility values', (
    tester,
  ) async {
    _viewport(tester, const Size(390, 844));
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_cards(_session()));
    final distribution = find.byWidgetPredicate(
      (widget) =>
          widget is Semantics &&
          widget.properties.label == 'Pitch distribution in valid voiced time',
    );
    await tester.ensureVisible(distribution);
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(distribution).getSemanticsData().value,
      'Masculine pitch range: 2 percent, Androgynous pitch range: 8 percent, Feminine pitch range: 90 percent',
    );
    final coverage = find.byWidgetPredicate(
      (widget) =>
          widget is Semantics && widget.properties.label == 'Voice measured',
    );
    await tester.ensureVisible(coverage);
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(coverage).getSemanticsData().value,
      '33.1 percent of the recording',
    );
    semantics.dispose();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'summary review actions preserve separate pitch and resonance access',
    (tester) async {
      _viewport(tester, const Size(390, 844));
      var pitchReviews = 0, resonanceReviews = 0;
      await tester.pumpWidget(
        _cards(
          _session(),
          pitchReview: () => pitchReviews++,
          resonanceReview: () => resonanceReviews++,
        ),
      );
      await _reveal(tester, 'Review pitch');
      expect(pitchReviews, 1);
      expect(resonanceReviews, 0);
      await _reveal(tester, 'Review resonance');
      expect(pitchReviews, 1);
      expect(resonanceReviews, 1);
      expect(tester.takeException(), isNull);
    },
  );

  for (final configuration in [
    (const Size(320, 640), 2.0, Brightness.light),
    (const Size(640, 360), 3.0, Brightness.dark),
    (const Size(1440, 900), 2.0, Brightness.light),
  ]) {
    testWidgets('result summaries and expanded details fit $configuration', (
      tester,
    ) async {
      _viewport(tester, configuration.$1);
      await tester.pumpWidget(
        _cards(
          _session(),
          textScale: configuration.$2,
          brightness: configuration.$3,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Pitch'), findsOneWidget);
      expect(find.text('Resonance'), findsOneWidget);
      await _reveal(tester, 'How pitch is measured');
      expect(tester.takeException(), isNull);
      await _reveal(tester, 'About formant estimates');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a session resonance reading shows on the meter', (tester) async {
    _viewport(tester, const Size(390, 844));
    final summary = _summary()
      ..['resonance_shift'] = 0.076
      ..['resonance_frames'] = 120;
    await tester.pumpWidget(_cards(_session(summary)));
    expect(find.text('61'), findsOneWidget);
    expect(find.textContaining('Brighter'), findsWidgets);
    expect(find.text('Typical feminine'), findsOneWidget);
    expect(find.text('Typical masculine'), findsOneWidget);
    expect(tester.takeException(), isNull);
    final none = _summary()
      ..['resonance_shift'] = null
      ..['resonance_frames'] = 3;
    await tester.pumpWidget(_cards(_session(none)));
    expect(find.text('Not enough clear vowels for a reading'), findsOneWidget);
  });
}
