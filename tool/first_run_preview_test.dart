// Permission/PCM remain mocked; renders real first-run privacy presentation.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/core/models/voice_preferences.dart';
import 'package:voice_trainer/features/onboarding/introduction_screen.dart';
import '../test/test_doubles.dart';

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
  testWidgets(
    'render one-time privacy and permission page at normal and large text',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final out = Directory('build/first-run-preview')
        ..createSync(recursive: true);
      for (final (name, size, dark, scale) in [
        ('phone-dark', const Size(390, 844), true, 1.0),
        ('desktop-light', const Size(1280, 1000), false, 1.0),
        ('phone-large-text', const Size(320, 640), false, 3.0),
      ]) {
        tester.view.physicalSize = size;
        final key = GlobalKey(), permission = FakeMicrophonePermission();
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: dark ? VoiceLabTheme.dark : VoiceLabTheme.light,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: IntroductionScreen(
                initial: const VoicePreferences(onboardingComplete: true),
                microphonePermission: permission,
                onComplete: (_) async {},
              ),
            ),
          ),
        );
        Future<void> shot(String suffix) async {
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(permission.requests, 0);
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          await tester.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: 1);
            try {
              final bytes = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await File(
                '${out.path}/$name-$suffix.png',
              ).writeAsBytes(bytes!.buffer.asUint8List());
            } finally {
              image.dispose();
            }
          });
        }

        await shot('explanation');
        await tester.ensureVisible(find.text('Agree and enable microphone'));
        await shot('action');
        await tester.pumpWidget(const SizedBox());
      }
    },
  );
}
