// Scroll views remember their position under a PageStorageKey. A collapsible
// tile inside one without its own key saved its open/closed state under the
// same name, and the page then read that bool back as a scroll offset:
// "type 'bool' is not a subtype of type 'double?'".
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/core/models/voice_preferences.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_screen.dart';
import 'layout_jitter_test.dart' show LiveSource;

void main() {
  testWidgets('Settings reopens after its Technical details tile was opened', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final source = LiveSource();
    Widget screen(int destination) => MaterialApp(
      theme: VoiceLabTheme.light,
      home: LiveAnalysisScreen(
        controller: source,
        embedded: true,
        preferences: const VoicePreferences(onboardingComplete: true),
        workspaceDestination: destination,
      ),
    );
    await tester.pumpWidget(screen(2)); // Settings.
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Technical details'));
    await tester.tap(find.text('Technical details'));
    await tester.pumpAndSettle();
    // Turn the microphone on in Live, then come back to Settings.
    await tester.pumpWidget(screen(0));
    await tester.pumpAndSettle();
    source.publish(null);
    await tester.pump();
    await tester.pumpWidget(screen(2));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Technical details'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(source.shutdown);
  });

  test('every collapsible tile has its own storage key', () {
    final missing = <String>[];
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (!lines[i].contains('ExpansionTile(')) continue;
        final next = lines.skip(i + 1).take(4).join('\n');
        if (!next.contains('key: ')) missing.add('${file.path}:${i + 1}');
      }
    }
    expect(
      missing,
      isEmpty,
      reason: 'Give these ExpansionTiles a PageStorageKey',
    );
  });
}
