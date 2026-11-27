import 'package:record/record.dart';

/// Permission only: never starts PCM capture or writes an audio file.
abstract interface class MicrophonePermissionService {
  Future<bool> request();
}

class RecordMicrophonePermissionService implements MicrophonePermissionService {
  @override
  Future<bool> request() async {
    final recorder = AudioRecorder();
    try {
      return await recorder.hasPermission();
    } finally {
      await recorder.dispose();
    }
  }
}
