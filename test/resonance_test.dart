import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/core/models/analysis_frame.dart';
import 'package:voice_trainer/core/models/resonance.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_controller.dart';
import 'package:voice_trainer/features/live_analysis/resonance_meter.dart';
import 'package:voice_trainer/features/practice_sessions/session_models.dart';

import 'test_doubles.dart';

/// Keeps every published frame, like a running capture.
class HistorySource extends LiveAnalysisController {
  HistorySource() : super(FakeCapture());
  void add(AnalysisFrame frame) {
    state = CaptureState.active;
    current = frame;
    history.add(frame);
    notifyListeners();
  }
}

void main() {
  test('a vowel template itself reads as zero shift', () {
    for (final t in Resonance.templates.values) {
      expect(Resonance.shift(t), closeTo(0, 1e-9));
    }
  });

  test('scaling every formant shifts the reading by the same amount', () {
    for (final factor in [.85, .93, 1.07, 1.2]) {
      for (final t in Resonance.templates.values) {
        expect(
          Resonance.shift([for (final f in t) f * factor]),
          closeTo(math.log(factor), 1e-9),
        );
      }
    }
  });

  test('different vowels from one voice give the same reading', () {
    // A voice 8% brighter than average, saying three very different vowels.
    final readings = [
      for (final v in ['heed', 'hod', "who'd"])
        Resonance.shift([for (final f in Resonance.templates[v]!) f * 1.08])!,
    ];
    for (final r in readings) {
      expect(r, closeTo(readings.first, 1e-9));
    }
  });

  test('implausible formants give no reading', () {
    expect(Resonance.shift(null), isNull);
    expect(Resonance.shift([500, 1500]), isNull);
    expect(Resonance.shift([1500, 500, 2500]), isNull);
    expect(Resonance.shift([60, 900, 2400]), isNull);
    expect(Resonance.shift([500, 1500, 5200]), isNull);
  });

  test('medians need enough frames; score and words follow the meter', () {
    expect(Resonance.median(List.filled(Resonance.minFrames - 1, .1)), isNull);
    expect(Resonance.median([.1, -.2, .3, .0, .05, .2, .1, .15]), .1);
    expect(Resonance.score(Resonance.darkest), 0);
    expect(Resonance.score(Resonance.brightest), 100);
    expect(Resonance.score(Resonance.typicalMasculine).round(), 27);
    expect(Resonance.score(Resonance.typicalFeminine).round(), 61);
    expect(Resonance.word(Resonance.typicalMasculine), 'Darker');
    expect(Resonance.word(Resonance.typicalFeminine), 'Brighter');
    expect(Resonance.word(0.01), 'In between');
    expect(Resonance.percent(math.log(1.08)), 8);
  });

  test('a session stores the median resonance of its formant frames', () {
    final d = PitchDistribution(const PitchCategories());
    final bright = [for (final f in Resonance.templates['had']!) f * 1.1];
    for (var i = 0; i < 20; i++) {
      d.add(
        testFrame(f0: 220, formants: bright, time: i * 20000),
        i * 20000,
        (i + 1) * 20000,
      );
    }
    final summary = d.summary(400000);
    expect(summary['resonance_frames'], 20);
    expect(summary['resonance_shift'], closeTo(math.log(1.1), 1e-9));
  });

  testWidgets('the live meter reads the last few seconds of voice', (
    tester,
  ) async {
    final source = HistorySource();
    await tester.pumpWidget(
      MaterialApp(
        theme: VoiceLabTheme.light,
        home: Scaffold(body: LiveResonanceMeter(source: source)),
      ),
    );
    expect(find.text('—'), findsOneWidget);
    final dark = [for (final f in Resonance.templates['heed']!) f * .92];
    for (var i = 0; i < 12; i++) {
      source.add(testFrame(f0: 120, formants: dark, time: i * 20000));
    }
    await tester.pump();
    final score = Resonance.score(math.log(.92)).round();
    expect(find.text('$score'), findsOneWidget);
    expect(find.textContaining('Darker'), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(source.shutdown);
  });
}
