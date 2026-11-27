import 'dart:io';
import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
  timeout: const Duration(minutes: 4),
  writeResponseOnFailure: true,
  responseDataCallback: (data) async {
    await writeResponseData(
      data,
      destinationDirectory:
          Platform.environment['VOICE_LAB_PRACTICE_REPORT_DIR'] ??
          'build/m6-practice-microphone',
      testOutputFilename: 'report',
    );
    if (data?['practice_test_passed'] != true ||
        data?['test_audio_deleted'] != true) {
      throw StateError(
        'Practice microphone test incomplete; setup/test failure is not a pass.',
      );
    }
  },
);
