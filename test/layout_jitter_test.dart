// Live values change many times a second. If any readout changes size (for
// example a longer message wrapping onto a second line), everything below it
// jumps and the screen becomes unreadable. This test drives every screen
// that shows live or replayed values through a long, varied sequence and
// requires that nothing on the page moves and the page height never changes.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/analysis_widgets.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/core/models/analysis_frame.dart';
import 'package:voice_trainer/core/models/resonance.dart';
import 'package:voice_trainer/core/models/voice_preferences.dart';
import 'package:voice_trainer/features/live_analysis/analysis_charts.dart';
import 'package:voice_trainer/features/live_analysis/analysis_view_source.dart';
import 'package:voice_trainer/features/live_analysis/formant_history_chart.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_controller.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_screen.dart';
import 'package:voice_trainer/features/live_analysis/pitch_trace.dart';
import 'package:voice_trainer/features/live_analysis/resonance_meter.dart';
import 'package:voice_trainer/features/practice_sessions/session_graphs.dart';
import 'test_doubles.dart';

AnalysisFrame frame(
  int i, {
  double? f0,
  List<double>? formants,
  int flags = 0,
  double rms = -20,
}) => AnalysisFrame(
  timestampUs: 100000 + i * 20000,
  sampleRate: 48000,
  analysisRate: 10000,
  frameSize: 500,
  hopSize: 200,
  fftSize: 1024,
  flags: flags | (formants == null ? 8 : 0),
  rmsDb: rms,
  f0: f0,
  periodicity: f0 == null ? 0 : .99,
  formants: formants,
  spectrumDb: List.filled(513, -60),
);

/// Speech with every kind of change: the full pitch range, very dark to
/// very bright resonance, missing formants, noise, silence, clipping and
/// dropouts.
List<AnalysisFrame?> scenario() {
  const pitches = [65.0, 98.5, 180.2, 250.0, 431.7, 599.9, 123.4];
  const scales = [.82, .9, 1.0, 1.04, 1.12, 1.28, .86];
  final vowels = Resonance.templates.values.toList();
  final out = <AnalysisFrame?>[];
  var i = 0;
  for (var round = 0; round < 7; round++) {
    // A burst of voiced frames with formants (fills the 3 s meter window).
    for (var k = 0; k < 10; k++) {
      final v = vowels[(round + k) % vowels.length];
      out.add(
        frame(
          i++,
          f0: pitches[(round + k) % pitches.length],
          formants: [for (final f in v) f * scales[round]],
        ),
      );
    }
    out
      ..add(frame(i++, f0: pitches[round])) // Voiced, no formants.
      ..add(frame(i++, f0: 210, flags: 32)) // Too noisy.
      ..add(frame(i++, flags: 1, rms: -80)) // Silence.
      ..add(frame(i++, flags: 4, rms: -1)) // Clipping.
      ..add(null); // Dropout.
  }
  return out;
}

/// A source for the practice graphs and replay that keeps its history.
class ScriptedSource extends ChangeNotifier implements AnalysisViewSource {
  ScriptedSource({this.replay = false});
  final bool replay;
  @override
  final history = <AnalysisFrame>[];
  final _trace = PitchTrace();
  @override
  List<PitchTracePoint> get pitchTrace => _trace.points;
  @override
  AnalysisFrame? current;
  @override
  bool get active => !replay;
  @override
  int? get timelineUs =>
      replay ? (history.isEmpty ? 0 : history.last.timestampUs) : null;
  @override
  double get historySeconds => 8;
  void publish(AnalysisFrame? f) {
    current = f;
    if (f != null) {
      history.add(f);
      _trace.add(f.timestampUs, f.f0);
    }
    notifyListeners();
  }
}

/// The live controller with a kept history (the real one is fed by audio).
class LiveSource extends LiveAnalysisController {
  LiveSource() : super(FakeCapture());
  void publish(AnalysisFrame? f) {
    state = CaptureState.active;
    current = f;
    if (f != null) history.add(f);
    notifyListeners();
  }
}

typedef Snapshot = (List<Rect>, double);

Snapshot snapshot(WidgetTester tester) {
  final anchors = find.byWidgetPredicate(
    (w) =>
        w is LabCard ||
        w is AnalysisChart ||
        w is FormantHistoryChart ||
        w is ResonanceMeter,
  );
  final rects = [
    for (final e in anchors.evaluate())
      tester.getRect(find.byElementPredicate((x) => x == e)),
  ];
  final scrollables = find.byType(Scrollable).evaluate();
  var extent = 0.0;
  for (final s in scrollables) {
    final state = (s as StatefulElement).state as ScrollableState;
    if (state.position.hasContentDimensions) {
      extent += state.position.maxScrollExtent;
    }
  }
  return (rects, extent);
}

Future<void> drive(
  WidgetTester tester,
  void Function(AnalysisFrame?) publish,
  String where,
) async {
  final before = snapshot(tester);
  expect(before.$1, isNotEmpty, reason: '$where has nothing to check');
  var step = 0;
  for (final f in scenario()) {
    publish(f);
    // Long enough for the half-second paced readouts to change too.
    await tester.pump(Duration(milliseconds: step.isEven ? 260 : 20));
    expect(tester.takeException(), isNull, reason: '$where step $step');
    final now = snapshot(tester);
    expect(
      now.$2,
      closeTo(before.$2, .01),
      reason: '$where: page height changed at step $step (${f?.flags})',
    );
    expect(now.$1.length, before.$1.length, reason: '$where step $step');
    for (var i = 0; i < now.$1.length; i++) {
      expect(
        now.$1[i],
        before.$1[i],
        reason: '$where: item $i moved at step $step (flags ${f?.flags})',
      );
    }
    step++;
  }
}

Widget app(Widget home, double scale, {bool dark = false}) => MaterialApp(
  theme: dark ? VoiceLabTheme.dark : VoiceLabTheme.light,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(textScaler: TextScaler.linear(scale), disableAnimations: true),
    child: child!,
  ),
  home: home,
);

const prefs = VoicePreferences(
  onboardingComplete: true,
  goal: VoiceGoal.feminize,
  lower: 180,
  upper: 230,
);

void main() {
  const sizes = [
    (Size(320, 640), 1.0),
    (Size(320, 640), 2.0),
    (Size(390, 844), 1.0),
    (Size(390, 844), 1.3),
    (Size(390, 844), 2.0),
    (Size(768, 1024), 1.0),
    (Size(1440, 900), 1.0),
  ];
  void viewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  for (final (size, scale) in sizes) {
    for (final (mode, name) in [
      (0, 'Analysis'),
      (1, 'Vowels'),
      (3, 'Pitch match'),
    ]) {
      testWidgets('Live $name stays still at $size × $scale', (tester) async {
        viewport(tester, size);
        final source = LiveSource();
        await tester.pumpWidget(
          app(
            LiveAnalysisScreen(
              controller: source,
              embedded: true,
              preferences: prefs,
              workspaceDestination: mode,
            ),
            scale,
          ),
        );
        await tester.pump();
        await drive(tester, source.publish, 'Live $name');
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(source.shutdown);
      });
    }

    for (final (tooltip, name) in [
      ('Expand pitch graph', 'pitch'),
      ('Expand resonance graph', 'resonance'),
      ('Expand spectrogram', 'spectrogram'),
    ]) {
      testWidgets('Expanded $name stays still at $size × $scale', (
        tester,
      ) async {
        viewport(tester, size);
        final source = LiveSource();
        await tester.pumpWidget(
          app(
            LiveAnalysisScreen(
              controller: source,
              embedded: true,
              preferences: prefs,
            ),
            scale,
            dark: true,
          ),
        );
        await tester.pump();
        await tester.ensureVisible(find.byTooltip(tooltip).first);
        await tester.tap(find.byTooltip(tooltip).first);
        await tester.pump();
        await drive(tester, source.publish, 'Expanded $name');
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(source.shutdown);
      });
    }

    for (final replay in [false, true]) {
      final name = replay ? 'Replay' : 'Practice recording';
      testWidgets('$name graphs stay still at $size × $scale', (tester) async {
        viewport(tester, size);
        final source = ScriptedSource(replay: replay);
        await tester.pumpWidget(
          app(
            Scaffold(
              body: SingleChildScrollView(
                child: SessionGraphs(
                  source: source,
                  mask: 7,
                  preferences: prefs,
                ),
              ),
            ),
            scale,
          ),
        );
        await tester.pump();
        await drive(tester, source.publish, name);
      });

      testWidgets('$name full pitch view stays still at $size × $scale', (
        tester,
      ) async {
        viewport(tester, size);
        final source = ScriptedSource(replay: replay);
        await tester.pumpWidget(
          app(
            Scaffold(
              body: SizedBox(
                height: size.height * .7,
                child: PitchFullView(source: source, preferences: prefs),
              ),
            ),
            scale,
          ),
        );
        await tester.pump();
        await drive(tester, source.publish, '$name full pitch');
      });
    }
  }
}
