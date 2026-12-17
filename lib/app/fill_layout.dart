import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Layouts for pages that fill the window: graphs take the height the text
/// leaves, but never get squeezed below a usable size. Given no height to
/// fill (in a scroll view), they are as tall as the text plus those
/// minimums, so a short window scrolls instead.

class FillParentData extends ContainerBoxParentData<RenderBox> {
  /// Share of the spare height in a [FillColumn]; 0 for a child at its own
  /// height.
  int flex = 0;

  /// The least height this child gets; null measures it (it must then be
  /// able to size itself without a height limit, like a [FillColumn]).
  double? minHeight;
}

/// A child of [FillColumn] that shares the spare height, or of
/// [EvenColumns] with a fixed minimum.
class Fill extends ParentDataWidget<FillParentData> {
  const Fill({super.key, this.flex = 1, this.minHeight, required super.child});
  final int flex;
  final double? minHeight;

  @override
  void applyParentData(RenderObject renderObject) {
    final data = renderObject.parentData! as FillParentData;
    if (data.flex == flex && data.minHeight == minHeight) return;
    data
      ..flex = flex
      ..minHeight = minHeight;
    renderObject.parent?.markNeedsLayout();
  }

  @override
  Type get debugTypicalAncestorWidgetClass => FillColumn;
}

double _measure(RenderBox child, BoxConstraints width) {
  final min = (child.parentData! as FillParentData).minHeight;
  if (min != null) return min;
  child.layout(width, parentUsesSize: true);
  return child.size.height;
}

/// A column whose [Fill] children share the height the others leave, by
/// flex, each getting at least its minimum. Children start at the left, or
/// take the full width with [stretch].
class FillColumn extends MultiChildRenderObjectWidget {
  const FillColumn({super.key, this.stretch = false, super.children});
  final bool stretch;

  @override
  RenderFillColumn createRenderObject(BuildContext context) =>
      RenderFillColumn(stretch);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderFillColumn renderObject,
  ) => renderObject.stretch = stretch;
}

class RenderFillColumn extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, FillParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, FillParentData> {
  RenderFillColumn(this._stretch);

  bool _stretch;
  set stretch(bool value) {
    if (value == _stretch) return;
    _stretch = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! FillParentData) {
      child.parentData = FillParentData();
    }
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final across = _stretch
        ? BoxConstraints.tightFor(width: width)
        : BoxConstraints(maxWidth: width);
    var fixed = 0.0;
    final fills = <RenderBox, double>{};
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final data = child.parentData! as FillParentData;
      if (data.flex > 0) {
        fills[child] = _measure(child, across);
      } else {
        child.layout(across, parentUsesSize: true);
        fixed += child.size.height;
      }
    }
    final needed = fixed + fills.values.fold(0.0, (a, b) => a + b);
    final height = constraints.hasBoundedHeight
        ? constraints.maxHeight
        : math.max(constraints.minHeight, needed);

    // Share the spare height by flex; a child whose share is below its
    // minimum keeps the minimum, and the rest share what is left.
    final heights = Map.of(fills);
    final open = fills.keys.toSet();
    var spare = height - fixed;
    while (open.isNotEmpty) {
      final flex = open.fold(
        0,
        (a, c) => a + (c.parentData! as FillParentData).flex,
      );
      final perFlex = math.max(0.0, spare) / flex;
      final short = open
          .where(
            (c) => (c.parentData! as FillParentData).flex * perFlex < fills[c]!,
          )
          .toList();
      if (short.isEmpty) {
        for (final c in open) {
          heights[c] = (c.parentData! as FillParentData).flex * perFlex;
        }
        break;
      }
      for (final c in short) {
        open.remove(c);
        spare -= fills[c]!;
      }
    }

    var y = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      (child.parentData! as FillParentData).offset = Offset(0, y);
      if (heights[child] case final h?) {
        // Not reading its size keeps a graph's redraws from relaying out
        // the whole page.
        child.layout(across.copyWith(minHeight: h, maxHeight: h));
        y += h;
      } else {
        y += child.size.height;
      }
    }
    size = constraints.constrain(Size(width, height));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

/// Equal-width columns, all as tall as the tallest one needs, or as the
/// height given.
class EvenColumns extends MultiChildRenderObjectWidget {
  const EvenColumns({super.key, this.gap = 0, super.children});
  final double gap;

  @override
  RenderEvenColumns createRenderObject(BuildContext context) =>
      RenderEvenColumns(gap);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderEvenColumns renderObject,
  ) => renderObject.gap = gap;
}

class RenderEvenColumns extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, FillParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, FillParentData> {
  RenderEvenColumns(this._gap);

  double _gap;
  set gap(double value) {
    if (value == _gap) return;
    _gap = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! FillParentData) {
      child.parentData = FillParentData();
    }
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final columnWidth = math.max(
      0.0,
      (width - _gap * math.max(0, childCount - 1)) / math.max(1, childCount),
    );
    final across = BoxConstraints.tightFor(width: columnWidth);
    var height = constraints.minHeight;
    if (constraints.hasBoundedHeight) {
      height = constraints.maxHeight;
    } else {
      for (var child = firstChild; child != null; child = childAfter(child)) {
        height = math.max(height, _measure(child, across));
      }
    }
    var x = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      child.layout(BoxConstraints.tight(Size(columnWidth, height)));
      (child.parentData! as FillParentData).offset = Offset(x, 0);
      x += columnWidth + _gap;
    }
    size = constraints.constrain(Size(width, height));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
