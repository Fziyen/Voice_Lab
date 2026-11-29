import 'dart:math' as math;
import 'dart:ui' show lerpDouble;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../app/design_tokens.dart';
import 'streak.dart';

/// Flame button for the top-right of Home. Shows the current streak and
/// opens the streak calendar, which grows out of the button and shrinks back
/// into it when closed (tap anywhere else, or Back).
class StreakButton extends StatefulWidget {
  const StreakButton({super.key, required this.stats});
  final StreakStats stats;
  @override
  State<StreakButton> createState() => _StreakButtonState();
}

class _StreakButtonState extends State<StreakButton> {
  final _key = GlobalKey();

  void _open() {
    final box = _key.currentContext!.findRenderObject()! as RenderBox;
    final anchor = box.localToGlobal(Offset.zero) & box.size;
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      _StreakCalendarRoute(
        anchor: anchor,
        stats: widget.stats,
        button: _buttonContent(context),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    final s = widget.stats;
    final lit = s.current > 0;
    final flame = lit ? FeatureColors.flame(context) : colors.onSurfaceVariant;
    return Semantics(
      button: true,
      label: lit
          ? 'Practice streak: ${s.current} ${s.current == 1 ? 'day' : 'days'}. Show streak calendar'
          : 'No practice streak yet. Show streak calendar',
      excludeSemantics: true,
      child: Tooltip(
        message: 'Practice streak',
        child: Material(
          key: _key,
          color: lit ? flame.withValues(alpha: .1) : Colors.transparent,
          shape: StadiumBorder(
            side: BorderSide(
              color: lit ? flame.withValues(alpha: .35) : colors.outlineVariant,
            ),
          ),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: _open,
            child: _buttonContent(context),
          ),
        ),
      ),
    );
  }

  /// The flame and count; also drawn inside the opening calendar so the
  /// button visibly turns into it.
  Widget _buttonContent(BuildContext context) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    final s = widget.stats;
    final lit = s.current > 0;
    return Padding(
      padding: EdgeInsets.fromLTRB(10, 6, lit ? 12 : 10, 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            lit
                ? Icons.local_fire_department_rounded
                : Icons.local_fire_department_outlined,
            size: 24,
            color: lit ? FeatureColors.flame(context) : colors.onSurfaceVariant,
          ),
          if (lit) ...[
            const SizedBox(width: 3),
            Text(
              '${s.current}',
              style: theme.textTheme.titleMedium!.copyWith(
                fontWeight: FontWeight.w700,
                color: colors.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// See-through route: the calendar floats over Home and tapping outside it
/// pops the route. The open/close is a container transform: the button's
/// own shape grows into the calendar panel (and back), so the calendar is
/// revealed, never stretched.
class _StreakCalendarRoute extends PopupRoute<void> {
  _StreakCalendarRoute({
    required this.anchor,
    required this.stats,
    required this.button,
  });
  final Rect anchor;
  final StreakStats stats;
  final Widget button;

  @override
  Color? get barrierColor => Colors.black.withValues(alpha: .28);
  @override
  bool get barrierDismissible => true;
  @override
  String? get barrierLabel => 'Close streak calendar';
  @override
  Duration get transitionDuration => const Duration(milliseconds: 450);
  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 380);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final size = MediaQuery.sizeOf(context);
    final width = math.min(340.0, size.width - 24);
    // The panel's top-right corner sits on the button's top-right corner, so
    // the button expands into it.
    final right = (size.width - anchor.right).clamp(12.0, size.width - width);
    final local = Rect.fromLTWH(
      // The button's position inside the panel.
      anchor.left - (size.width - right - width),
      0,
      anchor.width,
      anchor.height,
    );
    final animate = !MediaQuery.disableAnimationsOf(context);
    return Stack(
      children: [
        Positioned(
          top: anchor.top,
          right: right,
          width: width,
          child: _ContainerTransform(
            animation: animate ? animation : kAlwaysCompleteAnimation,
            from: local,
            button: button,
            child: _StreakCalendar(stats: stats),
          ),
        ),
      ],
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child; // All motion happens in _ContainerTransform.
}

/// Morphs a shape from the button's rectangle [from] (in this widget's
/// coordinates) into the full panel. The panel's content is laid out at full
/// size the whole time and only fades in once there's room for it; the
/// button's flame fades out as the shape grows. Reversed on close.
class _ContainerTransform extends StatelessWidget {
  const _ContainerTransform({
    required this.animation,
    required this.from,
    required this.button,
    required this.child,
  });
  final Animation<double> animation;
  final Rect from;
  final Widget button;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final flame = FeatureColors.flame(context);
    final curve = CurvedAnimation(
      parent: animation,
      // Opening: quick out of the button, long gentle settle. Closing: holds
      // a moment while the content fades, then glides into the button and
      // settles there.
      curve: Curves.easeInOutCubicEmphasized,
      reverseCurve: Curves.easeInOutCubic,
    );
    final buttonColor = Color.alphaBlend(
      flame.withValues(alpha: .1),
      colors.surface,
    );
    return AnimatedBuilder(
      animation: curve,
      child: child,
      builder: (context, content) {
        final t = curve.value;
        final closing = animation.status == AnimationStatus.reverse;
        // Content appears only once the panel is nearly full size, and goes
        // first when closing, so the moving shape never cuts through it.
        final contentOpacity = closing
            ? ((t - .8) / .2).clamp(0.0, 1.0)
            : ((t - .72) / .26).clamp(0.0, 1.0);
        final buttonOpacity = (1 - t / .3).clamp(0.0, 1.0);
        final radius = lerpDouble(from.height / 2, 16, t)!;
        final clipper = _MorphClipper(from, t, radius);
        return CustomPaint(
          foregroundPainter: _MorphOutline(
            clipper,
            Color.lerp(flame.withValues(alpha: .35), colors.outlineVariant, t)!,
          ),
          child: PhysicalShape(
            clipper: clipper,
            clipBehavior: Clip.antiAlias,
            // A soft, wide shadow rather than a dark edge.
            elevation: 10 * t,
            shadowColor: Colors.black.withValues(alpha: .14),
            color: Color.lerp(buttonColor, colors.surface, t)!,
            child: Stack(
              children: [
                Opacity(
                  opacity: contentOpacity,
                  child: Transform.translate(
                    // A short settle into place as it appears.
                    offset: Offset(0, 8 * (1 - contentOpacity)),
                    child: content,
                  ),
                ),
                if (buttonOpacity > 0)
                  Positioned.fromRect(
                    rect: from,
                    child: Opacity(
                      opacity: buttonOpacity,
                      child: FittedBox(child: button),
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

class _MorphClipper extends CustomClipper<Path> {
  _MorphClipper(this.from, this.t, this.radius);
  final Rect from;
  final double t, radius;
  Rect rect(Size size) => Rect.lerp(from, Offset.zero & size, t)!;
  @override
  Path getClip(Size size) => Path()
    ..addRRect(RRect.fromRectAndRadius(rect(size), Radius.circular(radius)));
  @override
  bool shouldReclip(_MorphClipper old) =>
      old.t != t || old.from != from || old.radius != radius;
}

class _MorphOutline extends CustomPainter {
  _MorphOutline(this.clipper, this.color);
  final _MorphClipper clipper;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    clipper.getClip(size),
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1,
  );
  @override
  bool shouldRepaint(_MorphOutline old) =>
      old.clipper.t != clipper.t || old.color != color;
}

class _StreakCalendar extends StatefulWidget {
  const _StreakCalendar({required this.stats});
  final StreakStats stats;
  @override
  State<_StreakCalendar> createState() => _StreakCalendarState();
}

class _StreakCalendarState extends State<_StreakCalendar> {
  late DateTime month = DateTime(
    widget.stats.today.year,
    widget.stats.today.month,
  );

  DateTime get firstMonth {
    if (widget.stats.days.isEmpty) return month;
    final first = widget.stats.days.reduce((a, b) => a.isBefore(b) ? a : b);
    return DateTime(first.year, first.month);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    final s = widget.stats;
    final flame = FeatureColors.flame(context);
    final thisMonth = DateTime(s.today.year, s.today.month);
    final canBack = month.isAfter(firstMonth);
    final canForward = month.isBefore(thisMonth);
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final leading = DateTime(month.year, month.month).weekday - 1; // Monday
    final practisedThisMonth = s.days
        .where((d) => d.year == month.year && d.month == month.month)
        .length;
    const monthNames = [
      'January', 'February', 'March', 'April', 'May', 'June', 'July', //
      'August', 'September', 'October', 'November', 'December',
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.local_fire_department_rounded,
                size: 34,
                color: s.current > 0 ? flame : colors.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        s.current == 0
                            ? 'No streak yet'
                            : '${s.current}-day streak',
                        style: theme.textTheme.titleLarge!.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      s.current == 0
                          ? 'Record today to start one.'
                          : s.practisedToday()
                          ? 'Done for today · best ${s.best} ${s.best == 1 ? 'day' : 'days'}'
                          : 'Practise today to keep it going · best ${s.best}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: LabSpace.md),
          Row(
            children: [
              IconButton(
                tooltip: 'Previous month',
                onPressed: canBack
                    ? () => setState(
                        () => month = DateTime(month.year, month.month - 1),
                      )
                    : null,
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Expanded(
                child: Column(
                  children: [
                    Text(
                      '${monthNames[month.month - 1]} ${month.year}',
                      style: theme.textTheme.titleSmall,
                    ),
                    Text(
                      '$practisedThisMonth ${practisedThisMonth == 1 ? 'day' : 'days'} practised',
                      style: theme.textTheme.labelSmall!.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Next month',
                onPressed: canForward
                    ? () => setState(
                        () => month = DateTime(month.year, month.month + 1),
                      )
                    : null,
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
          const SizedBox(height: LabSpace.xs),
          Row(
            children: [
              for (final d in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                Expanded(
                  child: Text(
                    d,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelSmall!.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: LabSpace.xs),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
            children: [
              for (var i = 0; i < leading; i++) const SizedBox.shrink(),
              for (var day = 1; day <= daysInMonth; day++)
                _DayCell(
                  day: day,
                  practised: s.days.contains(
                    DateTime(month.year, month.month, day),
                  ),
                  today: DateTime(month.year, month.month, day) == s.today,
                  future: DateTime(
                    month.year,
                    month.month,
                    day,
                  ).isAfter(s.today),
                  flame: flame,
                  minutes:
                      s.minutes[DateTime(month.year, month.month, day)] ?? 0,
                ),
            ],
          ),
          const SizedBox(height: LabSpace.sm),
          Text(
            'Every recording counts, saved or not.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.practised,
    required this.today,
    required this.future,
    required this.flame,
    required this.minutes,
  });
  final int day;
  final bool practised, today, future;
  final Color flame;
  final double minutes;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    return Semantics(
      label:
          'Day $day${practised ? ', practised ${minutes.round()} minutes' : ''}${today ? ', today' : ''}',
      excludeSemantics: true,
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: practised ? flame : null,
          border: today
              ? Border.all(
                  color: practised ? colors.onSurface : flame,
                  width: 2,
                )
              : null,
        ),
        child: Text(
          '$day',
          style: theme.textTheme.labelMedium!.copyWith(
            color: practised
                ? Colors.white
                : future
                ? colors.onSurfaceVariant.withValues(alpha: .5)
                : colors.onSurface,
            fontWeight: practised || today ? FontWeight.w700 : FontWeight.w500,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}
