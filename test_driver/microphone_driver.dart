// Real-microphone opt-in suite has separate reports from synthetic profiling.
import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
  timeout: const Duration(minutes: 6),
  writeResponseOnFailure: true,
  responseDataCallback: (data) async {
    await writeResponseData(
      data,
      destinationDirectory: 'build/m5-microphone-drive',
      testOutputFilename: 'report',
    );
    // Some SDK versions return success when setUpAll fails before registering
    // a test-method failure. Missing completion evidence is never acceptance.
    if (data?['live_test_passed'] != true ||
        data?['reference_test_passed'] != true) {
      throw StateError('Microphone suite incomplete; see setup/test failures.');
    }
  },
);
