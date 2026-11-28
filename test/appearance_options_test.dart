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
  test('the dark theme is pitch black for OLED screens', () {
    final t = VoiceLabTheme.dark;
    expect(t.brightness, Brightness.dark);
    // Background and cards are #000000 so OLED pixels switch off.
    expect(t.scaffoldBackgroundColor, const Color(0xff000000));
    expect(t.colorScheme.surface, const Color(0xff000000));
    expect(t.cardTheme.color ?? t.colorScheme.surface, const Color(0xff000000));
    // Cards are still outlined so they read as cards.
    final shape = t.cardTheme.shape as RoundedRectangleBorder;
    expect(shape.side.color, isNot(const Color(0xff000000)));
  });

  test('an earlier "amoled" choice reads as the dark theme', () {
    final saved = jsonDecode(
      const VoicePreferences(appearance: AppAppearance.dark).encode(),
    )..['appearance'] = 'amoled';
    expect(
      VoicePreferences.decode(jsonEncode(saved)).appearance,
      AppAppearance.dark,
    );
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
