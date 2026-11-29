import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Reserves the largest text layout in a known set of readout states.
/// Reservation responds to width, theme and text scaling, not incoming audio.
/// Only the current text is rendered/exposed to accessibility services.
class StableAnalysisText extends StatefulWidget {
  const StableAnalysisText(
    this.text, {
    super.key,
    required this.sizingTexts,
    this.style,
    this.reserveWidth = false,
    this.textAlign,
  }) : span = null,
       sizingSpans = const [];
  const StableAnalysisText.rich(
    this.span, {
    super.key,
    required this.sizingSpans,
    this.style,
    this.reserveWidth = false,
    this.textAlign,
  }) : text = null,
       sizingTexts = const [];
  final String? text;
  final InlineSpan? span;
  final List<String> sizingTexts;
  final List<InlineSpan> sizingSpans;
  final TextStyle? style;
  final bool reserveWidth;
  final TextAlign? textAlign;
  @override
  State<StableAnalysisText> createState() => _StableAnalysisTextState();
}

class _StableAnalysisTextState extends State<StableAnalysisText> {
  Object? layoutKey;
  List<InlineSpan> samples = const [];
  Size reserved = Size.zero;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final style = DefaultTextStyle.of(context).style.merge(widget.style);
      final scaler = MediaQuery.textScalerOf(context);
      final direction = Directionality.of(context);
      final locale = Localizations.maybeLocaleOf(context);
      final key = (constraints.maxWidth, style, scaler, direction, locale);
      final sizing = widget.span == null
          ? [for (final text in widget.sizingTexts) TextSpan(text: text)]
          : widget.sizingSpans;
      if (layoutKey != key || !listEquals(samples, sizing)) {
        double width = 0, height = 0;
        for (final span in sizing) {
          final painter = TextPainter(
            text: TextSpan(children: [span], style: style),
            textScaler: scaler,
            textDirection: direction,
            locale: locale,
          )..layout(maxWidth: constraints.maxWidth);
          width = math.max(width, painter.width);
          height = math.max(height, painter.height);
          painter.dispose();
        }
        reserved = Size(width, height);
        layoutKey = key;
        samples = List.of(sizing);
      }
      return SizedBox(
        height: reserved.height,
        width: widget.reserveWidth ? reserved.width : null,
        child: widget.span == null
            ? Text(widget.text!, style: style, textAlign: widget.textAlign)
            : Text.rich(
                widget.span!,
                style: style,
                textAlign: widget.textAlign,
              ),
      );
    },
  );
}

/// Keeps the space of the largest of [sizing] (laid out invisibly), so a
/// [child] whose content changes (chips, rows of values) never changes the
/// height of what's around it. Use for anything that isn't plain text;
/// for text, use [StableAnalysisText].
class StableBox extends StatelessWidget {
  const StableBox({
    super.key,
    required this.child,
    required this.sizing,
    this.alignment = AlignmentDirectional.topStart,
  });
  final Widget child;
  final List<Widget> sizing;
  final AlignmentGeometry alignment;
  @override
  Widget build(BuildContext context) => Stack(
    alignment: alignment,
    children: [
      for (final s in sizing)
        ExcludeSemantics(
          child: IgnorePointer(
            child: ExcludeFocus(child: _SizingOnly(child: s)),
          ),
        ),
      child,
    ],
  );
}

const pitchSignalStates = [
  'Voiced',
  'Clipping — reduce input level',
  'Insufficient signal',
  'Unvoiced / acquiring signal',
  'Listening • waiting for voiced sound',
  'Unavailable • microphone off',
];

const formantSignalStates = [
  'Unavailable • insufficient supported signal',
  'Unavailable • microphone off',
  'Measured • from the last voiced moment',
  'Too noisy for resonance • try a quieter spot',
];

/// Lays out its child for size only: never painted, and treated as
/// offstage, so finders and tools see only the real content.
class _SizingOnly extends SingleChildRenderObjectWidget {
  const _SizingOnly({required super.child});
  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderOpacity(opacity: 0);
  @override
  SingleChildRenderObjectElement createElement() => _SizingOnlyElement(this);
}

class _SizingOnlyElement extends SingleChildRenderObjectElement {
  _SizingOnlyElement(super.widget);
  @override
  void debugVisitOnstageChildren(ElementVisitor visitor) {}
}
