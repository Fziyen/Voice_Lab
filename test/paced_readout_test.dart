import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/paced_readout.dart';
import 'package:voice_trainer/features/live_analysis/analysis_charts.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_screen.dart';
import 'package:voice_trainer/features/practice_sessions/session_graphs.dart';
import 'analysis_layout_stability_test.dart' show ReadoutSource;
import 'test_doubles.dart';

// Presentation fixtures only; no microphone or production DSP is substituted.
void main() {
  testWidgets(
    '500 ms sampling takes latest value, clears immediately and disposes',
    (tester) async {
      Future<void> show(double? value, {Object? resetKey}) => tester.pumpWidget(
        MaterialApp(
          home: PacedReadout<double>(
            value: value,
            resetKey: resetKey,
            builder: (context, v) =>
                Text(v?.toStringAsFixed(1) ?? 'Unavailable'),
          ),
        ),
      );
      await show(180);
      for (var i = 1; i <= 9; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await show(180.0 + i);
        expect(find.text('180.0'), findsOneWidget);
      }
      await tester.pump(const Duration(milliseconds: 49));
      expect(find.text('180.0'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.text('189.0'), findsOneWidget);
      await show(210);
      await show(null);
      expect(find.text('Unavailable'), findsOneWidget);
      await show(220);
      expect(find.text('220.0'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('220.0'), findsOneWidget);
      await show(240, resetKey: 'new source');
      expect(find.text('240.0'), findsOneWidget);
      await show(250, resetKey: 'new source');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);
    },
  );

  for (final practice in [false, true]) {
    testWidgets(
      '${practice ? 'Practice/replay' : 'Live'} readouts are paced; graphs keep latest data',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final source = ReadoutSource()..publish(testFrame());
        await tester.pumpWidget(
          MaterialApp(
            home: practice
                ? Scaffold(
                    body: SingleChildScrollView(
                      child: SessionGraphs(source: source, mask: 3),
                    ),
                  )
                : LiveAnalysisScreen(controller: source, embedded: true),
          ),
        );
        expect(find.text('180.0 Hz', findRichText: true), findsOneWidget);
        expect(find.text('700 Hz'), findsOneWidget);
        source.publish(
          testFrame(f0: 220, time: 150000, formants: [800, 1200, 2600]),
        );
        await tester.pump(const Duration(milliseconds: 499));
        expect(find.text('180.0 Hz', findRichText: true), findsOneWidget);
        expect(find.text('700 Hz'), findsOneWidget);
        final chart = tester
            .widgetList<AnalysisChart>(find.byType(AnalysisChart))
            .firstWhere((c) => !c.spectrogram);
        expect(chart.maxPitch, 450);
        expect(chart.controller.current!.f0, 220);
        expect(chart.controller.history.last.formants, [800, 1200, 2600]);
        await tester.pump(const Duration(milliseconds: 1));
        expect(find.text('220.0 Hz', findRichText: true), findsOneWidget);
        expect(find.text('800 Hz'), findsOneWidget);
        source.publish(null);
        await tester.pump();
        expect(find.text('220.0 Hz', findRichText: true), findsNothing);
        expect(find.text('800 Hz'), findsNothing);
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(source.shutdown);
        source.dispose();
      },
    );
  }

  testWidgets(
    'held latest snapshot survives cadence ticks; resume cancels expiry; Stop clears',
    (tester) async {
      Future<void> show(double? value, {bool retain = true}) =>
          tester.pumpWidget(
            MaterialApp(
              home: PacedReadout<double>(
                value: value,
                retainMissing: retain,
                builder: (context, v) =>
                    Text(v?.toStringAsFixed(1) ?? 'Unavailable'),
              ),
            ),
          );
      await show(180);
      await show(220); // New snapshot pending the half-second cadence.
      await show(null);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('220.0'), findsOneWidget);
      expect(
        find.byTooltip('Last detected value • waiting for a new measurement'),
        findsOneWidget,
      );
      await tester.pump(const Duration(milliseconds: 999));
      await show(null); // Repeated missing updates cannot extend the hold.
      expect(find.text('220.0'), findsOneWidget);
      await show(240); // Voice resumes just before the silence deadline.
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.text('240.0'), findsOneWidget);
      await show(null);
      await tester.pump(const Duration(milliseconds: 1499));
      expect(find.text('240.0'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.text('Unavailable'), findsOneWidget);
      await show(null);
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Unavailable'), findsOneWidget);
      await show(200);
      await show(null);
      await tester.pump(const Duration(milliseconds: 100));
      await show(
        null,
        retain: false,
      ); // Stop/error/device loss bypasses the hold.
      expect(find.text('Unavailable'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Unavailable'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final practice in [false, true]) {
    testWidgets(
      '${practice ? 'Practice' : 'Live'} numbers clear only after 1.5 seconds of missing audio',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final source = ReadoutSource()..publish(testFrame());
        await tester.pumpWidget(
          MaterialApp(
            home: practice
                ? Scaffold(
                    body: SingleChildScrollView(
                      child: SessionGraphs(source: source, mask: 3),
                    ),
                  )
                : LiveAnalysisScreen(controller: source, embedded: true),
          ),
        );
        source.publish(testFrame(formants: null, time: 125000));
        await tester.pump(const Duration(seconds: 2));
        expect(
          find.text('700 Hz'),
          findsOneWidget,
        ); // Voice continues: keep last formants.
        source.publish(testFrame(f0: null, formants: null, time: 150000));
        await tester.pump();
        for (var i = 0; i < 14; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          source.publish(
            testFrame(f0: null, formants: null, time: 200000 + i * 100000),
          );
          await tester.pump();
          expect(find.text('180.0 Hz', findRichText: true), findsOneWidget);
          expect(find.text('700 Hz'), findsOneWidget);
        }
        await tester.pump(const Duration(milliseconds: 99));
        expect(find.text('180.0 Hz', findRichText: true), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 1));
        expect(find.text('180.0 Hz', findRichText: true), findsNothing);
        expect(find.text('700 Hz'), findsNothing);
        source.publish(testFrame());
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('180.0 Hz', findRichText: true), findsOneWidget);
        source.publish(
          null,
        ); // A missing stream, rather than silent PCM, clears immediately.
        await tester.pump();
        expect(find.text('180.0 Hz', findRichText: true), findsNothing);
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(source.shutdown);
        source.dispose();
      },
    );
  }

  for (final resonance in [false, true]) {
    testWidgets(
      'expanded ${resonance ? 'resonance' : 'pitch'} numbers hold for 500 ms',
      (tester) async {
        // Landscape also exercises the compact formant readout.
        tester.view.physicalSize = const Size(640, 360);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final source = ReadoutSource()..publish(testFrame());
        await tester.pumpWidget(
          MaterialApp(home: LiveAnalysisScreen(controller: source)),
        );
        final expand = find.byTooltip(
          'Expand ${resonance ? 'resonance' : 'pitch'} graph',
        );
        await tester.ensureVisible(expand);
        await tester.tap(expand);
        await tester.pump();
        source.publish(testFrame(f0: 480, formants: [800, 1200, 2600]));
        await tester.pump(const Duration(milliseconds: 499));
        if (resonance) {
          expect(
            find.text('F1: 700 Hz • F2: 1100 Hz • F3: 2500 Hz'),
            findsOneWidget,
          );
        } else {
          expect(find.text('180.0 Hz'), findsOneWidget);
          expect(
            tester.widget<AnalysisChart>(find.byType(AnalysisChart)).maxPitch,
            450,
          );
        }
        await tester.pump(const Duration(milliseconds: 1));
        expect(
          find.text(
            resonance ? 'F1: 800 Hz • F2: 1200 Hz • F3: 2600 Hz' : '480.0 Hz',
          ),
          findsOneWidget,
        );
        source.publish(null);
        await tester.pump();
        expect(
          find.text(resonance ? 'F1: — Hz • F2: — Hz • F3: — Hz' : '— Hz'),
          findsOneWidget,
        );
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(source.shutdown);
        source.dispose();
      },
    );
  }
}
