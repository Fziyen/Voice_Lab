// Renders every page of the first-run introduction on a phone, light and dark.
// Run: VOICE_LAB_FONT_DIR=<flutter>/bin/cache/artifacts/material_fonts \
//   flutter test tool/onboarding_preview_test.dart
// Output: build/onboarding-preview/
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/core/models/voice_preferences.dart';
import 'package:voice_trainer/features/onboarding/introduction_screen.dart';
import 'package:voice_trainer/features/reminders/reminder_service.dart';
import '../test/first_run_consent_test.dart' show FixtureMicrophonePermission;
import '../test/reminders_test.dart' show FakeNotifier;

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

  testWidgets('render the introduction', (tester) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final output = Directory('build/onboarding-preview')
      ..createSync(recursive: true);
    for (final (name, theme) in [
      ('light', VoiceLabTheme.light),
      ('dark', VoiceLabTheme.dark),
    ]) {
      String? stored;
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme,
            home: IntroductionScreen(
              initial: const VoicePreferences(),
              microphonePermission: FixtureMicrophonePermission(),
              reminders: Reminders(
                notifier: FakeNotifier(),
                read: () async => stored,
                write: (v) async => stored = v,
              ),
              onComplete: (_) async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      var page = 0;
      Future<void> shot(String label) async {
        expect(tester.takeException(), isNull, reason: label);
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          try {
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await File(
              '${output.path}/$name-${++page}-$label.png',
            ).writeAsBytes(bytes!.buffer.asUint8List());
          } finally {
            image.dispose();
          }
        });
      }

      Future<void> tap(String text) async {
        await tester.ensureVisible(find.text(text).last);
        await tester.tap(find.text(text).last);
        await tester.pumpAndSettle();
      }

      await shot('welcome');
      await tap('Get started');
      await tap('Feminizing');
      await tester.tap(find.text('Explore pitch'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 300));
      await tester.pumpAndSettle();
      await shot('direction');
      await tap('Continue');
      await shot('live');
      await tap('Continue');
      await shot('practice');
      await tap('Continue');
      await shot('progress');
      await tap('Continue');
      await shot('privacy');
      await tap('Agree and enable microphone');
      await tap('Morning · 9:00 AM');
      await shot('reminders');
      await tap('Turn on reminders');
      await shot('done');
    }
  });
}
