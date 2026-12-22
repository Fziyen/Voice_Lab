import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'design_tokens.dart';

/// The Voice Lab logo, "Pitch V": the live pitch line as a V in trans-flag
/// colours, ending in the dot that marks now, on the ink tile.
/// Matches tool/icon/generate_icons.py.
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
      child: const CustomPaint(painter: _MarkPainter()),
    ),
  );
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter();

  @override
  void paint(Canvas canvas, Size size) =>
      paintPitchV(canvas, Offset.zero & size, width: .72);

  @override
  bool shouldRepaint(_MarkPainter oldDelegate) => false;
}

/// Draws the logo's V centred in [box], [width] of the box wide.
///
/// The illustrations animate it: [reveal] draws the line from its start (0) to
/// the whole V (1), and [bend] moves each point of the line up or down, given
/// how far along it is (0 to 1), in units of the mark's width. [dotScale]
/// grows the dot.
void paintPitchV(
  Canvas canvas,
  Rect box, {
  double width = 670 / 1024,
  double reveal = 1,
  double Function(double along)? bend,
  double dotScale = 1,
  Color dot = VoiceLabMark.white,
}) {
  // The drawing's own units: a 1024 square with a mark 670 wide.
  const markWidth = 670.0, stroke = 100.0, dotRadius = 96.0;
  const dotOffset = Offset(4, -4);
  final scale = box.width * width / markWidth;
  final path = Path()
    ..moveTo(227, 317)
    ..cubicTo(295, 433, 355, 729, 473, 729)
    ..cubicTo(607, 729, 611, 435, 747, 345);

  canvas.save();
  canvas.translate(box.center.dx, box.center.dy);
  canvas.scale(scale);
  canvas.translate(-512, -512);

  final metric = path.computeMetrics().single;
  final length = metric.length * reveal.clamp(0.0, 1.0);
  var line = path;
  var end = const Offset(747, 345);
  if (reveal < 1 || bend != null) {
    line = Path();
    final steps = math.max(1, (length / 12).ceil());
    for (var i = 0; i <= steps; i++) {
      final at = length * i / steps;
      end = metric.getTangentForOffset(at)!.position;
      if (bend != null) {
        end += Offset(0, bend(at / metric.length) * markWidth);
      }
      i == 0 ? line.moveTo(end.dx, end.dy) : line.lineTo(end.dx, end.dy);
    }
  }

  // Blue and pink meet in an upright edge at the bottom of the V.
  final pen = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  for (final (color, area) in const [
    (VoiceLabMark.transBlue, Rect.fromLTRB(-512, -1024, 473, 2048)),
    (VoiceLabMark.transPink, Rect.fromLTRB(473, -1024, 1536, 2048)),
  ]) {
    canvas.save();
    canvas.clipRect(area);
    canvas.drawPath(line, pen..color = color);
    canvas.restore();
  }
  canvas.drawCircle(
    end + dotOffset,
    dotRadius * dotScale,
    Paint()..color = dot,
  );
  canvas.restore();
}
