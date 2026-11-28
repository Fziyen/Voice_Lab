import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/features/settings/legal_screens.dart';

void main() {
  testWidgets('bundled privacy policy renders in the app', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: VoiceLabTheme.light,
        home: const PrivacyPolicyScreen(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Voice Lab Privacy Policy'), findsOneWidget);
    expect(find.text('What the app does not do'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('in-app policy matches the published copy', () {
    expect(
      File('assets/legal/privacy_policy.md').readAsStringSync(),
      File('docs/PRIVACY_POLICY.md').readAsStringSync(),
    );
  });

  test('store identifiers and privacy settings are release-ready', () {
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    final project = File(
      'ios/Runner.xcodeproj/project.pbxproj',
    ).readAsStringSync();
    expect(gradle, contains('applicationId = "dev.fziyen.voicelab"'));
    expect(gradle, isNot(contains('com.example')));
    expect(manifest, contains('android:allowBackup="false"'));
    // Reminders: restored after reboot; inexact, so no exact-alarm permission
    // (which Google Play restricts).
    expect(manifest, contains('RECEIVE_BOOT_COMPLETED'));
    expect(manifest, contains('ScheduledNotificationBootReceiver'));
    expect(manifest, isNot(contains('EXACT_ALARM')));
    expect(gradle, contains('isCoreLibraryDesugaringEnabled = true'));
    expect(
      File(
        'android/app/src/main/res/drawable/ic_notification.xml',
      ).existsSync(),
      isTrue,
    );
    expect(
      project,
      contains('PRODUCT_BUNDLE_IDENTIFIER = dev.fziyen.voicelab;'),
    );
    expect(project, isNot(contains('com.example')));
    expect(project, contains('PrivacyInfo.xcprivacy in Resources'));
    expect(plist, contains('<string>Voice Lab</string>'));
    expect(plist, contains('NSMicrophoneUsageDescription'));
    expect(plist, contains('ITSAppUsesNonExemptEncryption'));
    expect(File('ios/Runner/PrivacyInfo.xcprivacy').existsSync(), isTrue);
    expect(File('LICENSE').readAsStringSync(), contains('Lena Fziyen'));
    expect(
      File('LICENSE').readAsStringSync(),
      contains('PolyForm Noncommercial License 1.0.0'),
    );
  });
}
