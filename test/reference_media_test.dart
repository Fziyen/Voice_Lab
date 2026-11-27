import 'dart:async';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/core/audio/local_playback_service.dart';
import 'package:voice_trainer/features/reference_samples/reference_capture_controller.dart';
import 'package:voice_trainer/features/reference_samples/reference_export_service.dart';
import 'package:voice_trainer/features/reference_samples/reference_files.dart';
import 'package:voice_trainer/features/reference_samples/reference_sample_store.dart';
import 'reference_capture_test.dart' show MemoryReferenceStore;
import 'test_doubles.dart';

class FakePlayback implements LocalPlaybackService {
  final events = StreamController<void>.broadcast(sync: true);
  Completer<void>? pending;
  bool active = false, failPlay = false, failStop = false, failDispose = false;
  int plays = 0, stops = 0, disposals = 0;
  void Function()? onPlay;
  @override
  Stream<void> get completed => events.stream;
  @override
  Future<void> play(String absolutePath) async {
    plays++;
    onPlay?.call();
    await pending?.future;
    if (failPlay) throw StateError('Fixture playback failure');
    active = true;
  }

  @override
  Future<void> stop() async {
    stops++;
    if (failStop) throw StateError('Fixture stop failure');
    active = false;
  }

  @override
  Future<void> dispose() async {
    disposals++;
    if (failDispose) throw StateError('Fixture dispose failure');
    active = false;
  }
}

class FakeExport implements ReferenceExportService {
  int calls = 0;
  bool result = true, fail = false;
  Uint8List? bytes;
  Completer<bool>? pending;
  @override
  Future<bool> saveZip(String suggestedName, Uint8List bytes) async {
    calls++;
    this.bytes = bytes;
    if (fail) throw StateError('Fixture picker failure');
    return pending == null ? result : await pending!.future;
  }
}

const fixtureSample = SavedReferenceSample(
  'fixture',
  'a',
  3,
  'fixture-date',
  '/fixture-only',
);
ReferenceFiles fixtureFiles() => ReferenceFiles('/fixture-only/sample.wav', {
  for (final name in referenceFileNames) name: Uint8List.fromList([1, 2, 3]),
}); // Deliberately fake bytes: only coordinator tests bypass the real store.

class FailingStopCapture extends FakeCapture {
  @override
  Future<void> stop() async => throw StateError('Fixture mic Stop failure');
}

void main() {
  late FakeCapture capture;
  late MemoryReferenceStore store;
  late FakePlayback playback;
  late FakeExport exporter;
  late ReferenceCaptureController controller;
  setUp(() async {
    capture = FakeCapture();
    store = MemoryReferenceStore()
      ..saved.add(fixtureSample)
      ..files = fixtureFiles();
    playback = FakePlayback();
    exporter = FakeExport();
    controller = ReferenceCaptureController(
      capture,
      store,
      playback: playback,
      exporter: exporter,
    );
    await controller.loadSamples();
    await controller.setConsent(true);
  });
  tearDown(() async {
    playback.failStop = playback.failDispose = false;
    await controller.shutdown();
    controller.dispose();
    await playback.events.close();
  });
  test(
    'saved playback releases mic first and blocks capture/save/delete/export',
    () async {
      playback.onPlay = () => expect(capture.capturing, false);
      await controller.playSample(fixtureSample);
      expect(playback.active, true);
      expect(controller.canRecord, false);
      expect(controller.canExport(fixtureSample), false);
      await controller.start();
      await controller.deleteSample(fixtureSample.id);
      expect(capture.streams, isEmpty);
      expect(store.deletions, 0);
      await controller.stopPlayback();
      expect(playback.active, false);
      await controller.start();
      expect(capture.capturing, true);
      await controller.playSample(fixtureSample);
      expect(playback.plays, 1);
    },
  );
  test(
    'completion restores idle without automatically starting capture',
    () async {
      await controller.playSample(fixtureSample);
      playback.active = false;
      playback.events.add(null);
      expect(controller.playingId, isNull);
      expect(controller.canRecord, true);
      expect(capture.streams, isEmpty);
    },
  );
  test(
    'native playback event error stops output and keeps a visible failure',
    () async {
      await controller.playSample(fixtureSample);
      playback.events.addError(StateError('Fixture event failure'));
      await Future<void>.delayed(Duration.zero);
      expect(playback.active, false);
      expect(controller.mediaMessage, contains('Playback failed'));
      expect(capture.streams, isEmpty);
    },
  );
  test('background waits for late native play then stops it', () async {
    playback.pending = Completer<void>();
    final play = controller.playSample(fixtureSample);
    await Future<void>.delayed(Duration.zero);
    expect(playback.plays, 1);
    final discard = controller.discard();
    expect(controller.canRecord, false);
    playback.pending!.complete();
    await play;
    await discard;
    expect(playback.active, false);
    expect(controller.playingId, isNull);
    expect(capture.capturing, false);
  });
  test('background cancels file verification before native play', () async {
    store.pendingRead = Completer<void>();
    final play = controller.playSample(fixtureSample);
    final discard = controller.discard();
    store.pendingRead!.complete();
    await play;
    await discard;
    expect(playback.plays, 0);
  });
  test(
    'play/stop errors release player; irrecoverable release blocks capture',
    () async {
      playback.failPlay = true;
      await controller.playSample(fixtureSample);
      expect(controller.mediaMessage, contains('Cannot play'));
      expect(controller.canRecord, true);
      playback.failPlay = false;
      await controller.playSample(fixtureSample);
      playback.failStop = playback.failDispose = true;
      await controller.stopPlayback();
      expect(controller.canRecord, false);
      expect(controller.mediaMessage, contains('Unable to release'));
    },
  );
  test(
    'export requires confirmation and never writes through the capture store',
    () async {
      await controller.exportSample(fixtureSample, privateCopyConfirmed: false);
      expect(exporter.calls, 0);
      await controller.exportSample(fixtureSample, privateCopyConfirmed: true);
      expect(exporter.calls, 1);
      expect(exporter.bytes!.take(2), [0x50, 0x4b]);
      expect(store.writes, 0);
      expect(capture.capturing, false);
      expect(controller.mediaMessage, contains('remains unreviewed'));
    },
  );
  test(
    'background cancels export verification before picker hand-off',
    () async {
      store.pendingRead = Completer<void>();
      final export = controller.exportSample(
        fixtureSample,
        privateCopyConfirmed: true,
      );
      await controller.discard();
      store.pendingRead!.complete();
      await export;
      expect(exporter.calls, 0);
      expect(controller.mediaMessage, contains('Export cancelled before'));
    },
  );
  test(
    'Save dialog owns cancellation once handed off, even on background',
    () async {
      exporter.pending = Completer<bool>();
      final export = controller.exportSample(
        fixtureSample,
        privateCopyConfirmed: true,
      );
      // ZIP is encoded off-thread; wait for the explicit hand-off, not a timer guess.
      while (exporter.calls == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      await controller.discard();
      expect(controller.canRecord, false);
      exporter.pending!.complete(true);
      await export;
      expect(controller.mediaMessage, contains('Private copy exported'));
      expect(controller.canRecord, true);
    },
  );
  test(
    'picker cancel/error do not claim success or delete source files',
    () async {
      exporter.result = false;
      await controller.exportSample(fixtureSample, privateCopyConfirmed: true);
      expect(controller.mediaMessage, contains('cancelled'));
      exporter.fail = true;
      await controller.exportSample(fixtureSample, privateCopyConfirmed: true);
      expect(controller.mediaMessage, contains('Export failed'));
      expect(store.deletions, 0);
    },
  );
  test('incomplete/unknown samples never reach player or picker', () async {
    const incomplete = SavedReferenceSample(
      'fixture',
      '?',
      0,
      '',
      '',
      incomplete: true,
    );
    await controller.playSample(incomplete);
    await controller.exportSample(incomplete, privateCopyConfirmed: true);
    const unknown = SavedReferenceSample('unknown', 'a', 3, '', '');
    await controller.playSample(unknown);
    await controller.exportSample(unknown, privateCopyConfirmed: true);
    expect(playback.plays, 0);
    expect(exporter.calls, 0);
  });
  test(
    'uncertain microphone Stop disposes input and prevents media hand-off',
    () async {
      final failedCapture = FailingStopCapture()..capturing = true;
      final isolated = ReferenceCaptureController(
        failedCapture,
        store,
        playback: playback,
        exporter: exporter,
      );
      await isolated.loadSamples();
      await isolated.playSample(fixtureSample);
      expect(failedCapture.disposed, true);
      expect(failedCapture.capturing, false);
      expect(playback.plays, 0);
      await isolated.exportSample(fixtureSample, privateCopyConfirmed: true);
      expect(exporter.calls, 0);
      await isolated.shutdown();
      isolated.dispose();
    },
  );
}
