import 'package:flutter/material.dart';

abstract final class LabSpace {
  static const double xs = 4, sm = 8, md = 12, lg = 16, xl = 24, xxl = 32;
  static const page = EdgeInsets.fromLTRB(16, 16, 16, 32);
}

/// Small, consistent corners (EasyJSON / Primer style: 6 px controls).
abstract final class LabRadius {
  static const double control = 6, panel = 8, plot = 6, pill = 999;
}

/// Monochrome Primer-style greys. Chrome (text, borders, buttons) stays
/// neutral; colour is reserved for data: blue pitch, orange resonance,
/// amber experimental labels, green success.
abstract final class LabColors {
  // Light
  static const lightBackground = Color(0xffffffff);
  static const lightCanvas = Color(0xfff6f8fa);
  static const lightSubtle = Color(0xffeff2f5);
  static const lightBorder = Color(0xffd1d9e0);
  static const lightBorderStrong = Color(0xffb1bac4);
  static const lightText = Color(0xff1f2328);
  static const lightMuted = Color(0xff59636e);

  // Dark
  // A deep dark grey theme (darker than Primer's default dark).
  static const darkBackground = Color(0xff07090c);
  static const darkSurface = Color(0xff0d1014);
  static const darkSubtle = Color(0xff171b20);
  static const darkBorder = Color(0xff2f353d);
  static const darkBorderStrong = Color(0xff656c76);
  static const darkText = Color(0xfff0f6fc);
  static const darkMuted = Color(0xff9198a1);

  // AMOLED black: every background, card and fill is #000000 so OLED pixels
  // switch off. Borders separate cards; only thin tracks (switches,
  // sliders, progress, the selected tab marker) keep a faint shade so they
  // stay visible.
  static const amoledBackground = Color(0xff000000);
  static const amoledSurface = Color(0xff000000);
  static const amoledSubtle = Color(0xff000000);
  static const amoledTrack = Color(0xff1f2328);
  static const amoledBorder = Color(0xff2d333b);

  // Data accents
  static const pitchLight = Color(0xff0969da);
  static const pitchDark = Color(0xff4493f8);
  static const resonanceLight = Color(0xffbc4c00);
  static const resonanceDark = Color(0xffffa657);
  static const experimentalLight = Color(0xff9a6700);
  static const experimentalDark = Color(0xffd29922);
  static const successLight = Color(0xff1a7f37);
  static const successDark = Color(0xff3fb950);
  static const dangerLight = Color(0xffcf222e);
  static const dangerDark = Color(0xfff85149);

  // Feature accents (Primer purple and teal) for icons, never for buttons.
  static const matchLight = Color(0xff8250df);
  static const matchDark = Color(0xffa371f7);
  static const spectrumLight = Color(0xff1b7c83);
  static const spectrumDark = Color(0xff39c5cf);

  // Kept for existing references.
  static const lightSurface = lightBackground;
}

/// One colour per kind of feature, used on icons and small labels so each
/// tool is recognisable at a glance. Buttons, cards and body text stay
/// monochrome. Every colour meets AA contrast on both themes' surfaces.
abstract final class FeatureColors {
  static bool _dark(BuildContext c) =>
      Theme.of(c).brightness == Brightness.dark;

  /// Pitch, Live analysis and anything about the pitch line.
  static Color pitch(BuildContext c) => Theme.of(c).colorScheme.primary;

  /// Resonance, formants and vowels.
  static Color resonance(BuildContext c) => Theme.of(c).colorScheme.secondary;

  /// Pitch match.
  static Color match(BuildContext c) =>
      _dark(c) ? LabColors.matchDark : LabColors.matchLight;

  /// Reading aloud, progress and history.
  static Color growth(BuildContext c) =>
      _dark(c) ? LabColors.successDark : LabColors.successLight;

  /// The spectrogram.
  static Color spectrum(BuildContext c) =>
      _dark(c) ? LabColors.spectrumDark : LabColors.spectrumLight;

  /// The practice streak flame (white text stays readable on it).
  static Color flame(BuildContext c) =>
      _dark(c) ? const Color(0xffe8590c) : const Color(0xffd4460f);
}
