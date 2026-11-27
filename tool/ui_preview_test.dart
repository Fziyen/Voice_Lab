// Optional rendered layout preview. No microphone, fake readings or persistence.
// See docs/ui-design.md. Uses fonts from the developer's installed Flutter SDK.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_controller.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_screen.dart';
import '../test/test_doubles.dart';
import '../test/voice_preferences_test.dart' show MemoryPreferencesStore;
import '../test/ui_milestone_test.dart' show EmptySessionRepository;
import 'package:voice_trainer/main.dart';
import 'package:voice_trainer/core/models/voice_preferences.dart';
import 'package:voice_trainer/features/onboarding/introduction_screen.dart';
import 'package:voice_trainer/features/reference_samples/reference_capture_controller.dart';
import 'package:voice_trainer/features/reference_samples/reference_samples_screen.dart';
import '../test/reference_capture_test.dart' show MemoryReferenceStore;
import '../test/reference_setup_test.dart' show SelectableFixtureCapture;

void main() {
  setUpAll(() async {
    final directory = Platform.environment['VOICE_LAB_FONT_DIR'];
    if (directory == null) {
      throw StateError(
        'Set VOICE_LAB_FONT_DIR to Flutter bin/cache/artifacts/material_fonts',
      );
    }
    final roboto = FontLoader('Roboto');
    for (final file in [
      'Roboto-Regular.ttf',
      'Roboto-Medium.ttf',
      'Roboto-Bold.ttf',
    ]) {
      roboto.addFont(
        File(
          '$directory/$file',
        ).readAsBytes().then((b) => ByteData.sublistView(b)),
      );
    }
    await roboto.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(
        File(
          '$directory/MaterialIcons-Regular.otf',
        ).readAsBytes().then((b) => ByteData.sublistView(b)),
      );
    await icons.load();
  });
  testWidgets('render microphone-off mobile and desktop screens', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final output = Directory('build/ui-preview')..createSync(recursive: true);
    for (final entry in {
      'mobile': const Size(390, 844),
      'desktop': const Size(1280, 1000),
    }.entries) {
      tester.view.physicalSize = entry.value;
      final controller = LiveAnalysisController(
        FakeCapture(),
        processorFactory: (_) async => FakeProcessor(),
      );
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: VoiceLabTheme.dark.copyWith(
              platform: TargetPlatform.android,
              textTheme: VoiceLabTheme.dark.textTheme.apply(
                fontFamily: 'Roboto',
              ),
            ),
            home: LiveAnalysisScreen(
              controller: controller,
              preferences: VoicePreferences.forGoal(
                VoiceGoal.feminize,
              ).withAudioConsent(DateTime.utc(2026, 10, 19)),
            ),
          ),
        ),
      );
      for (final page in ['Live', 'Expanded', 'Vowels', 'Settings']) {
        if (page == 'Expanded') {
          await tester.tap(find.byTooltip('Expand pitch graph'));
        } else {
          if (page == 'Vowels') {
            await tester.tap(find.byTooltip('Exit expanded pitch graph'));
            await tester.pumpAndSettle();
          }
          await tester.tap(find.text(page));
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final render =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await render.toImage(pixelRatio: 2);
          try {
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await File(
              '${output.path}/${entry.key}-${page.toLowerCase()}-mic-off.png',
            ).writeAsBytes(bytes!.buffer.asUint8List());
          } finally {
            image.dispose();
          }
        });
      }
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(controller.shutdown);
      controller.dispose();
    }
    tester.view.physicalSize = const Size(390, 844);
    final boundary = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: VoiceLabTheme.dark.copyWith(
            textTheme: VoiceLabTheme.dark.textTheme.apply(fontFamily: 'Roboto'),
          ),
          home: IntroductionScreen(
            initial: const VoicePreferences(),
            onComplete: (_) async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final render =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await render.toImage(pixelRatio: 2);
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(
          '${output.path}/mobile-onboarding-mic-off.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
      } finally {
        image.dispose();
      }
    });
    expect(tester.takeException(), isNull);
    for (final entry in {
      'mobile': const Size(390, 844),
      'desktop': const Size(1280, 1000),
    }.entries) {
      tester.view.physicalSize = entry.value;
      final reference = ReferenceCaptureController(
        SelectableFixtureCapture(),
        MemoryReferenceStore(),
      );
      final referenceBoundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: referenceBoundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: VoiceLabTheme.dark.copyWith(
              textTheme: VoiceLabTheme.dark.textTheme.apply(
                fontFamily: 'Roboto',
              ),
            ),
            home: ReferenceSamplesScreen(controller: reference),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final render =
          referenceBoundary.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await render.toImage(pixelRatio: 2);
        try {
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            '${output.path}/${entry.key}-references-mic-off.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      });
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Capture setup (optional)'));
      await tester.tap(find.text('Capture setup (optional)'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('List microphones'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final setupImage = await render.toImage(pixelRatio: 2);
        try {
          final bytes = await setupImage.toByteData(
            format: ui.ImageByteFormat.png,
          );
          await File(
            '${output.path}/${entry.key}-reference-setup-mic-off.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
        } finally {
          setupImage.dispose();
        }
      });
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(reference.shutdown);
      reference.dispose();
    }
  });
  testWidgets('render Milestone 3 production shell in both themes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final output = Directory('build/ui-m3-preview')
      ..createSync(recursive: true);
    for (final entry in {
      'phone-dark-home': (const Size(390, 844), AppAppearance.dark, 'home'),
      'phone-light-analysis': (
        const Size(390, 844),
        AppAppearance.light,
        'analysis',
      ),
      'phone-dark-resonance-focus': (
        const Size(390, 844),
        AppAppearance.dark,
        'resonance',
      ),
      'phone-dark-practice': (
        const Size(390, 844),
        AppAppearance.dark,
        'practice',
      ),
      'small-light-history': (
        const Size(320, 640),
        AppAppearance.light,
        'history',
      ),
      'tablet-dark-analysis': (
        const Size(768, 1024),
        AppAppearance.dark,
        'analysis',
      ),
      'desktop-light-home': (
        const Size(1440, 1000),
        AppAppearance.light,
        'home',
      ),
      'desktop-dark-analysis': (
        const Size(1440, 1000),
        AppAppearance.dark,
        'analysis',
      ),
      'desktop-light-practice': (
        const Size(1440, 1000),
        AppAppearance.light,
        'practice',
      ),
      'phone-light-settings': (
        const Size(390, 844),
        AppAppearance.light,
        'settings',
      ),
      'desktop-dark-settings': (
        const Size(1440, 1000),
        AppAppearance.dark,
        'settings',
      ),
    }.entries) {
      tester.view.physicalSize = entry.value.$1;
      final capture = FakeCapture();
      final controller = LiveAnalysisController(
        capture,
        processorFactory: (_) async => FakeProcessor(),
      );
      final store = MemoryPreferencesStore()
        ..encoded = VoicePreferences(
          onboardingComplete: true,
          appearance: entry.value.$2,
        ).withAudioConsent(DateTime.utc(2026, 10, 19)).encode();
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: VoiceLabApp(
            controller: controller,
            preferencesStore: store,
            sessionRepository: EmptySessionRepository(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      switch (entry.value.$3) {
        case 'analysis':
          await tester.tap(find.text('Start Voice Analysis'));
        case 'resonance':
          await tester.tap(find.text('Start Voice Analysis'));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.byTooltip('Expand resonance graph'));
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('Expand resonance graph'));
        case 'practice':
          await tester.ensureVisible(find.text('Explore practice'));
          await tester.tap(find.text('Explore practice'));
        case 'history':
          await tester.tap(find.byType(NavigationDestination).at(3));
        case 'settings':
          await tester.tap(find.byTooltip('Open settings'));
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(capture.capturing, false);
      final render =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await render.toImage(pixelRatio: 1);
        try {
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            '${output.path}/${entry.key}.png',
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
