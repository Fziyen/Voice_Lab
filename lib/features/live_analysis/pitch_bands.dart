import 'package:flutter/material.dart';
import '../../core/models/voice_preferences.dart';

/// Visual practice conventions, not a classifier of someone's voice or gender.
enum PitchBand {
  masculine('Masculine', 85, 145, Color(0xff79bfff)),
  androgynous('Androgynous', 145, 175, Color(0xffb7a2ed)),
  feminine('Feminine', 175, 280, Color(0xfff4a0be));

  const PitchBand(this.label, this.lower, this.upper, this.color);
  final String label;
  final double lower, upper;
  final Color color;
  Color tone(ColorScheme colors) => colors.brightness == Brightness.dark
      ? color
      : switch (this) {
          masculine => const Color(0xff246396),
          androgynous => const Color(0xff7654a2),
          feminine => const Color(0xffa73d69),
        };
}

abstract final class PitchBands {
  static PitchBand? at(double? hz) {
    if (hz == null || !hz.isFinite) return null;
    for (final band in PitchBand.values) {
      if (hz >= band.lower &&
          (hz < band.upper ||
              (band == PitchBand.feminine && hz == band.upper))) {
        return band;
      }
    }
    return null;
  }

  static Color forPitch(
    double? hz,
    ColorScheme colors, {
    bool enabled = true,
  }) => enabled
      ? at(hz)?.tone(colors) ?? colors.onSurfaceVariant
      : colors.primary;
  static Color goalColor(VoiceGoal goal, ColorScheme colors) => switch (goal) {
    VoiceGoal.feminize => PitchBand.feminine.tone(colors),
    VoiceGoal.masculinize => PitchBand.masculine.tone(colors),
    VoiceGoal.androgynous => PitchBand.androgynous.tone(colors),
    VoiceGoal.explore => colors.primary,
  };
}
