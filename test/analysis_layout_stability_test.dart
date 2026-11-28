import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/analysis_widgets.dart';
import 'package:voice_trainer/app/stable_analysis_text.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/core/models/analysis_frame.dart';
import 'package:voice_trainer/features/live_analysis/analysis_charts.dart';
import 'package:voice_trainer/features/live_analysis/formant_history_chart.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_controller.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_screen.dart';
import 'package:voice_trainer/features/practice_sessions/session_graphs.dart';
import 'test_doubles.dart';

// Presentation fixtures only; no capture/DSP algorithm is replaced in production.
class ReadoutSource extends LiveAnalysisController {
  ReadoutSource() : super(FakeCapture());
  void publish(AnalysisFrame? frame) {
    state = CaptureState.active;
    current = frame;
    history.clear();
    if (frame != null) history.add(frame);
    notifyListeners();
  }
}

AnalysisFrame flaggedFrame(int flags) => AnalysisFrame(
  timestampUs: 200000,
  sampleRate: 48000,
  analysisRate: 10000,
  frameSize: 500,
  hopSize: 200,
  fftSize: 1024,
  flags: flags,
  rmsDb: -80,
  f0: null,
  periodicity: 0,
  formants: null,
  spectrumDb: List.filled(513, -80),
);

void main() {
  for (final (size, scale) in [
    (const Size(320, 640), 1.0),
    (const Size(390, 844), 1.0),
    (const Size(390, 844), 2.0),
    (const Size(320, 640), 3.0),
    (const Size(1440, 900), 1.0),
  ]) {
    for (final practice in [true, false]) {
      testWidgets(
        '${practice ? 'Practice' : 'Live'} readouts stay fixed at $size / $scale',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final source = ReadoutSource()..publish(null);
          await tester.pumpWidget(
            MaterialApp(
              theme: VoiceLabTheme.dark,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: practice
                  ? Scaffold(
                      body: SingleChildScrollView(
                        child: SessionGraphs(source: source, mask: 7),
                      ),
                    )
                  : LiveAnalysisScreen(controller: source, embedded: true),
            ),
          );
          await tester.pump();
          final cards = find.byType(LabCard);
          final plots = find.byWidgetPredicate(
            (w) => w is AnalysisChart || w is FormantHistoryChart,
          );
          final initialCards = [
            for (var i = 0; i < cards.evaluate().length; i++)
              tester.getRect(cards.at(i)),
          ];
          final initialPlots = [
            for (var i = 0; i < plots.evaluate().length; i++)
              tester.getRect(plots.at(i)),
          ];
          for (final frame in [
            testFrame(f0: 65, formants: const [90, 800, 999]),
            testFrame(f0: 599.9, formants: const [999, 3000, 4999]),
            testFrame(f0: null, formants: null),
            flaggedFrame(1), // Silence.
            flaggedFrame(4), // Clipping.
            null, // Loss/reacquisition: clear, never retain a stale number.
          ]) {
            source.publish(frame);
            await tester.pump();
            expect(tester.takeException(), isNull);
            for (var i = 0; i < initialCards.length; i++) {
              expect(
                tester.getRect(cards.at(i)),
                initialCards[i],
                reason: 'Card $i moved after ${frame?.signalLabel}',
              );
            }
            for (var i = 0; i < initialPlots.length; i++) {
              expect(
                tester.getRect(plots.at(i)),
                initialPlots[i],
                reason: 'Plot $i moved after ${frame?.signalLabel}',
              );
            }
          }
          expect(find.textContaining('Periodicity'), findsNothing);
          expect(
            find.textContaining('5000 Hz'),
            findsNothing,
          ); // Reservation is not rendered as fake data.
          expect(find.textContaining('599.9'), findsNothing);
          source.publish(testFrame());
          await tester.pump();
          // Live no longer has the measurement snapshot button; practice does.
          expect(
            find.text('Inspect measurements'),
            practice ? findsOneWidget : findsNothing,
          );
          if (practice) {
            await tester.ensureVisible(find.text('Inspect measurements'));
            await tester.tap(find.text('Inspect measurements'));
            await tester.pumpAndSettle();
            expect(find.textContaining('Periodicity: 0.99'), findsOneWidget);
            expect(
              find.textContaining('uncalibrated reliability statistic'),
              findsOneWidget,
            );
          }
          await tester.pumpWidget(const SizedBox());
          await source.shutdown();
          source.dispose();
        },
      );
    }
  }
  for (final (size, scale) in [
    (const Size(320, 640), 1.0),
    (const Size(640, 360), 1.0),
    (const Size(390, 844), 2.0),
  ]) {
    for (final resonance in [false, true]) {
      testWidgets(
        'Expanded ${resonance ? 'resonance' : 'pitch'} stays fixed at $size / $scale',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final source = ReadoutSource()..publish(null);
          await tester.pumpWidget(
            MaterialApp(
              theme: VoiceLabTheme.dark,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: LiveAnalysisScreen(controller: source, embedded: true),
            ),
          );
          final expand = find.byTooltip(
            resonance ? 'Expand resonance graph' : 'Expand pitch graph',
          );
          await tester.ensureVisible(expand);
          await tester.tap(expand);
          await tester.pumpAndSettle();
          final plot = resonance
              ? find.byType(FormantHistoryChart)
              : find.byType(AnalysisChart);
          final initial = tester.getRect(plot);
          for (final frame in [
            testFrame(f0: 65),
            testFrame(f0: 599.9, formants: const [999, 3000, 4999]),
            testFrame(f0: null, formants: null),
            null,
          ]) {
            source.publish(frame);
            await tester.pump();
            expect(tester.takeException(), isNull);
            expect(tester.getRect(plot), initial);
          }
          await tester.pumpWidget(const SizedBox());
          await source.shutdown();
          source.dispose();
        },
      );
    }
  }
  testWidgets('readout reservation adapts to resizing and text scaling', (
    tester,
  ) async {
    Future<Size> render(double width, double scale) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: SizedBox(
                width: width,
                child: const StableAnalysisText(
                  'Unavailable',
                  sizingTexts: ['Unavailable • insufficient supported signal'],
                ),
              ),
            ),
          ),
        ),
      );
      return tester.getSize(find.byType(StableAnalysisText));
    }

    final wide = await render(600, 1);
    final narrow = await render(160, 1);
    final scaled = await render(160, 2);
    expect(narrow.height, greaterThan(wide.height));
    expect(scaled.height, greaterThan(narrow.height));
    expect(tester.takeException(), isNull);
  });
}
