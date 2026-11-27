import 'dart:async';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/core/audio/audio_capture_service.dart';
import 'package:voice_trainer/features/reference_samples/reference_capture_controller.dart';
import 'reference_capture_test.dart' show MemoryReferenceStore;
import 'test_doubles.dart';

class SelectableFixtureCapture extends FakeCapture
    implements InputSelectableCapture {
  @override
  bool supportsInputSelection = true;
  int lists = 0;
  bool denyList = false;
  Completer<void>? pendingList;
  CaptureInput? selected;
  List<CaptureInput> devices = const [
    CaptureInput('fixture-mic', 'Synthetic fixture microphone'),
  ];
  @override
  Future<List<CaptureInput>> listInputs() async {
    lists++;
    await pendingList?.future;
    if (denyList) throw MicrophoneDenied();
    return devices;
  }

  @override
  void selectInput(CaptureInput? input) {
    selected = input;
  }

  @override
  Future<CaptureSession> start() async {
    if (selected != null && !devices.any((d) => d.id == selected!.id)) {
      throw StateError('Fixture input removed');
    }
    final source = await super.start();
    return CaptureSession(
      CaptureFormat(
        48000,
        1,
        'SYNTHETIC TEST ONLY',
        diagnostics: CaptureDiagnostics(
          adapter: 'Synthetic fixture adapter',
          requestedInput: selected,
        ),
      ),
      source.pcm,
    );
  }
}

void main() {
  late SelectableFixtureCapture capture;
  late MemoryReferenceStore store;
  late ReferenceCaptureController controller;
  setUp(() {
    capture = SelectableFixtureCapture();
    store = MemoryReferenceStore();
    controller = ReferenceCaptureController(capture, store);
  });
  tearDown(() async {
    await controller.shutdown();
    controller.dispose();
  });
  test(
    'enumeration is consent-gated, idle-only and never starts PCM',
    () async {
      await controller.listInputs();
      expect(capture.lists, 0);
      await controller.setConsent(true);
      await controller.listInputs();
      controller.selectInput(controller.inputs.single);
      expect(capture.selected!.id, 'fixture-mic');
      expect(capture.streams, isEmpty);
      expect(store.writes, 0);
      await controller.start();
      await controller.listInputs();
      controller.selectInput(null);
      expect(capture.lists, 1);
      expect(capture.selected, isNotNull);
    },
  );
  test(
    'late enumeration after consent withdrawal cannot publish or start capture',
    () async {
      await controller.setConsent(true);
      capture.pendingList = Completer<void>();
      final pending = controller.listInputs();
      expect(controller.canRecord, false);
      final withdrawal = controller.setConsent(false);
      capture.pendingList!.complete();
      await pending;
      await withdrawal;
      expect(controller.inputs, isEmpty);
      expect(capture.streams, isEmpty);
      expect(controller.listingInputs, false);
      expect(controller.inputMessage, contains('cancelled'));
    },
  );
  test(
    'listing denial is recoverable without toggling consent or starting PCM',
    () async {
      await controller.setConsent(true);
      capture.denyList = true;
      await controller.listInputs();
      expect(controller.inputMessage, contains('permission denied'));
      capture.denyList = false;
      await controller.listInputs();
      expect(controller.inputs, hasLength(1));
      expect(capture.streams, isEmpty);
    },
  );
  test(
    'removed input remains explicit; default requires user selection',
    () async {
      await controller.setConsent(true);
      await controller.listInputs();
      controller.selectInput(controller.inputs.single);
      capture.devices = const [];
      await controller.listInputs();
      expect(controller.selectedInput, isNotNull);
      expect(controller.inputMessage, contains('no longer listed'));
      await controller.start();
      expect(capture.streams, isEmpty);
      expect(controller.state, ReferenceCaptureState.error);
      controller.selectInput(null);
      await controller.start();
      expect(capture.capturing, true);
    },
  );
  test('invalid optional setup blocks Record; blank remains unknown', () async {
    await controller.setConsent(true);
    for (final distance in ['NaN', 'Infinity', '0', '-1', '201', 'bad']) {
      controller.setSetup(distance: distance);
      expect(controller.canRecord, false, reason: distance);
    }
    controller.setSetup(distance: '');
    expect(controller.canRecord, true);
    expect(controller.setup.toJson()['distance_cm'], isNull);
    controller.setSetup(microphone: 'x' * 161);
    expect(controller.canRecord, false);
    controller.setSetup(
      microphone: 'Fixture input',
      distance: '15.5',
      environment: 'Fixture room',
    );
    expect(controller.canRecord, true);
    expect(controller.setup.distanceCm, 15.5);
  });
  test(
    'take snapshots notes/input; review edits cannot relabel recorded setup',
    () async {
      await controller.setConsent(true);
      await controller.listInputs();
      controller.selectInput(controller.inputs.single);
      controller.setSetup(
        microphone: 'Fixture setup',
        distance: '20',
        environment: 'Test only',
      );
      await controller.start();
      capture.stream.add(Uint8List(288000));
      controller.setSetup(distance: '30'); // Busy: ignored.
      await controller.stop();
      controller.setSetup(distance: '40'); // Unsaved review: ignored.
      controller.selectInput(null);
      expect(controller.take!.setup.distanceCm, 20);
      expect(
        controller.take!.format.diagnostics!.requestedInput!.id,
        'fixture-mic',
      );
      expect(controller.canConfigureSetup, false);
      await controller.discard();
      controller.setSetup(distance: '40');
      expect(controller.setup.distanceCm, 40);
    },
  );
}
