// Mic-off production-shell renders. No measurements, recordings or user files.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/core/models/voice_preferences.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_controller.dart';
import 'package:voice_trainer/main.dart';
import '../test/test_doubles.dart';
import '../test/voice_preferences_test.dart' show MemoryPreferencesStore;
import '../test/ui_milestone_test.dart' show EmptySessionRepository;

void main() {
  setUpAll(() async {
    final root = Platform.environment['VOICE_LAB_FONT_DIR'];
    if (root == null) {
      throw StateError('Set VOICE_LAB_FONT_DIR to SDK material_fonts');
    }
    for (final (family, names) in [
      (
        'Roboto',
        ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf'],
      ),
      ('MaterialIcons', ['MaterialIcons-Regular.otf']),
    ]) {
      final loader = FontLoader(family);
      for (final name in names) {
        loader.addFont(
          File('$root/$name').readAsBytes().then(ByteData.sublistView),
        );
      }
      await loader.load();
    }
  });
  testWidgets('render modern Home menu in both themes and responsive layouts', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final output = Directory('build/home-menu-preview')
      ..createSync(recursive: true);
    for (final (name, size, appearance, scale) in [
      ('phone-dark', const Size(390, 844), AppAppearance.dark, 1.0),
      ('phone-light', const Size(390, 844), AppAppearance.light, 1.0),
      ('desktop-dark', const Size(1440, 1000), AppAppearance.dark, 1.0),
      ('small-large-text', const Size(320, 640), AppAppearance.light, 2.0),
    ]) {
      tester.view.physicalSize = size;
      final capture = FakeCapture(), key = GlobalKey();
      final controller = LiveAnalysisController(capture);
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(scale),
            ),
            child: VoiceLabApp(
              controller: controller,
              sessionRepository: EmptySessionRepository(),
              preferencesStore: MemoryPreferencesStore()
                ..encoded = VoicePreferences(
                  onboardingComplete: true,
                  appearance: appearance,
                ).withAudioConsent(DateTime.utc(2026, 10, 19)).encode(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(capture.capturing, isFalse);
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 1);
        try {
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            '${output.path}/$name.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      });
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(controller.shutdown);
      controller.dispose();
    }
  });
}
