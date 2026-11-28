import 'package:flutter/material.dart';
import 'design_tokens.dart';

/// The Voice Lab logo: seven sound-wave bars in the transgender pride flag
/// colours (white centre, then pink, then blue), on the dark ink tile.
/// Matches `tool/icon/generate_icons.py`, which draws the app icons.
class VoiceLabMark extends StatelessWidget {
  const VoiceLabMark({super.key, this.size = 30});
  final double size;

  static const ink = Color(0xFF1F2328);
  static const transBlue = Color(0xFF5BCEFA);
  static const transPink = Color(0xFFF5A9B8);
  static const white = Color(0xFFFFFFFF);

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: ink,
        borderRadius: BorderRadius.circular(LabRadius.control),
        // Keeps the tile's edge visible on the dark theme's background.
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: const CustomPaint(painter: _BarsPainter()),
    ),
  );
}

class _BarsPainter extends CustomPainter {
  const _BarsPainter();
  static const heights = [0.26, 0.48, 0.74, 1.0, 0.74, 0.48, 0.26];
  static const colours = [
    VoiceLabMark.white,
    VoiceLabMark.transPink,
    VoiceLabMark.transBlue,
    VoiceLabMark.transBlue,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final area = size.width * 0.66;
    const n = 7, gapRatio = 0.62;
    final barWidth = area / (n + (n - 1) * gapRatio);
    final left = (size.width - area) / 2;
    final cy = size.height / 2;
    for (var i = 0; i < n; i++) {
      final x = left + i * barWidth * (1 + gapRatio);
      final half = area * heights[i] / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(x, cy - half, x + barWidth, cy + half),
          Radius.circular(barWidth / 2),
        ),
        Paint()..color = colours[(i - n ~/ 2).abs()],
      );
    }
  }

  @override
  bool shouldRepaint(_BarsPainter oldDelegate) => false;
}
