import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/lab_select.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/core/models/voice_preferences.dart';
import 'package:voice_trainer/features/guided_vowels/guided_vowel_panel.dart';
import 'package:voice_trainer/features/live_analysis/analysis_charts.dart';
import 'package:voice_trainer/features/live_analysis/formant_history_chart.dart';
import 'package:voice_trainer/features/live_analysis/live_analysis_controller.dart';
import 'package:voice_trainer/features/practice_sessions/session_repository.dart';
import 'package:voice_trainer/main.dart';

import 'navigation_ui_test.dart' show settleStopped;
import 'test_doubles.dart';
import 'voice_preferences_test.dart' show MemoryPreferencesStore;

class EmptySessionRepository extends SessionRepository {
  EmptySessionRepository()
    : super(Directory('/private/tmp/unused-session-test'));
  @override
  Future<List<SessionEntry>> list() async => [];
}

Future<LiveAnalysisController> launch(
  WidgetTester tester, {
  MemoryPreferencesStore? store,
  FakeCapture? capture,
}) async {
  final controller = LiveAnalysisController(
    capture ?? FakeCapture(),
    processorFactory: (_) async => FakeProcessor()..next = testFrame(),
  );
  addTearDown(() async {
    await tester.runAsync(controller.shutdown);
    controller.dispose();
  });
  await tester.pumpWidget(
    VoiceLabApp(
      controller: controller,
      sessionRepository: EmptySessionRepository(),
      preferencesStore:
          store ??
          (MemoryPreferencesStore()
            ..encoded = const VoicePreferences(
              onboardingComplete: true,
            ).withAudioConsent(DateTime.utc(2026, 10, 19)).encode()),
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

void main() {
  test('legacy preferences gain system appearance; new options round-trip', () {
    final old =
        jsonDecode(const VoicePreferences(onboardingComplete: true).encode())
            as Map<String, dynamic>;
    old.remove('appearance');
    old.remove('spectrogram');
    final loaded = VoicePreferences.decode(jsonEncode(old));
    expect(loaded.appearance, AppAppearance.system);
    expect(loaded.showSpectrogram, true);
    final saved = VoicePreferences.decode(
      const VoicePreferences(
        appearance: AppAppearance.light,
        showSpectrogram: false,
      ).encode(),
    );
    expect(saved.appearance, AppAppearance.light);
    expect(saved.showSpectrogram, false);
    for (final patch in [
      {'appearance': 'unknown'},
      {'appearance': null},
      {'spectrogram': 1},
    ]) {
      expect(
        () => VoicePreferences.decode(jsonEncode({...old, ...patch})),
        throwsFormatException,
      );
    }
  });
  test('semantic text and accent pairs meet 4.5:1 in both themes', () {
    double contrast(Color first, Color second) {
      final a = first.computeLuminance(), b = second.computeLuminance();
      return ((a > b ? a : b) + .05) / ((a > b ? b : a) + .05);
    }

    for (final theme in [VoiceLabTheme.dark, VoiceLabTheme.light]) {
      final c = theme.colorScheme;
      for (final pair in [
        [c.onSurface, c.surface],
        [c.onSurfaceVariant, c.surface],
        [c.primary, c.surface],
        [c.secondary, c.surface],
        [c.tertiary, c.surface],
        [c.onPrimary, c.primary],
      ]) {
        expect(contrast(pair[0], pair[1]), greaterThanOrEqualTo(4.5));
      }
    }
  });
  testWidgets('Home is mic-off; navigation clears both real-data panels', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final capture = FakeCapture();
    final controller = await launch(tester, capture: capture);
    expect(find.byKey(const ValueKey('home-greeting')), findsOneWidget);
    expect(find.text('Progress & history'), findsOneWidget);
    expect(capture.capturing, false);
    await tester.tap(find.text('Live analysis'));
    await tester.pumpAndSettle();
    expect(capture.capturing, false); // Navigation is not permission/capture.
    await tester.tap(find.text('Start'));
    await tester.pump();
    capture.stream.add(Uint8List(4800));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.pump();
    expect(find.text('180.0 Hz'), findsOneWidget);
    expect(find.text('700 Hz'), findsOneWidget);
    expect(find.byType(FormantHistoryChart), findsOneWidget);
    await tester.tap(find.text('History'));
    await tester.pump();
    await settleStopped(tester, controller);
    expect(find.text('No saved sessions'), findsOneWidget);
    expect(controller.current, isNull);
    expect(controller.pitchTrace, isEmpty);
    expect(capture.capturing, false);
    await tester.tap(find.text('Live'));
    await tester.pumpAndSettle();
    expect(find.text('180.0 Hz'), findsNothing);
    expect(find.text('700 Hz'), findsNothing);
    expect(capture.capturing, false);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'appearance and display settings apply, persist and survive relaunch',
    (tester) async {
      final store = MemoryPreferencesStore()
        ..encoded = const VoicePreferences(
          onboardingComplete: true,
        ).withAudioConsent(DateTime.utc(2026, 10, 19)).encode();
      await launch(tester, store: store);
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      // Appearance sits below the range, practice and graph settings.
      await tester.ensureVisible(
        find.widgetWithText(LabSelect<AppAppearance>, 'System theme'),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(LabSelect<AppAppearance>, 'System theme'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dark theme').last);
      await tester.pumpAndSettle();
      expect((await store.load()).appearance, AppAppearance.dark);
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.dark,
      );
      await tester.ensureVisible(
        find.widgetWithText(SwitchListTile, 'Show live spectrogram'),
      );
      await tester.tap(find.text('Show live spectrogram'));
      await tester.pumpAndSettle();
      expect((await store.load()).showSpectrogram, false);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await launch(tester, store: store);
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.dark,
      );
      await tester.tap(find.text('Live analysis'));
      await tester.pumpAndSettle();
      expect(find.text('Spectrogram'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('system theme and reduced motion follow platform preferences', (
    tester,
  ) async {
    tester.binding.platformDispatcher.platformBrightnessTestValue =
        Brightness.dark;
    tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(
      tester.binding.platformDispatcher.clearPlatformBrightnessTestValue,
    );
    addTearDown(
      tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
    );
    await launch(tester);
    expect(
      Theme.of(
        tester.element(find.byKey(const ValueKey('home-greeting'))),
      ).brightness,
      Brightness.dark,
    );
    expect(
      tester
          .widget<MaterialApp>(find.byType(MaterialApp))
          .themeAnimationDuration,
      Duration.zero,
    );
    expect(
      tester
          .widget<NavigationBar>(find.byType(NavigationBar))
          .animationDuration,
      Duration.zero,
    );
    tester.binding.platformDispatcher.platformBrightnessTestValue =
        Brightness.light;
    await tester.pumpAndSettle();
    expect(
      Theme.of(
        tester.element(find.byKey(const ValueKey('home-greeting'))),
      ).brightness,
      Brightness.light,
    );
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'keyboard focus and unavailable formant semantics stay readable',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await launch(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, isNotNull);
      await tester.tap(find.text('Live analysis'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel(RegExp('Current pitch')), findsOneWidget);
      await tester.ensureVisible(find.byType(FormantValues).first);
      await tester.pumpAndSettle();
      expect(
        find.bySemanticsLabel(RegExp('Estimated formant 1')),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Microphone input level'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      semantics.dispose();
    },
  );
  testWidgets('malformed formant triples remain unavailable', (tester) async {
    for (final values in [
      null,
      <double>[],
      [700.0, double.nan, 2500.0],
      [1100.0, 700.0, 2500.0],
      [700.0, 1100.0, 6000.0],
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: FormantValues(formants: values)),
        ),
      );
      expect(find.text('—'), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    }
  });
  testWidgets(
    'resizing preserves navigation and selected vowel without restarting input',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = await launch(tester);
      await tester.ensureVisible(find.text('Guided vowels'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guided vowels'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('/i/'));
      await tester.pump();
      tester.view.physicalSize = const Size(1280, 900);
      await tester.pumpAndSettle();
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(
        tester
            .widget<NavigationRail>(find.byType(NavigationRail))
            .selectedIndex,
        1,
      );
      expect(find.textContaining('Selected /i/'), findsOneWidget);
      expect(controller.active, false);
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(find.textContaining('Selected /i/'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('permission and stream failures announce an honest error', (
    tester,
  ) async {
    final capture = FakeCapture()..denied = true;
    final controller = await launch(tester, capture: capture);
    await tester.tap(find.text('Live analysis'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(find.text('Permission denied'), findsOneWidget);
    expect(
      find.textContaining('Microphone permission denied.'),
      findsOneWidget,
    );
    capture.denied = false;
    await tester.tap(find.text('Start'));
    await tester.pump();
    capture.stream.addError(StateError('fixture disconnected'));
    await tester.pump();
    for (var i = 0; i < 20 && controller.state == CaptureState.stopping; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    }
    expect(controller.state, CaptureState.error);
    expect(find.textContaining('Microphone stream failed'), findsOneWidget);
    expect(controller.current, isNull);
    expect(capture.capturing, false);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('theme save failure keeps the applied theme and offers retry', (
    tester,
  ) async {
    final store = MemoryPreferencesStore()
      ..encoded = const VoicePreferences(
        onboardingComplete: true,
      ).withAudioConsent(DateTime.utc(2026, 10, 19)).encode()
      ..failSave = true;
    await launch(tester, store: store);
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.widgetWithText(LabSelect<AppAppearance>, 'System theme'),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(LabSelect<AppAppearance>, 'System theme'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Light theme').last);
    await tester.pumpAndSettle();
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.light,
    );
    await tester.ensureVisible(find.text('Retry saving'));
    await tester.pumpAndSettle();
    expect(find.textContaining('could not be saved'), findsOneWidget);
    store.failSave = false;
    await tester.tap(find.text('Retry saving'));
    await tester.pumpAndSettle();
    expect((await store.load()).appearance, AppAppearance.light);
    expect(find.text('Retry saving'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  for (final appearance in [AppAppearance.light, AppAppearance.dark]) {
    testWidgets(
      'all destinations fit small/tablet/desktop at 2x text: ${appearance.name}',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.binding.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(
          tester.binding.platformDispatcher.clearTextScaleFactorTestValue,
        );
        for (final size in [
          const Size(320, 640),
          const Size(390, 844),
          const Size(768, 1024),
          const Size(900, 460),
          const Size(1440, 900),
        ]) {
          tester.view.physicalSize = size;
          final store = MemoryPreferencesStore()
            ..encoded = VoicePreferences(
              onboardingComplete: true,
              appearance: appearance,
            ).withAudioConsent(DateTime.utc(2026, 10, 19)).encode();
          final controller = await launch(tester, store: store);
          expect(tester.takeException(), isNull, reason: 'Home $size');
          final desktop = size.width >= 840 && size.height >= 420;
          // Live, History, Home (Settings is checked below).
          for (final destination in [1, 2, 0]) {
            if (desktop) {
              final rail = tester.widget<NavigationRail>(
                find.byType(NavigationRail),
              );
              rail.onDestinationSelected!(destination);
            } else {
              await tester.tap(
                find.byType(NavigationDestination).at(destination),
              );
            }
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: '$destination $size',
            );
            expect(controller.active, false);
          }
          if (desktop) {
            tester
                .widget<NavigationRail>(find.byType(NavigationRail))
                .onDestinationSelected!(3);
          } else {
            await tester.tap(find.byType(NavigationDestination).at(3));
          }
          await tester.pumpAndSettle();
          expect(find.text('APPEARANCE'), findsOneWidget);
          expect(tester.takeException(), isNull, reason: 'Settings $size');
          await tester.pumpWidget(const SizedBox());
          await tester.runAsync(controller.shutdown);
          controller.dispose();
        }
      },
    );
  }
  testWidgets(
    'expanded analysis hides shell navigation, preserves capture and handles Back',
    (tester) async {
      final capture = FakeCapture();
      final controller = await launch(tester, capture: capture);
      await tester.tap(find.text('Live analysis'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start'));
      await tester.pump();
      capture.stream.add(Uint8List(4800));
      await tester.pump(const Duration(milliseconds: 80));
      final frames = controller.history.length;
      await tester.tap(find.byTooltip('Expand pitch graph'));
      await tester.pump();
      expect(find.byType(NavigationBar), findsNothing);
      expect(controller.active, true);
      expect(controller.history.length, frames);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(controller.active, true);
      await tester.tap(find.text('Stop'));
      await tester.pump();
      await settleStopped(tester, controller);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('mobile Settings tab Back returns Home without capture', (
    tester,
  ) async {
    final controller = await launch(tester);
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    // Settings is a regular destination: navigation stays visible.
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('APPEARANCE'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-greeting')), findsOneWidget);
    expect(controller.active, false);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'resonance focus uses actual triples, preserves input and clears on Stop',
    (tester) async {
      final capture = FakeCapture();
      final controller = await launch(tester, capture: capture);
      await tester.tap(find.text('Live analysis'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start'));
      await tester.pump();
      capture.stream.add(Uint8List(4800));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.ensureVisible(find.byTooltip('Expand resonance graph'));
      await tester.pump();
      await tester.tap(find.byTooltip('Expand resonance graph'));
      await tester.pump();
      expect(find.byType(NavigationBar), findsNothing);
      expect(controller.active, true);
      expect(find.text('700 Hz'), findsOneWidget);
      expect(find.text('Resonance'), findsWidgets);
      expect(find.text('Experimental'), findsNothing);
      await tester.tap(find.text('Stop'));
      await tester.pump();
      await settleStopped(tester, controller);
      expect(find.text('700 Hz'), findsNothing);
      await tester.tap(find.byTooltip('Exit expanded resonance graph'));
      await tester.pump();
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(controller.active, false);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('the Live spectrogram expands to fill the screen', (
    tester,
  ) async {
    final capture = FakeCapture();
    final controller = await launch(tester, capture: capture);
    await tester.tap(find.text('Live analysis'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start'));
    await tester.pump();
    capture.stream.add(Uint8List(4800));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.ensureVisible(find.byTooltip('Expand spectrogram'));
    await tester.pump();
    await tester.tap(find.byTooltip('Expand spectrogram'));
    await tester.pump();
    expect(find.byType(NavigationBar), findsNothing);
    expect(controller.active, true, reason: 'expanding never stops the mic');
    final chart = find.byWidgetPredicate(
      (w) => w is AnalysisChart && w.spectrogram && w.expanded,
    );
    expect(chart, findsOneWidget);
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    expect(tester.getSize(chart).width, screen.width);
    expect(tester.getSize(chart).height, greaterThan(screen.height * .5));
    await tester.tap(find.byTooltip('Exit expanded spectrogram'));
    await tester.pump();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(controller.active, true);
    await tester.tap(find.text('Stop'));
    await tester.pump();
    await settleStopped(tester, controller);
    await tester.pumpWidget(const SizedBox());
  });
}
