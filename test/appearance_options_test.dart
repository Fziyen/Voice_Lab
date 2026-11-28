import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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

  testWidgets('choosing an app icon asks the system to switch', (tester) async {
    final icons = FakeIcons();
    await pump(tester, icons);
    for (final label in ['Trans flag', 'Dark', 'Light']) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(icons.calls, [AppIcon.dark]);
    // Tapping the current icon again does nothing.
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(icons.calls, [AppIcon.dark]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed switch keeps the previous choice and says so', (
    tester,
  ) async {
    final icons = FakeIcons(fail: true);
    await pump(tester, icons);
    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not change the app icon'), findsOne);
    final selected = tester
        .widgetList<Semantics>(find.byType(Semantics))
        .where((s) => s.properties.selected == true)
        .map((s) => s.properties.label);
    expect(selected, contains('Trans flag app icon'));
  });

  testWidgets('unsupported platforms explain where icons can change', (
    tester,
  ) async {
    await pump(tester, FakeIcons(supported: false));
    expect(find.textContaining('iPhone, iPad and Android'), findsOneWidget);
  });
}
