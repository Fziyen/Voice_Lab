// Adapter contract tests with a fake platform; no real mic/OS permission calls.
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:record/record.dart';
import 'package:voice_trainer/core/audio/audio_capture_service.dart';
import 'package:voice_trainer/core/audio/record_audio_capture_service.dart';

class FixtureRecordPlatform extends RecordPlatform {
  bool allowed = true;
  int permissionCalls = 0, starts = 0, lists = 0;
  List<InputDevice> devices = const [
    InputDevice(id: 'fixture-mic', label: 'Synthetic fixture input'),
  ];
  RecordConfig? config;
  @override
  Future<void> create(String recorderId) async {}
  @override
  Future<void> dispose(String recorderId) async {}
  @override
  Future<bool> hasPermission(String recorderId, {bool request = true}) async {
    permissionCalls++;
    return allowed;
  }

  @override
  Future<List<InputDevice>> listInputDevices(String recorderId) async {
    lists++;
    return devices;
  }

  @override
  Future<Stream<Uint8List>> startStream(
    String recorderId,
    RecordConfig config,
  ) async {
    starts++;
    this.config = config;
    return const Stream<Uint8List>.empty();
  }

  @override
  Stream<RecordState> onStateChanged(String recorderId) =>
      const Stream<RecordState>.empty();
  @override
  Future<String?> stop(String recorderId) async => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
    'Unexpected fake-platform method: ${invocation.memberName}',
  );
}

void main() {
  late RecordPlatform original;
  late FixtureRecordPlatform platform;
  late RecordAudioCaptureService service;
  setUp(() {
    original = RecordPlatform.instance;
    platform = FixtureRecordPlatform();
    RecordPlatform.instance = platform;
    service = RecordAudioCaptureService();
  });
  tearDown(() async {
    await service.dispose();
    RecordPlatform.instance = original;
  });
  final selection =
      Platform.isMacOS || Platform.isAndroid || Platform.isWindows;
  test(
    'listing checks permission but does not start PCM; denial yields no devices',
    () async {
      final inputs = await service.listInputs();
      expect(inputs.single.id, 'fixture-mic');
      expect(platform.permissionCalls, 1);
      expect(platform.starts, 0);
      platform.allowed = false;
      await expectLater(service.listInputs(), throwsA(isA<MicrophoneDenied>()));
      expect(platform.lists, 1);
    },
    skip: !selection,
  );
  test(
    'selected input enters native config; route/hardware observations stay unknown',
    () async {
      final input = (await service.listInputs()).single;
      service.selectInput(input);
      final session = await service.start();
      expect(platform.config!.device!.id, input.id);
      expect(platform.config!.autoGain, false);
      expect(platform.config!.echoCancel, false);
      expect(platform.config!.noiseSuppress, false);
      expect(platform.config!.encoder, AudioEncoder.pcm16bits);
      expect(session.format.sampleRate, 48000);
      final metadata = session.format.diagnostics!.toJson();
      expect(metadata['requested_input'], {
        'id': input.id,
        'label': input.label,
      });
      expect(metadata['actual_input'], isNull);
      expect(metadata['hardware_sample_rate'], isNull);
      expect(metadata['os_processing_verified'], false);
      expect(() => service.selectInput(null), throwsStateError);
      await expectLater(service.listInputs(), throwsStateError);
      await service.stop();
      service.selectInput(null);
      expect(
        (await service.start()).format.diagnostics!.requestedInput,
        isNull,
      );
      expect(platform.config!.device, isNull);
      await service.stop();
    },
    skip: !selection,
  );
  test(
    'removed selection fails before capture; never falls back silently',
    () async {
      service.selectInput((await service.listInputs()).single);
      platform.devices = const [];
      await expectLater(service.start(), throwsStateError);
      expect(platform.starts, 0);
      service.selectInput(null);
      await service.start();
      expect(platform.starts, 1);
      await service.stop();
    },
    skip: !selection,
  );
  test(
    'duplicate IDs normalized; oversized device metadata rejected',
    () async {
      platform.devices = [platform.devices.single, platform.devices.single];
      expect(await service.listInputs(), hasLength(1));
      platform.devices = [InputDevice(id: 'fixture', label: 'x' * 161)];
      await expectLater(service.listInputs(), throwsFormatException);
      expect(platform.starts, 0);
    },
    skip: !selection,
  );
}
