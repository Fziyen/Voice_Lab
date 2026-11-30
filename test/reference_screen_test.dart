import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/lab_select.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/features/reference_samples/reference_capture_controller.dart';
import 'package:voice_trainer/features/reference_samples/reference_samples_screen.dart';

import 'reference_capture_test.dart' show MemoryReferenceStore;
import 'reference_media_test.dart'
    show FakePlayback, FakeExport, fixtureSample, fixtureFiles;
import 'reference_setup_test.dart' show SelectableFixtureCapture;
import 'test_doubles.dart';

void main() {
  testWidgets(
    'first-run agreement enables setup without another consent control',
    (tester) async {
      final capture = SelectableFixtureCapture();
      final controller = ReferenceCaptureController(
        capture,
        MemoryReferenceStore(),
        audioConsentAcceptedAt: DateTime.utc(2026),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: VoiceLabTheme.dark,
          home: ReferenceSamplesScreen(controller: controller),
        ),
      );
      await tester.ensureVisible(find.text('Capture setup (optional)'));
      await tester.tap(find.text('Capture setup (optional)'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'List microphones'),
            )
            .onPressed,
        isNotNull,
      );
      expect(find.byType(CheckboxListTile), findsNothing);
      await tester.ensureVisible(find.text('List microphones'));
      await tester.tap(find.text('List microphones'));
      await tester.pumpAndSettle();
      expect(capture.lists, 1);
      expect(capture.streams, isEmpty);
      await tester.ensureVisible(find.byType(LabSelect<String>));
      await tester.tap(find.byType(LabSelect<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Synthetic fixture microphone').last);
      await tester.pumpAndSettle();
      expect(controller.selectedInput!.id, 'fixture-mic');
      await tester.ensureVisible(
        find.byKey(const Key('reference-distance-note')),
      );
      await tester.enterText(
        find.byKey(const Key('reference-distance-note')),
        'NaN',
      );
      await tester.pump();
      expect(controller.canRecord, false);
      await tester.enterText(
        find.byKey(const Key('reference-distance-note')),
        '20',
      );
      await tester.pump();
      await tester.ensureVisible(find.text('Record vowel'));
      await tester.tap(find.text('Record vowel'));
      await tester.pump();
      capture.stream.add(Uint8List(288000));
      await tester.runAsync(controller.stop);
      await tester.pumpAndSettle();
      expect(controller.take!.setup.distanceCm, 20);
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('reference-distance-note')),
            )
            .enabled,
        false,
      );
      expect(find.textContaining('actual route unverified'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(controller.shutdown);
      controller.dispose();
    },
  );
  testWidgets('saved playback controls and explicit export confirmation', (
    tester,
  ) async {
    final capture = FakeCapture();
    final store = MemoryReferenceStore()
      ..saved.add(fixtureSample)
      ..files = fixtureFiles();
    final playback = FakePlayback();
    final exporter = FakeExport();
    final controller = ReferenceCaptureController(
      capture,
      store,
      playback: playback,
      exporter: exporter,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: VoiceLabTheme.dark,
        home: ReferenceSamplesScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Play saved sample'));
    await tester.tap(find.text('Play saved sample'));
    await tester.pumpAndSettle();
    expect(find.text('Stop playback'), findsOneWidget);
    expect(capture.capturing, false);
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Export ZIP'),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('Stop playback'));
    await tester.pump();
    await tester.pumpAndSettle();
    for (var i = 0; i < 100 && controller.busy; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(controller.busy, false);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Export ZIP'));
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Export ZIP'),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.text('Export ZIP'));
    await tester.pumpAndSettle();
    expect(find.text('Export a private reference copy?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(exporter.calls, 0);
    await tester.tap(find.text('Export ZIP'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose destination'));
    await tester.pumpAndSettle();
    // Isolate completions need real time; flush Flutter microtasks between
    // waits instead of awaiting a Future already entered in the fake zone.
    for (var i = 0; i < 100 && controller.mediaBusy; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(exporter.calls, 1);
    expect(store.writes, 0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(controller.shutdown);
    controller.dispose();
    await playback.events.close();
  });
  testWidgets('Back and close await mic release without saving or resuming', (
    tester,
  ) async {
    final capture = FakeCapture();
    final store = MemoryReferenceStore();
    final controller = ReferenceCaptureController(capture, store);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) =>
                      ReferenceSamplesScreen(controller: controller),
                ),
              ),
              child: const Text('Open recorder'),
            ),
          ),
        ),
      ),
    );
    for (final closeWithBack in [false, true]) {
      await tester.tap(find.text('Open recorder'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await controller.setConsent(true);
        await controller.start();
      });
      await tester.pump();
      expect(capture.capturing, true);
      await tester.runAsync(() async {
        if (closeWithBack) {
          await tester.binding.handlePopRoute();
        } else {
          await tester.tap(find.byTooltip('Close reference samples'));
        }
        await controller.discard();
      });
      await tester.pumpAndSettle();
      expect(
        find.text('Open recorder'),
        findsOneWidget,
        reason: 'closeWithBack=$closeWithBack',
      );
      expect(capture.capturing, false);
      expect(controller.take, isNull);
      expect(store.writes, 0);
    }
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(controller.shutdown);
    controller.dispose();
  });
  testWidgets(
    'first-run agreement, review, explicit Save and Delete controls',
    (tester) async {
      final capture = FakeCapture();
      final store = MemoryReferenceStore();
      final controller = ReferenceCaptureController(
        capture,
        store,
        audioConsentAcceptedAt: DateTime.utc(2026),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: VoiceLabTheme.dark,
          home: ReferenceSamplesScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Record vowel'),
            )
            .onPressed,
        isNotNull,
      );
      expect(find.byType(CheckboxListTile), findsNothing);
      await tester.ensureVisible(find.text('Record vowel'));
      await tester.tap(find.text('Record vowel'));
      await tester.pump();
      capture.stream.add(Uint8List(288000));
      await tester.runAsync(() async {
        await tester.tap(find.text('Stop take'));
        await controller.stop();
      });
      await tester.pumpAndSettle();
      expect(find.text('Review unsaved take'), findsOneWidget);
      expect(store.writes, 0);
      await tester.ensureVisible(find.text('Save sample'));
      await tester.tap(find.text('Save sample'));
      await tester.pumpAndSettle();
      expect(store.writes, 1);
      expect(find.textContaining('Unreviewed'), findsOneWidget);
      await tester.ensureVisible(find.byTooltip('Delete sample test-id'));
      await tester.tap(find.byTooltip('Delete sample test-id'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep'));
      await tester.pumpAndSettle();
      expect(store.deletions, 0);
      await tester.tap(find.byTooltip('Delete sample test-id'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(store.deletions, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(controller.shutdown);
      controller.dispose();
    },
  );
  testWidgets('missing first-run agreement leaves recording unavailable', (
    tester,
  ) async {
    final capture = FakeCapture();
    final controller = ReferenceCaptureController(
      capture,
      MemoryReferenceStore(),
    );
    await tester.pumpWidget(
      MaterialApp(home: ReferenceSamplesScreen(controller: controller)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(
      find.text(
        'Complete the microphone and local-recording setup before recording.',
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Record vowel'),
          )
          .onPressed,
      isNull,
    );
    expect(capture.streams, isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(controller.shutdown);
    controller.dispose();
  });
  testWidgets(
    'background discards unsaved review and never automatically resumes',
    (tester) async {
      final capture = FakeCapture();
      final store = MemoryReferenceStore();
      final controller = ReferenceCaptureController(capture, store);
      await tester.pumpWidget(
        MaterialApp(home: ReferenceSamplesScreen(controller: controller)),
      );
      await tester.runAsync(() async {
        await controller.setConsent(true);
        await controller.start();
        capture.stream.add(Uint8List(288000));
        await controller.stop();
      });
      await tester.pumpAndSettle();
      expect(controller.take, isNotNull);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.runAsync(controller.discard);
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(controller.take, isNull);
      expect(capture.capturing, false);
      expect(store.writes, 0);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(controller.shutdown);
      controller.dispose();
    },
  );
  testWidgets(
    'reference form fits small phones, landscape and desktop at 2x text',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final size in [
        const Size(320, 640),
        const Size(640, 360),
        const Size(1280, 1000),
      ]) {
        tester.view.physicalSize = size;
        final store = MemoryReferenceStore()
          ..saved.add(fixtureSample)
          ..files = fixtureFiles();
        final playback = FakePlayback();
        final controller = ReferenceCaptureController(
          SelectableFixtureCapture(),
          store,
          playback: playback,
          exporter: FakeExport(),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: VoiceLabTheme.dark,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: ReferenceSamplesScreen(controller: controller),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$size / 2x text');
        await tester.ensureVisible(find.text('Capture setup (optional)'));
        await tester.tap(find.text('Capture setup (optional)'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('reference-distance-note')),
        );
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: '$size / expanded setup / 2x text',
        );
        await tester.ensureVisible(find.text('Saved on this device'));
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: '$size / scrolled / 2x text',
        );
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(controller.shutdown);
        controller.dispose();
        await playback.events.close();
      }
    },
  );
}
