// Opt-in interactive native Save/Cancel test. All files are SYNTHETIC temporary
// fixtures. Run only with a tester operating the OS panel; never opens the mic.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:voice_trainer/features/reference_samples/reference_export_service.dart';
import 'package:voice_trainer/features/reference_samples/reference_sample_store.dart';
import '../test/reference_store_test.dart' show syntheticTake;

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const enabled = bool.fromEnvironment('VOICE_LAB_EXPORT_PICKER_TEST');
  testWidgets(
    'native picker Cancel then Save preserves synthetic ZIP bytes',
    (tester) async {
      final root = await Directory.systemTemp.createTemp(
        'voice-export-synthetic-only-',
      );
      addTearDown(() => root.delete(recursive: true));
      final store = LocalReferenceSampleStore(
        directory: () async => Directory('${root.path}/sources'),
      );
      final saved = await store.save(syntheticTake(), cancelled: () => false);
      final bytes = await (await store.readFiles(saved.id)).zip();
      final picker = PickerReferenceExport();
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Text(
              'SYNTHETIC export test • Cancel first panel; save second panel in printed temporary directory • Microphone off',
            ),
          ),
        ),
      );
      debugPrint('EXPORT_PICKER_TEST_DIRECTORY: ${root.path}');
      expect(await picker.saveZip('cancel-synthetic-test.zip', bytes), false);
      expect(
        File('${root.path}/cancel-synthetic-test.zip').existsSync(),
        false,
      );
      debugPrint(
        'EXPORT_PICKER_TEST_SAVE: ${root.path}/saved-synthetic-test.zip',
      );
      expect(await picker.saveZip('saved-synthetic-test.zip', bytes), true);
      final output = File('${root.path}/saved-synthetic-test.zip');
      expect(await output.readAsBytes(), bytes);
      binding.reportData = {
        'native_cancel': true,
        'native_save': true,
        'zip_bytes_unchanged': true,
        'synthetic_only': true,
        'microphone_opened': false,
      };
      debugPrint('LOCAL_EXPORT_PICKER_SMOKE: ${binding.reportData}');
      await tester.pumpWidget(const SizedBox());
    },
    skip: !enabled,
    timeout: const Timeout(Duration(minutes: 4)),
  );
}
