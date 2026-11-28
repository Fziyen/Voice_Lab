import 'package:flutter/material.dart';
import 'design_tokens.dart';

/// EasyJSON-style theme: white / near-black canvases, hairline borders, 6 px
/// corners, platform font, monochrome buttons. `primary` (blue) marks pitch
/// and the active state; `secondary` (orange) marks resonance; `tertiary`
/// (amber) marks experimental labels. Meaning is always repeated in text.
abstract final class VoiceLabTheme {
  static ThemeData get dark => _build(Brightness.dark);
  static ThemeData get light => _build(Brightness.light);

  /// AMOLED black: backgrounds, cards and fills are pure #000000 so OLED
  /// pixels switch off. Cards are told apart by hairline borders.
  static ThemeData get amoled => _build(Brightness.dark, amoled: true);
  static ThemeData get highContrastLight => _contrast(light);
  static ThemeData get highContrastDark => _contrast(dark);
  static ThemeData get highContrastAmoled => _contrast(amoled);
  static ThemeData _contrast(ThemeData base) {
    final scheme = base.colorScheme.copyWith(
      onSurfaceVariant: base.colorScheme.onSurface,
      outlineVariant: base.colorScheme.outline,
    );
    return base.copyWith(
      colorScheme: scheme,
      textTheme: base.textTheme.copyWith(
        bodySmall: base.textTheme.bodySmall!.copyWith(color: scheme.onSurface),
      ),
      cardTheme: base.cardTheme.copyWith(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LabRadius.panel),
          side: BorderSide(color: scheme.outline, width: 2),
        ),
      ),
      dividerTheme: DividerThemeData(color: scheme.outline, thickness: 2),
    );
  }

  static ThemeData _build(Brightness brightness, {bool amoled = false}) {
    final dark = brightness == Brightness.dark;
    final ink = dark ? LabColors.darkText : LabColors.lightText;
    final muted = dark ? LabColors.darkMuted : LabColors.lightMuted;
    final background = amoled
        ? LabColors.amoledBackground
        : dark
        ? LabColors.darkBackground
        : LabColors.lightBackground;
    final surface = amoled
        ? LabColors.amoledSurface
        : dark
        ? LabColors.darkSurface
        : LabColors.lightBackground;
    final subtle = amoled
        ? LabColors.amoledSubtle
        : dark
        ? LabColors.darkSubtle
        : LabColors.lightCanvas;
    final border = amoled
        ? LabColors.amoledBorder
        : dark
        ? LabColors.darkBorder
        : LabColors.lightBorder;
    final strong = dark
        ? LabColors.darkBorderStrong
        : LabColors.lightBorderStrong;
    final pitch = dark ? LabColors.pitchDark : LabColors.pitchLight;
    // Thin tracks and markers need a visible shade even on pure black.
    final track = amoled ? LabColors.amoledTrack : subtle;
    final scheme =
        ColorScheme.fromSeed(
          seedColor: LabColors.pitchLight,
          brightness: brightness,
        ).copyWith(
          primary: pitch,
          onPrimary: dark ? background : Colors.white,
          primaryContainer: pitch.withValues(alpha: dark ? .18 : .1),
          onPrimaryContainer: dark ? LabColors.darkText : LabColors.lightText,
          secondary: dark ? LabColors.resonanceDark : LabColors.resonanceLight,
          onSecondary: dark ? background : Colors.white,
          secondaryContainer: dark ? subtle : LabColors.lightSubtle,
          onSecondaryContainer: ink,
          tertiary: dark
              ? LabColors.experimentalDark
              : LabColors.experimentalLight,
          error: dark ? LabColors.dangerDark : LabColors.dangerLight,
          surface: surface,
          surfaceContainerLowest: background,
          surfaceContainerLow: surface,
          surfaceContainer: subtle,
          surfaceContainerHigh: subtle,
          surfaceContainerHighest: dark ? subtle : LabColors.lightSubtle,
          onSurface: ink,
          onSurfaceVariant: muted,
          outline: strong,
          outlineVariant: border,
          inverseSurface: ink,
          onInverseSurface: background,
        );
    final base = ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      visualDensity: VisualDensity.standard,
    );
    final t = base.textTheme;
    TextStyle heading(TextStyle s, double size) => s.copyWith(
      fontSize: size,
      fontWeight: FontWeight.w600,
      height: 1.25,
      letterSpacing: -.2,
      color: ink,
    );
    final corners = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(LabRadius.control),
    );
    final hairline = BorderSide(color: border);
    return base.copyWith(
      scaffoldBackgroundColor: background,
      canvasColor: background,
      dividerColor: border,
      focusColor: pitch.withValues(alpha: .16),
      hoverColor: ink.withValues(alpha: .04),
      highlightColor: ink.withValues(alpha: .06),
      splashFactory: InkRipple.splashFactory,
      textTheme: t.copyWith(
        displaySmall: heading(t.displaySmall!, 34),
        headlineLarge: heading(t.headlineLarge!, 26),
        headlineMedium: heading(t.headlineMedium!, 22),
        headlineSmall: heading(t.headlineSmall!, 19),
        titleLarge: heading(t.titleLarge!, 17),
        titleMedium: t.titleMedium!.copyWith(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: ink,
        ),
        titleSmall: t.titleSmall!.copyWith(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: ink,
        ),
        labelLarge: t.labelLarge!.copyWith(
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
        labelMedium: t.labelMedium!.copyWith(fontWeight: FontWeight.w500),
        bodyLarge: t.bodyLarge!.copyWith(fontSize: 15, height: 1.5, color: ink),
        bodyMedium: t.bodyMedium!.copyWith(
          fontSize: 14,
          height: 1.5,
          color: ink,
        ),
        bodySmall: t.bodySmall!.copyWith(
          fontSize: 12.5,
          height: 1.45,
          color: muted,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: ink,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        centerTitle: false,
        shape: Border(bottom: hairline),
        titleTextStyle: t.titleMedium!.copyWith(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: ink,
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LabRadius.panel),
          side: hairline,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LabRadius.panel),
          side: hairline,
        ),
        titleTextStyle: heading(t.titleLarge!, 17),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LabRadius.control),
          side: hairline,
        ),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(surface),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(LabRadius.control),
              side: hairline,
            ),
          ),
        ),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: LabSpace.lg),
        iconColor: muted,
        titleTextStyle: t.titleMedium!.copyWith(
          fontSize: 14.5,
          fontWeight: FontWeight.w500,
          color: ink,
        ),
        subtitleTextStyle: t.bodySmall!.copyWith(fontSize: 12.5, color: muted),
        shape: corners,
      ),
      expansionTileTheme: ExpansionTileThemeData(
        shape: const Border(),
        collapsedShape: const Border(),
        iconColor: muted,
        collapsedIconColor: muted,
      ),
      // Boxed fields whose label sits *inside* the box (top-left) instead of
      // cutting into the border line, so labels never collide with text.
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: background,
        contentPadding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        border: LabFieldBorder(borderSide: hairline),
        enabledBorder: LabFieldBorder(borderSide: hairline),
        disabledBorder: LabFieldBorder(
          borderSide: hairline.copyWith(color: border.withValues(alpha: .6)),
        ),
        focusedBorder: LabFieldBorder(
          borderSide: BorderSide(color: pitch, width: 1.5),
        ),
        errorBorder: LabFieldBorder(
          borderSide: BorderSide(
            color: dark ? LabColors.dangerDark : LabColors.dangerLight,
          ),
        ),
        focusedErrorBorder: LabFieldBorder(
          borderSide: BorderSide(
            color: dark ? LabColors.dangerDark : LabColors.dangerLight,
            width: 1.5,
          ),
        ),
        labelStyle: TextStyle(color: muted),
        floatingLabelStyle: TextStyle(
          color: muted,
          fontWeight: FontWeight.w500,
        ),
        hintStyle: TextStyle(color: muted),
      ),
      // Primary buttons are monochrome (ink on paper, inverted in dark).
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: ink,
          foregroundColor: background,
          disabledBackgroundColor: subtle,
          disabledForegroundColor: muted,
          minimumSize: const Size(48, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          shape: corners,
          elevation: 0,
          textStyle: t.labelLarge!.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 44),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          foregroundColor: ink,
          backgroundColor: subtle,
          side: hairline,
          shape: corners,
          textStyle: t.labelLarge!.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 44),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          // Link-style actions in the app's blue, like EasyJSON's links.
          foregroundColor: pitch,
          shape: corners,
          textStyle: t.labelLarge!.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(44, 44),
          foregroundColor: muted,
          shape: corners,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(48, 40)),
          visualDensity: VisualDensity.compact,
          side: WidgetStatePropertyAll(hairline),
          shape: WidgetStatePropertyAll(corners),
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) =>
                states.contains(WidgetState.selected) ? track : background,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected) ? ink : muted,
          ),
          textStyle: WidgetStatePropertyAll(
            t.labelLarge!.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ),
      // Selected chips are filled with ink (like primary buttons) so a
      // choice is obvious at a glance.
      chipTheme: ChipThemeData(
        backgroundColor: background,
        selectedColor: ink,
        checkmarkColor: background,
        iconTheme: IconThemeData(color: ink, size: 18),
        side: WidgetStateBorderSide.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? BorderSide(color: ink)
              : hairline,
        ),
        labelStyle: t.labelLarge!.copyWith(
          color: WidgetStateColor.resolveWith(
            (states) =>
                states.contains(WidgetState.selected) ? background : ink,
          ),
          fontSize: 13,
        ),
        shape: corners,
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3)),
        side: BorderSide(color: strong, width: 1.5),
        fillColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? ink : Colors.transparent,
        ),
        checkColor: WidgetStatePropertyAll(background),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? ink : strong,
        ),
      ),
      switchTheme: SwitchThemeData(
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? Colors.transparent
              : strong,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? ink : track,
        ),
        thumbColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? background : strong,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: ink,
        contentTextStyle: t.bodyMedium!.copyWith(color: background),
        actionTextColor: background,
        shape: corners,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: strong,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(LabRadius.panel * 1.5),
          ),
          side: hairline,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: background,
        surfaceTintColor: Colors.transparent,
        indicatorColor: track,
        indicatorShape: corners,
        elevation: 0,
        height: 64,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 22,
            color: states.contains(WidgetState.selected) ? ink : muted,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => t.labelMedium!.copyWith(
            fontSize: 12,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w600
                : FontWeight.w500,
            color: states.contains(WidgetState.selected) ? ink : muted,
          ),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: background,
        indicatorColor: track,
        indicatorShape: corners,
        selectedIconTheme: IconThemeData(color: ink, size: 22),
        unselectedIconTheme: IconThemeData(color: muted, size: 22),
        selectedLabelTextStyle: t.labelLarge!.copyWith(
          fontWeight: FontWeight.w600,
          color: ink,
        ),
        unselectedLabelTextStyle: t.labelLarge!.copyWith(color: muted),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: ink,
        unselectedLabelColor: muted,
        indicatorColor: ink,
        dividerColor: border,
        labelStyle: t.labelLarge!.copyWith(fontWeight: FontWeight.w600),
        unselectedLabelStyle: t.labelLarge,
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: ink,
        thumbColor: ink,
        inactiveTrackColor: track,
        overlayColor: ink.withValues(alpha: .08),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: pitch,
        linearTrackColor: track,
      ),
      dividerTheme: DividerThemeData(color: border, space: 1, thickness: 1),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        decoration: BoxDecoration(
          color: ink,
          borderRadius: BorderRadius.circular(LabRadius.control),
        ),
        textStyle: t.bodySmall!.copyWith(color: background),
      ),
    );
  }
}

/// Rounded box border for text fields. Not an "outline" border, so Material
/// floats the label inside the box rather than notching it into the line.
class LabFieldBorder extends InputBorder {
  const LabFieldBorder({
    super.borderSide = const BorderSide(),
    this.radius = LabRadius.control,
  });
  final double radius;

  @override
  bool get isOutline => false;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(borderSide.width);

  @override
  LabFieldBorder copyWith({BorderSide? borderSide}) =>
      LabFieldBorder(borderSide: borderSide ?? this.borderSide, radius: radius);

  RRect _shape(Rect rect) =>
      RRect.fromRectAndRadius(rect, Radius.circular(radius));

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRRect(_shape(rect).deflate(borderSide.width));

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRRect(_shape(rect));

  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    double? gapStart,
    double gapExtent = 0,
    double gapPercentage = 0,
    TextDirection? textDirection,
  }) {
    if (borderSide.style == BorderStyle.none) return;
    canvas.drawRRect(
      _shape(rect).deflate(borderSide.width / 2),
      borderSide.toPaint(),
    );
  }

  @override
  ShapeBorder scale(double t) =>
      LabFieldBorder(borderSide: borderSide.scale(t), radius: radius * t);

  @override
  bool operator ==(Object other) =>
      other is LabFieldBorder &&
      other.borderSide == borderSide &&
      other.radius == radius;

  @override
  int get hashCode => Object.hash(borderSide, radius);
}
