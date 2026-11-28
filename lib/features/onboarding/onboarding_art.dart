import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../app/voice_lab_mark.dart';

/// Small animated illustrations for the introduction. Each plays a few loops
/// and then rests on a calm frame (so screens settle and battery is spared);
/// with reduced motion they show that frame straight away.
class LoopingArt extends StatefulWidget {
  const LoopingArt({
    super.key,
    required this.builder,
    this.period = const Duration(milliseconds: 2400),
    this.loops = 4,
  });

  /// [t] runs 0→1 every period; [intro] eases 0→1 once over the first period
  /// and then holds at 1.
  final Widget Function(BuildContext context, double t, double intro) builder;
  final Duration period;
  final int loops;
  @override
  State<LoopingArt> createState() => _LoopingArtState();
}

class _LoopingArtState extends State<LoopingArt>
    with SingleTickerProviderStateMixin {
  late final controller = AnimationController(
    vsync: this,
    duration: widget.period * widget.loops,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.value = 1;
    } else {
      controller.forward();
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    // Decorative: labels inside the drawings don't grow past 1.2× so the
    // pictures keep their shape at very large text sizes.
    child: MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final cycles = controller.value * widget.loops;
          // Rest frame: a quarter of the way through a loop looks lively.
          final t = controller.isCompleted ? .25 : cycles % 1;
          final intro = Curves.easeOutCubic.transform(cycles.clamp(0, 1));
          return widget.builder(context, t, intro);
        },
      ),
    ),
  );
}

/// The logo's seven trans-flag bars, moving like a voice.
class VoiceWaveArt extends StatelessWidget {
  const VoiceWaveArt({super.key, this.size = 168});
  final double size;
  @override
  Widget build(BuildContext context) => LoopingArt(
    loops: 5,
    builder: (context, t, intro) => SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: VoiceLabMark.ink,
          borderRadius: BorderRadius.circular(size * .24),
          boxShadow: [
            BoxShadow(
              color: VoiceLabMark.transPink.withValues(alpha: .28 * intro),
              blurRadius: 60,
              offset: const Offset(-14, 10),
            ),
            BoxShadow(
              color: VoiceLabMark.transBlue.withValues(alpha: .28 * intro),
              blurRadius: 60,
              offset: const Offset(14, -10),
            ),
          ],
        ),
        child: CustomPaint(painter: _WavePainter(t, intro)),
      ),
    ),
  );
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.t, this.intro);
  final double t, intro;
  static const base = [0.26, 0.48, 0.74, 1.0, 0.74, 0.48, 0.26];
  static const colours = [
    VoiceLabMark.white,
    VoiceLabMark.transPink,
    VoiceLabMark.transBlue,
    VoiceLabMark.transBlue,
  ];
  @override
  void paint(Canvas canvas, Size size) {
    final area = size.width * .62;
    const n = 7, gapRatio = .62;
    final w = area / (n + (n - 1) * gapRatio);
    final left = (size.width - area) / 2, cy = size.height / 2;
    for (var i = 0; i < n; i++) {
      final wobble = math.sin((t * 2 + i * .17) * 2 * math.pi);
      final h = (base[i] * (.78 + .22 * wobble)).clamp(.18, 1.0) * intro;
      final half = math.max(w / 2, area * h / 2);
      final x = left + i * w * (1 + gapRatio);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(x, cy - half, x + w, cy + half),
          Radius.circular(w / 2),
        ),
        Paint()..color = colours[(i - n ~/ 2).abs()],
      );
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.t != t || old.intro != intro;
}

/// A pitch line drifting through the user's target band, like Live.
class PitchLineArt extends StatelessWidget {
  const PitchLineArt({
    super.key,
    required this.band,
    required this.bandColor,
    this.height = 190,
  });

  /// Hz; null shows the line without a band ("choose my own").
  final RangeValues? band;
  final Color bandColor;
  final double height;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final target = band ?? const RangeValues(150, 200);
    return LoopingArt(
      period: const Duration(seconds: 4),
      loops: 3,
      builder: (context, t, intro) {
        final hz = _pitchAt(target, t, 1);
        return _ArtFrame(
          height: height,
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _PitchPainter(
                    band: band,
                    target: target,
                    bandColor: bandColor,
                    line: colors.primary,
                    grid: colors.outlineVariant,
                    t: t,
                    reveal: intro,
                  ),
                ),
              ),
              Positioned(
                right: 12,
                top: 10,
                child: _Pill(
                  text: '${hz.round()} Hz',
                  color: colors.primary,
                  opacity: intro,
                ),
              ),
              if (band != null)
                Positioned(
                  left: 12,
                  top: 10,
                  child: _Pill(
                    text: 'Your range',
                    color: bandColor,
                    opacity: intro,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// A playful pitch contour that mostly stays inside [target].
double _pitchAt(RangeValues target, double t, double x) {
  final mid = (target.start + target.end) / 2;
  final span = target.end - target.start;
  final p = (x + t) * 2 * math.pi;
  return mid +
      span *
          (.42 * math.sin(p * 1.3) +
              .22 * math.sin(p * 3.1 + 1) +
              .12 * math.sin(p * 6.7 + 2));
}

class _PitchPainter extends CustomPainter {
  _PitchPainter({
    required this.band,
    required this.target,
    required this.bandColor,
    required this.line,
    required this.grid,
    required this.t,
    required this.reveal,
  });
  final RangeValues? band;
  final RangeValues target;
  final Color bandColor, line, grid;
  final double t, reveal;

  @override
  void paint(Canvas canvas, Size size) {
    final lo = target.start - 70, hi = target.end + 70;
    double y(double hz) => size.height * (1 - (hz - lo) / (hi - lo));
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      final gy = size.height * i / 4;
      canvas.drawLine(Offset(0, gy), Offset(size.width, gy), gridPaint);
    }
    if (band != null) {
      final rect = Rect.fromLTRB(0, y(band!.end), size.width, y(band!.start));
      canvas.drawRect(rect, Paint()..color = bandColor.withValues(alpha: .16));
      final edge = Paint()
        ..color = bandColor.withValues(alpha: .7)
        ..strokeWidth = 1.5;
      canvas.drawLine(rect.topLeft, rect.topRight, edge);
      canvas.drawLine(rect.bottomLeft, rect.bottomRight, edge);
    }
    final path = Path();
    final end = size.width * reveal;
    var started = false;
    for (double x = 0; x <= end; x += 2) {
      // A short pause in the middle, like taking a breath.
      final fx = x / size.width;
      if ((fx + t) % 1 > .46 && (fx + t) % 1 < .52) {
        started = false;
        continue;
      }
      final py = y(_pitchAt(target, t, fx));
      if (!started) {
        path.moveTo(x, py);
        started = true;
      } else {
        path.lineTo(x, py);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    if (reveal >= 1) {
      canvas.drawCircle(
        Offset(size.width, y(_pitchAt(target, t, 1))),
        5,
        Paint()..color = line,
      );
    }
  }

  @override
  bool shouldRepaint(_PitchPainter old) =>
      old.t != t || old.reveal != reveal || old.band != band;
}

/// Session results: three bars rising to too low / in range / too high.
class ResultsArt extends StatelessWidget {
  const ResultsArt({super.key, this.height = 190});
  final double height;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    const shares = [18, 71, 11];
    const labels = ['Too low', 'In range', 'Too high'];
    final tones = [colors.outline, colors.primary, colors.tertiary];
    return LoopingArt(
      loops: 1,
      period: const Duration(milliseconds: 1600),
      builder: (context, t, intro) => _ArtFrame(
        height: height,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < 3; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          '${(shares[i] * intro).round()}%',
                          style: text.titleMedium!.copyWith(
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 6),
                        Flexible(
                          child: FractionallySizedBox(
                            heightFactor: (.08 + shares[i] / 80) * intro,
                            child: Container(
                              decoration: BoxDecoration(
                                color: tones[i].withValues(
                                  alpha: i == 1 ? 1 : .55,
                                ),
                                borderRadius: BorderRadius.circular(6),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          labels[i],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A week of practice days lighting up one by one.
class StreakArt extends StatelessWidget {
  const StreakArt({super.key, this.height = 190});
  final double height;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    const days = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    return LoopingArt(
      loops: 1,
      period: const Duration(milliseconds: 2200),
      builder: (context, t, intro) {
        final lit = (intro * 6).floor(); // Six of seven days practised.
        return _ArtFrame(
          height: height,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: FittedBox(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.local_fire_department_rounded,
                        color: VoiceLabMark.transPink,
                        size: 30 + 6 * intro,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '$lit day streak',
                        style: text.titleLarge!.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < 7; i++)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Column(
                            children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 220),
                                width: 30,
                                height: 30,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: i < lit
                                      ? (i.isEven
                                            ? VoiceLabMark.transBlue
                                            : VoiceLabMark.transPink)
                                      : Colors.transparent,
                                  border: Border.all(
                                    color: i < lit
                                        ? Colors.transparent
                                        : colors.outlineVariant,
                                    width: 2,
                                  ),
                                ),
                                child: i < lit
                                    ? const Icon(
                                        Icons.check_rounded,
                                        size: 18,
                                        color: VoiceLabMark.ink,
                                      )
                                    : null,
                              ),
                              const SizedBox(height: 4),
                              Text(days[i], style: text.bodySmall),
                            ],
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '${(42 * intro).round()} minutes this week',
                    style: text.bodyMedium!.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A phone with a lock: everything stays on the device.
class PrivacyArt extends StatelessWidget {
  const PrivacyArt({super.key, this.height = 150});
  final double height;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LoopingArt(
      loops: 3,
      period: const Duration(milliseconds: 2600),
      builder: (context, t, intro) {
        final pulse = .5 + .5 * math.sin(t * 2 * math.pi);
        return SizedBox(
          height: height,
          child: Center(
            child: Stack(
              alignment: Alignment.center,
              children: [
                for (final r in [1.0, .72])
                  Container(
                    width: height * r * (.9 + .1 * pulse),
                    height: height * r * (.9 + .1 * pulse),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colors.primary.withValues(alpha: .07 * intro),
                    ),
                  ),
                Container(
                  width: height * .42,
                  height: height * .7,
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: colors.onSurface, width: 2.5),
                  ),
                  child: Icon(
                    Icons.lock_rounded,
                    color: colors.primary,
                    size: height * .22,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// A notification bell that swings gently.
class BellArt extends StatelessWidget {
  const BellArt({super.key, this.size = 120});
  final double size;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LoopingArt(
      loops: 3,
      period: const Duration(milliseconds: 1800),
      builder: (context, t, intro) {
        // Ring for the first part of each loop, then rest.
        final ring = t < .45 ? math.sin(t / .45 * 4 * math.pi) * (1 - t) : 0.0;
        return SizedBox.square(
          dimension: size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      VoiceLabMark.transBlue.withValues(alpha: .35),
                      VoiceLabMark.transPink.withValues(alpha: .35),
                    ],
                  ),
                ),
              ),
              Transform.rotate(
                angle: ring * .35,
                alignment: const Alignment(0, -.8),
                child: Icon(
                  Icons.notifications_rounded,
                  size: size * .52,
                  color: colors.onSurface,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Bars bouncing in the flag colours, for the final page.
class CelebrationArt extends StatelessWidget {
  const CelebrationArt({super.key, this.size = 150});
  final double size;
  @override
  Widget build(BuildContext context) => LoopingArt(
    loops: 3,
    period: const Duration(milliseconds: 1500),
    builder: (context, t, intro) => SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _CelebrationPainter(t, intro)),
    ),
  );
}

class _CelebrationPainter extends CustomPainter {
  _CelebrationPainter(this.t, this.intro);
  final double t, intro;
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    const tones = [
      VoiceLabMark.transBlue,
      VoiceLabMark.transPink,
      VoiceLabMark.white,
      VoiceLabMark.transPink,
      VoiceLabMark.transBlue,
    ];
    // Sparkles bursting outward.
    for (var i = 0; i < 14; i++) {
      final a = i / 14 * 2 * math.pi;
      final r = size.width * (.28 + .2 * intro);
      final p = c + Offset(math.cos(a), math.sin(a)) * r;
      canvas.drawCircle(
        p,
        2.5 + 1.5 * math.sin((t + i / 14) * 2 * math.pi),
        Paint()..color = tones[i % 5].withValues(alpha: .9 * intro),
      );
    }
    final w = size.width * .07;
    for (var i = 0; i < 5; i++) {
      final h =
          size.height *
          (.18 +
              .2 *
                  (.5 +
                      .5 * math.sin((t + (i - 2).abs() * .16) * 2 * math.pi))) *
          intro;
      final x = c.dx + (i - 2) * w * 1.7 - w / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(x, c.dy - h, x + w, c.dy + h),
          Radius.circular(w / 2),
        ),
        Paint()
          ..color = tones[i] == VoiceLabMark.white
              ? const Color(0xFFB8C0CC)
              : tones[i],
      );
    }
  }

  @override
  bool shouldRepaint(_CelebrationPainter old) =>
      old.t != t || old.intro != intro;
}

class _ArtFrame extends StatelessWidget {
  const _ArtFrame({required this.height, required this.child});
  final double height;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: child,
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.color, this.opacity = 1});
  final String text;
  final Color color;
  final double opacity;
  @override
  Widget build(BuildContext context) => Opacity(
    opacity: opacity,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: .5)),
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelMedium!.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ),
  );
}
