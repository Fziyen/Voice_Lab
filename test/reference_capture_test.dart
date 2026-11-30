import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/core/audio/audio_capture_service.dart';
import 'package:voice_trainer/features/reference_samples/reference_capture_controller.dart';
import 'package:voice_trainer/features/reference_samples/reference_files.dart';
import 'package:voice_trainer/features/reference_samples/reference_sample_store.dart';
import 'package:voice_trainer/features/reference_samples/reference_take.dart';

import 'test_doubles.dart';

class MemoryReferenceStore implements ReferenceSampleStore {
  ReferenceFiles? files;
  Completer<void>? pendingRead;
  @override
  Future<ReferenceFiles> readFiles(String id) async {
    await pendingRead?.future;
    return files ?? (throw StateError('No fixture files'));
  }

  int writes = 0, deletions = 0;
  bool failSave = false, failDelete = false;
  Completer<void>? pending;
  final saved = <SavedReferenceSample>[];
  @override
  Future<SavedReferenceSample> save(
    ReferenceTake take, {
    required bool Function() cancelled,
  }) async {
    writes++;
    await pending?.future;
    if (failSave) throw StateError('Test write failure');
    // Simulates a commit that finishes as lifecycle revokes the pending save.
    final sample = SavedReferenceSample(
      'test-id',
      take.vowel,
      take.seconds,
      'test-date',
      'test-directory',
    );
    saved.add(sample);
    return sample;
  }

  @override
  Future<List<SavedReferenceSample>> list() async => List.of(saved);
  @override
  Future<void> delete(String id) async {
    if (failDelete) throw StateError('Test delete failure');
    deletions++;
    saved.removeWhere((s) => s.id == id);
  }
}

class FormatCapture extends FakeCapture {
  FormatCapture(this.format);
  final CaptureFormat format;
  @override
  Future<CaptureSession> start() async {
    final session = await super.start();
    return CaptureSession(format, session.pcm);
  }
}

void main() {
  late FakeCapture capture;
  late MemoryReferenceStore store;
  late ReferenceCaptureController controller;
  setUp(() {
    capture = FakeCapture();
    store = MemoryReferenceStore();
    controller = ReferenceCaptureController(capture, store);
  });
  tearDown(() async {
    await controller.shutdown();
    controller.dispose();
  });
  Future<void> take({int bytes = 48000 * 2 * 3}) async {
    await controller.setConsent(true);
    await controller.start();
    capture.stream.add(Uint8List(bytes)); // Explicit synthetic silence fixture.
    await controller.stop();
  }

  test('reentrant discard shares cleanup instead of releasing twice', () async {
    Future<void>? nested;
    var requested = false;
    controller.addListener(() {
      if (controller.state == ReferenceCaptureState.stopping && !requested) {
        requested = true;
        nested = controller.discard();
      }
    });
    final first = controller.discard();
    await Future.wait([first, nested!]);
    expect(identical(first, nested), true);
    expect(capture.stops, 1);
  });

  test('consent revocation during Starting cannot open microphone', () async {
    await controller.setConsent(true);
    Future<void>? revoked;
    controller.addListener(() {
      if (controller.state == ReferenceCaptureState.starting &&
          revoked == null) {
        revoked = controller.setConsent(false);
      }
    });
    await controller.start();
    await revoked;
    expect(capture.streams, isEmpty);
    expect(capture.capturing, false);
    expect(controller.take, isNull);
    expect(store.writes, 0);
  });

  test('permission/capture never starts without affirmative consent', () async {
    await controller.start();
    expect(capture.streams, isEmpty);
    expect(store.writes, 0);
    controller.setIdentity(participant: '../invalid');
    await controller.setConsent(true);
    await controller.start();
    expect(capture.streams, isEmpty);
  });
  test(
    'first-run agreement survives identity edits and retains its receipt date',
    () async {
      final acceptedAt = DateTime.utc(2026, 10, 19);
      final agreed = ReferenceCaptureController(
        capture,
        store,
        audioConsentAcceptedAt: acceptedAt,
      );
      try {
        expect(agreed.canRecord, true);
        expect(capture.streams, isEmpty);
        agreed.setIdentity(
          participant: 'my-voice',
          session: 'practice-02',
          vowel: 'u',
        );
        expect(agreed.canRecord, true);
        await agreed.start();
        capture.stream.add(Uint8List(288000));
        await agreed.stop();
        expect(agreed.take!.consentAt, acceptedAt);
        expect(agreed.take!.firstRunConsent, true);
        await agreed.setConsent(false);
        agreed.setIdentity(session: 'practice-03');
        expect(agreed.canRecord, false);
        expect(agreed.take, isNull);
      } finally {
        await agreed.shutdown();
        agreed.dispose();
      }
    },
  );
  test(
    'Stop keeps only unsaved take; Save is the only persistence action',
    () async {
      await take();
      expect(capture.capturing, false);
      expect(controller.take!.seconds, 3);
      expect(controller.take!.summary.rmsDb, isNull);
      expect(store.writes, 0);
      await controller.save();
      expect(store.writes, 1);
      expect(controller.take, isNull);
      expect(controller.samples.single.vowel, 'a');
    },
  );
  test('short take cannot be saved; vowel/identity edits clear it', () async {
    await take(bytes: 96000);
    expect(controller.canSave, false);
    await controller.save();
    expect(store.writes, 0);
    controller.setIdentity(vowel: 'i');
    expect(controller.take, isNull);
    controller.setIdentity(participant: 'participant-02');
    expect(controller.consent, false);
  });
  test(
    'late permission after discard releases microphone without review',
    () async {
      capture.permission = Completer<void>();
      await controller.setConsent(true);
      final starting = controller.start();
      final discard = controller.discard();
      expect(controller.canRecord, false);
      capture.permission!.complete();
      await starting;
      await discard;
      expect(capture.capturing, false);
      expect(controller.take, isNull);
      expect(store.writes, 0);
    },
  );
  test(
    'consent withdrawal clears recording and review, never deletes earlier saved files',
    () async {
      await take();
      await controller.save();
      await take();
      await controller.setConsent(false);
      expect(controller.take, isNull);
      expect(controller.seconds, 0);
      expect(capture.capturing, false);
      expect(store.saved.length, 1);
    },
  );
  test(
    'discard during review preparation cannot resurrect unsaved PCM',
    () async {
      await controller.setConsent(true);
      await controller.start();
      capture.stream.add(Uint8List(288000));
      final stopping = controller.stop();
      final discard = controller.discard();
      await stopping;
      await discard;
      expect(controller.take, isNull);
      expect(controller.state, ReferenceCaptureState.ready);
    },
  );
  test(
    'stream failure discards audio; permission denied remains retryable',
    () async {
      capture.denied = true;
      await controller.setConsent(true);
      await controller.start();
      expect(controller.state, ReferenceCaptureState.error);
      expect(capture.capturing, false);
      capture.denied = false;
      await controller.start();
      capture.stream.add(Uint8List(96000));
      capture.stream.addError(StateError('test disconnect'));
      await controller.discard();
      expect(controller.take, isNull);
      expect(capture.capturing, false);
      expect(store.writes, 0);
    },
  );
  test(
    'missing PCM stops and discards rather than leaving capture running',
    () async {
      await controller.setConsent(true);
      await controller.start();
      await Future<void>.delayed(const Duration(milliseconds: 2200));
      expect(controller.state, ReferenceCaptureState.error);
      expect(capture.capturing, false);
      expect(controller.take, isNull);
      expect(store.writes, 0);
    },
  );
  test(
    'six-second bound truncates oversized chunk and stops capture',
    () async {
      await controller.setConsent(true);
      await controller.start();
      capture.stream.add(Uint8List(48000 * 2 * 20));
      await controller.stop();
      expect(controller.take!.seconds, 6);
      expect(controller.take!.pcm.length, 576000);
      expect(capture.capturing, false);
      expect(store.writes, 0);
    },
  );
  test(
    'actual stereo format and arbitrary byte chunks remain intact',
    () async {
      await controller.shutdown();
      controller.dispose();
      capture = FormatCapture(
        const CaptureFormat(44100, 2, 'Synthetic stereo'),
      );
      controller = ReferenceCaptureController(capture, store);
      await controller.setConsent(true);
      await controller.start();
      final bytes = Uint8List(44100 * 4 * 3 + 1);
      bytes[0] = 17;
      bytes[1] = 32;
      bytes[2] = 5;
      bytes[3] = 3;
      capture.stream.add(Uint8List.sublistView(bytes, 0, 1));
      capture.stream.add(Uint8List.sublistView(bytes, 1));
      await controller.stop();
      expect(controller.take!.format.sampleRate, 44100);
      expect(controller.take!.format.channels, 2);
      expect(controller.take!.seconds, 3);
      expect(controller.take!.pcm.take(4), bytes.take(4));
    },
  );
  test(
    'cancelled save removes its newly committed file; duplicate Save is ignored',
    () async {
      await take();
      store.pending = Completer<void>();
      final saving = controller.save();
      await controller.save();
      final discard = controller.discard();
      store.pending!.complete();
      await saving;
      await discard;
      expect(store.writes, 1);
      expect(store.deletions, 1);
      expect(store.saved, isEmpty);
      expect(controller.take, isNull);
    },
  );
  test('save failure permits retry without automatic writing', () async {
    await take();
    store.failSave = true;
    await controller.save();
    expect(controller.take, isNotNull);
    expect(controller.canSave, true);
    store.failSave = false;
    await controller.save();
    expect(store.saved.length, 1);
  });
  test(
    'failed cancellation cleanup is surfaced rather than claiming deletion',
    () async {
      await take();
      store.pending = Completer<void>();
      store.failDelete = true;
      final saving = controller.save();
      final discard = controller.discard();
      store.pending!.complete();
      await saving;
      await discard;
      expect(controller.storageError, contains('remaining file'));
      expect(store.saved.length, 1);
    },
  );
}
