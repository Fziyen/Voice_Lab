// Filmstrips of each onboarding illustration across a loop boundary, to check
// the loops join without a jump.
// Run: VOICE_LAB_FONT_DIR=<flutter>/bin/cache/artifacts/material_fonts \
//   flutter test tool/onboarding_motion_preview_test.dart
// Output: build/onboarding-motion/
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/features/onboarding/onboarding_art.dart';

void main() {
  setUpAll(() async {
    final root = Platform.environment['VOICE_LAB_FONT_DIR'];
    if (root == null) throw StateError('Set VOICE_LAB_FONT_DIR');
    for (final (family, names) in [
      (
        'Roboto',
        ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf'],
      ),
      ('MaterialIcons', ['MaterialIcons-Regular.otf']),
    ]) {
      final loader = FontLoader(family);
      for (final n in names) {
        loader.addFont(
          File('$root/$n').readAsBytes().then(ByteData.sublistView),
        );
      }
      await loader.load();
    }
  });

  testWidgets('filmstrips across a loop boundary', (tester) async {
    LoopingArt.animateInTests = true;
    addTearDown(() => LoopingArt.animateInTests = null);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(380, 220);
    addTearDown(tester.view.resetPhysicalSize);
    final out = Directory('build/onboarding-motion')
      ..createSync(recursive: true);
    for (final (name, period, art) in [
      ('wave', 3200, const VoiceWaveArt(size: 168) as Widget),
      (
        'pitch',
        8000,
        const PitchLineArt(band: RangeValues(180, 230), bandColor: Colors.pink),
      ),
      ('results', 6000, const ResultsArt()),
      ('streak', 9000, const StreakArt()),
      ('bell', 2400, const BellArt()),
      ('celebration', 2400, const CelebrationArt()),
    ]) {
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: VoiceLabTheme.light,
            home: Scaffold(
              body: Center(
                child: Padding(padding: const EdgeInsets.all(12), child: art),
              ),
            ),
          ),
        ),
      );
      // Skip the intro, then go to just before the end of the 3rd loop.
      await tester.pump(Duration(milliseconds: period * 3 - period ~/ 8));
      final frames = <ui.Image>[];
      for (var i = 0; i < 6; i++) {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        frames.add((await tester.runAsync(() => boundary.toImage()))!);
        await tester.pump(Duration(milliseconds: period ~/ 20));
      }
      await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        for (var i = 0; i < frames.length; i++) {
          canvas.drawImage(frames[i], Offset(i * 384.0, 0), Paint());
        }
        final img = await recorder.endRecording().toImage(384 * 6, 220);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        await File(
          '${out.path}/$name.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
      });
    }
    await tester.pumpWidget(const SizedBox());
  });
}
