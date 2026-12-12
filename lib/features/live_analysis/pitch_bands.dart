import 'package:material_ui/material_ui.dart';
import '../../core/models/voice_preferences.dart';

/// Visual practice conventions, not a classifier of someone's voice or gender.
/// Masculine is blue, androgynous purple, feminine pink; the target range is
/// light green so it never looks like one of them. [color] is the dark-theme
/// shade, [tone] picks a deeper one on light backgrounds.
enum PitchBand {
  masculine('Masculine', 85, 145, Color(0xff64b5f6)),
  androgynous('Androgynous', 145, 175, Color(0xffce93d8)),
  feminine('Feminine', 175, 280, Color(0xfff48fb1));

  const PitchBand(this.label, this.lower, this.upper, this.color);
  final String label;
  final double lower, upper;
  final Color color;
  Color tone(ColorScheme colors) => colors.brightness == Brightness.dark
      ? color
      : switch (this) {
          masculine => const Color(0xff1565c0),
          androgynous => const Color(0xff8e24aa),
          feminine => const Color(0xffc2185b),
        };

  /// The band's shading on a pitch graph; [strong] for expanded graphs. Dark
  /// backgrounds need more so pink, purple and blue stay tellable apart.
  Color fill(ColorScheme colors, {bool strong = false}) =>
      tone(colors).withValues(
        alpha: colors.brightness == Brightness.dark
            ? (strong ? .3 : .2)
            : (strong ? .25 : .13),
      );
}

abstract final class PitchBands {
  /// The light green of the target range.
  static const targetGreen = Color(0xff9ccc65);

  /// The target range's edge and accents: light green on dark backgrounds,
  /// a deeper green on light ones so it stays visible.
  static Color target(ColorScheme colors) =>
      colors.brightness == Brightness.dark
      ? const Color(0xffaed581)
      : const Color(0xff558b2f);

  /// The target range's fill, opaque over [ColorScheme.surface] so the band
  /// beneath doesn't tint it; [strong] for expanded graphs.
  static Color targetFill(ColorScheme colors, {bool strong = false}) =>
      Color.alphaBlend(
        targetGreen.withValues(
          alpha: colors.brightness == Brightness.dark
              ? (strong ? .34 : .22)
              : (strong ? .42 : .28),
        ),
        colors.surface,
      );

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
