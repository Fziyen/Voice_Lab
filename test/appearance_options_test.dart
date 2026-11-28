import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_trainer/app/lab_select.dart';
import 'package:voice_trainer/app/voice_lab_theme.dart';
import 'package:voice_trainer/core/models/voice_preferences.dart';
import 'package:voice_trainer/core/platform/app_icon_service.dart';
import 'package:voice_trainer/features/settings/app_icon_picker.dart';

class FakeIcons implements AppIconService {
  FakeIcons({this.supported = true, this.fail = false});
  @override
  final bool supported;
  final bool fail;
  AppIcon icon = AppIcon.standard;
  final calls = <AppIcon>[];
  @override
  Future<AppIcon> current() async => icon;
  @override
  Future<void> set(AppIcon value) async {
    calls.add(value);
    if (fail) throw StateError('no');
    icon = value;
  }
}

void main() {
  test('AMOLED black is pure #000000 everywhere but thin tracks', () {
    final t = VoiceLabTheme.amoled;
    const black = Color(0xff000000);
    expect(t.brightness, Brightness.dark);
    expect(t.scaffoldBackgroundColor, black);
    expect(t.colorScheme.surface, black);
    expect(t.colorScheme.surfaceContainer, black);
    expect(t.colorScheme.surfaceContainerHigh, black);
    expect(t.cardTheme.color, black);
    // Cards are outlined so they still read as cards.
    final shape = t.cardTheme.shape as RoundedRectangleBorder;
    expect(shape.side.color, isNot(black));
  });

  test('Dark stays a separate, deep grey theme', () {
    final t = VoiceLabTheme.dark;
    expect(t.brightness, Brightness.dark);
    expect(t.scaffoldBackgroundColor, isNot(const Color(0xff000000)));
    // Darker than the previous Primer default (#0d1117).
    expect(
      t.scaffoldBackgroundColor.computeLuminance(),
      lessThan(const Color(0xff0d1117).computeLuminance()),
    );
  });

  test('the AMOLED choice is saved and read back', () {
    const p = VoicePreferences(appearance: AppAppearance.amoled);
    expect(
      VoicePreferences.decode(p.encode()).appearance,
      AppAppearance.amoled,
    );
    expect(jsonDecode(p.encode())['appearance'], 'amoled');
  });

  Future<void> pump(WidgetTester tester, AppIconService service) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: VoiceLabTheme.light,
        home: Scaffold(body: AppIconPicker(service: service)),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String label) async {
    await tester.tap(find.byType(LabSelect<AppIcon>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  testWidgets('the app icon is a dropdown; choosing asks the system', (
    tester,
  ) async {
    final icons = FakeIcons();
    await pump(tester, icons);
    // Collapsed: only the current icon shows.
    expect(find.text('Trans flag'), findsOneWidget);
    expect(find.text('Dark'), findsNothing);
    await tester.tap(find.byType(LabSelect<AppIcon>));
    await tester.pumpAndSettle();
    for (final label in ['Dark', 'Light']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.byType(Image), findsNWidgets(4)); // field + three options
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(icons.calls, [AppIcon.dark]);
    expect(find.text('Dark'), findsOneWidget);
    // Choosing the current icon again does nothing.
    await choose(tester, 'Dark');
    expect(icons.calls, [AppIcon.dark]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed switch keeps the previous choice and says so', (
    tester,
  ) async {
    final icons = FakeIcons(fail: true);
    await pump(tester, icons);
    await choose(tester, 'Light');
    expect(find.textContaining('Could not change the app icon'), findsOne);
    expect(find.text('Trans flag'), findsOneWidget);
    expect(find.text('Light'), findsNothing);
  });

  testWidgets('unsupported platforms explain where icons can change', (
    tester,
  ) async {
    await pump(tester, FakeIcons(supported: false));
    expect(find.textContaining('iPhone, iPad and Android'), findsOneWidget);
  });
}
