import 'dart:io' show Platform;
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../app/voice_lab_mark.dart';

/// Looping illustrations for the introduction. Every drawing is periodic in
/// [t], so loops join seamlessly; reduced motion shows a still frame.
class LoopingArt extends StatefulWidget {
  const LoopingArt({
    super.key,
    required this.builder,
    this.period = const Duration(milliseconds: 2400),
  });

  /// [t] runs 0→1 every [period]; [intro] eases 0→1 once.
  final Widget Function(BuildContext context, double t, double intro) builder;
  final Duration period;

  /// Endless loops never settle, so tests keep the drawings still unless they
  /// opt in.
  static bool? animateInTests;
  static bool get _testHost =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  @override
  State<LoopingArt> createState() => _LoopingArtState();
}

class _LoopingArtState extends State<LoopingArt> with TickerProviderStateMixin {
  late final loop = AnimationController(vsync: this, duration: widget.period);
  late final intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  late final _both = Listenable.merge([loop, intro]);
  bool? _still;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still =
        MediaQuery.disableAnimationsOf(context) ||
        (LoopingArt._testHost && LoopingArt.animateInTests != true);
    if (still == _still) return;
    _still = still;
    if (still) {
      loop.stop();
      intro.stop();
      loop.value = .25;
      intro.value = 1;
    } else {
      loop.repeat();
      intro.forward();
    }
  }

  @override
  void dispose() {
    loop.dispose();
    intro.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    // Labels inside the drawings stop growing at 1.2× text scale.
    child: MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _both,
          builder: (context, _) => widget.builder(
            context,
            loop.value,
            Curves.easeOutCubic.transform(intro.value),
          ),
        ),
      ),
    ),
  );
}

const _tau = 2 * math.pi;

double _breath(double t) => .5 - .5 * math.cos(t * _tau);

class VoiceWaveArt extends StatelessWidget {
  const VoiceWaveArt({super.key, this.size = 168});
  final double size;
  @override
  Widget build(BuildContext context) => LoopingArt(
    period: const Duration(milliseconds: 3200),
    builder: (context, t, intro) => SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: VoiceLabMark.ink,
          borderRadius: BorderRadius.circular(size * .24),
          boxShadow: [
            BoxShadow(
              color: VoiceLabMark.transPink.withValues(
                alpha: (.2 + .1 * _breath(t)) * intro,
              ),
              blurRadius: 60,
              offset: const Offset(-14, 10),
            ),
            BoxShadow(
              color: VoiceLabMark.transBlue.withValues(
                alpha: (.3 - .1 * _breath(t)) * intro,
              ),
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
      final d = (i - n ~/ 2).abs();
      final ripple = math.sin((2 * t - d * .12) * _tau);
      final swell = math.sin((t + i * .09) * _tau);
      final h = base[i] * (.8 + .14 * ripple + .06 * swell) * intro;
      final half = math.max(w / 2, area * h / 2);
      final x = left + i * w * (1 + gapRatio);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(x, cy - half, x + w, cy + half),
          Radius.circular(w / 2),
        ),
        Paint()..color = colours[d],
      );
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.t != t || old.intro != intro;
}

class PitchLineArt extends StatelessWidget {
  const PitchLineArt({
    super.key,
    required this.band,
    required this.bandColor,
    this.height = 190,
  });

  /// Target band in Hz; null draws no band.
  final RangeValues? band;
  final Color bandColor;
  final double height;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final target = band ?? const RangeValues(150, 200);
    return LoopingArt(
      period: const Duration(seconds: 8),
      builder: (context, t, intro) {
        final step = (t * 16).floor() / 16;
        final hz = _pitchAt(target, step, 1);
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

/// Whole-number frequencies make the contour repeat exactly once per loop.
double _pitchAt(RangeValues target, double t, double x) {
  final mid = (target.start + target.end) / 2;
  final span = target.end - target.start;
  final p = (x + t) * _tau;
  return mid +
      span *
          (.4 * math.sin(p * 2) +
              .2 * math.sin(p * 5 + 1) +
              .1 * math.sin(p * 11 + 2));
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
    final lo = target.start - 60, hi = target.end + 60;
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
    final stroke = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path();
    final end = size.width * reveal;
    var drawing = false;
    for (double x = 0; x <= end; x += 1.5) {
      final phase = (x / size.width + t) * 2 % 1;
      if (phase > .44 && phase < .5) {
        drawing = false;
        continue;
      }
      final py = y(_pitchAt(target, t, x / size.width));
      drawing ? path.lineTo(x, py) : path.moveTo(x, py);
      drawing = true;
    }
    canvas.drawPath(path, stroke);
    final nowPhase = (1 + t) * 2 % 1;
    if (reveal >= 1 && !(nowPhase > .44 && nowPhase < .5)) {
      final dot = Offset(size.width - 2, y(_pitchAt(target, t, 1)));
      canvas.drawCircle(dot, 9, Paint()..color = line.withValues(alpha: .2));
      canvas.drawCircle(dot, 5, Paint()..color = line);
    }
  }

  @override
  bool shouldRepaint(_PitchPainter old) =>
      old.t != t || old.reveal != reveal || old.band != band;
}

class ResultsArt extends StatelessWidget {
  const ResultsArt({super.key, this.height = 190});
  final double height;
  static const _a = [18.0, 71.0, 11.0], _b = [9.0, 82.0, 9.0];
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    const labels = ['Too low', 'In range', 'Too high'];
    final tones = [colors.outline, colors.primary, colors.tertiary];
    return LoopingArt(
      period: const Duration(seconds: 6),
      builder: (context, t, intro) {
        final mix = Curves.easeInOutCubic.transform(
          ((_breath(t) - .15) / .7).clamp(0, 1),
        );
        final shares = [
          for (var i = 0; i < 3; i++) _a[i] + (_b[i] - _a[i]) * mix,
        ];
        return _ArtFrame(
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
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          Flexible(
                            child: FractionallySizedBox(
                              heightFactor: (.08 + shares[i] / 90) * intro,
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
        );
      },
    );
  }
}

class StreakArt extends StatelessWidget {
  const StreakArt({super.key, this.height = 190});
  final double height;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    const days = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    return LoopingArt(
      period: const Duration(seconds: 9),
      builder: (context, t, intro) {
        // 0–7: a day lights up each step; 7–8: hold; 8–9: fade out.
        final s = t * 9;
        final fade = s < 8 ? 1.0 : 1 - Curves.easeInOut.transform(s - 8);
        double day(int i) => Curves.easeOutBack
            .transform(((s - i - .3) / .7).clamp(0, 1))
            .clamp(0, 1.15);
        final lit = [for (var i = 0; i < 7; i++) day(i) > .5].where((v) => v);
        final count = s >= 8 ? 7 : lit.length;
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
                      Transform.scale(
                        scale: 1 + .08 * math.sin(t * 9 * _tau) * fade,
                        child: const Icon(
                          Icons.local_fire_department_rounded,
                          color: VoiceLabMark.transPink,
                          size: 34,
                        ),
                      ),
                      const SizedBox(width: 6),
                      SizedBox(
                        width: 150,
                        child: Text(
                          '$count day streak',
                          style: text.titleLarge!.copyWith(
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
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
                              SizedBox.square(
                                dimension: 30,
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    Container(
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: colors.outlineVariant,
                                          width: 2,
                                        ),
                                      ),
                                    ),
                                    Opacity(
                                      opacity: fade * day(i).clamp(0, 1),
                                      child: Transform.scale(
                                        scale: day(i),
                                        child: Container(
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: i.isEven
                                                ? VoiceLabMark.transBlue
                                                : VoiceLabMark.transPink,
                                          ),
                                          child: const Icon(
                                            Icons.check_rounded,
                                            size: 18,
                                            color: VoiceLabMark.ink,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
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
                    '${count * 6} minutes this week',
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

class PrivacyArt extends StatelessWidget {
  const PrivacyArt({super.key, this.height = 150});
  final double height;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LoopingArt(
      period: const Duration(milliseconds: 3600),
      builder: (context, t, intro) => SizedBox(
        height: height,
        child: Center(
          child: Stack(
            alignment: Alignment.center,
            children: [
              for (final (r, offset) in [(1.0, 0.0), (.72, .5)])
                Container(
                  width: height * r * (.88 + .12 * _breath(t + offset)),
                  height: height * r * (.88 + .12 * _breath(t + offset)),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colors.primary.withValues(alpha: .07 * intro),
                  ),
                ),
              Transform.translate(
                offset: Offset(0, -3 * math.sin(t * _tau)),
                child: Container(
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
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class BellArt extends StatelessWidget {
  const BellArt({super.key, this.size = 120});
  final double size;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LoopingArt(
      period: const Duration(milliseconds: 2400),
      builder: (context, t, intro) {
        final ring = t < .4
            ? math.sin(t / .4 * 3 * _tau) * math.sin(t / .4 * math.pi)
            : 0.0;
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
                    transform: GradientRotation(t * _tau),
                    colors: [
                      VoiceLabMark.transBlue.withValues(alpha: .35),
                      VoiceLabMark.transPink.withValues(alpha: .35),
                    ],
                  ),
                ),
              ),
              Transform.rotate(
                angle: ring * .32,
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

class CelebrationArt extends StatelessWidget {
  const CelebrationArt({super.key, this.size = 150});
  final double size;
  @override
  Widget build(BuildContext context) => LoopingArt(
    period: const Duration(milliseconds: 2400),
    builder: (context, t, intro) => SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _CelebrationPainter(t, intro)),
    ),
  );
}

class _CelebrationPainter extends CustomPainter {
  _CelebrationPainter(this.t, this.intro);
  final double t, intro;
  static const tones = [
    VoiceLabMark.transBlue,
    VoiceLabMark.transPink,
    Color(0xFFB8C0CC),
    VoiceLabMark.transPink,
    VoiceLabMark.transBlue,
  ];
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    // 15 sparkles turn a third of the way round per loop, so loops join
    // seamlessly.
    for (var i = 0; i < 15; i++) {
      final a = (i / 15 + t / 3) * _tau;
      final r = size.width * (.28 + .2 * intro);
      final p = c + Offset(math.cos(a), math.sin(a)) * r;
      final twinkle = _breath(t * 2 + i / 5);
      canvas.drawCircle(
        p,
        1.5 + 2.5 * twinkle,
        Paint()
          ..color = tones[i % 5].withValues(alpha: (.4 + .6 * twinkle) * intro),
      );
    }
    final w = size.width * .07;
    for (var i = 0; i < 5; i++) {
      final d = (i - 2).abs();
      final h = size.height * (.2 + .18 * _breath(t * 2 - d * .15)) * intro;
      final x = c.dx + (i - 2) * w * 1.7 - w / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(x, c.dy - h, x + w, c.dy + h),
          Radius.circular(w / 2),
        ),
        Paint()..color = tones[i],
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
