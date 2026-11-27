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
  static const darkBackground = Color(0xff0d1117);
  static const darkSurface = Color(0xff151b23);
  static const darkSubtle = Color(0xff212830);
  static const darkBorder = Color(0xff3d444d);
  static const darkBorderStrong = Color(0xff656c76);
  static const darkText = Color(0xfff0f6fc);
  static const darkMuted = Color(0xff9198a1);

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

  // Kept for existing references.
  static const lightSurface = lightBackground;
}
