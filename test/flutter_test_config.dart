import 'dart:async';
import 'package:voice_trainer/core/security/recording_vault.dart';

/// Every test runs with a recording key loaded, as the app does after start.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  RecordingVault.useKey(VaultKey(List.generate(32, (i) => i * 7 + 3)));
  await testMain();
}
