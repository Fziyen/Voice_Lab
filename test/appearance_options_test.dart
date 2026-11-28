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
  test('AMOLED theme has a pure black background and distinct cards', () {
    final t = VoiceLabTheme.amoled;
    expect(t.brightness, Brightness.dark);
    expect(t.scaffoldBackgroundColor, const Color(0xff000000));
    expect(t.colorScheme.surface, isNot(const Color(0xff000000)));
    expect(VoiceLabTheme.dark.scaffoldBackgroundColor, isNot(Colors.black));
  });

  test('the AMOLED choice is saved and read back', () {
    const p = VoicePreferences(appearance: AppAppearance.amoled);
    final back = VoicePreferences.decode(p.encode());
    expect(back.appearance, AppAppearance.amoled);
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
