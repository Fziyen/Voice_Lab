import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:material_ui/material_ui.dart';

/// Two panes sharing the space, like a phone's split screen: stacked in
/// portrait windows, side by side in wide ones. Drag the handle between them
/// to give one more room; tap it and it opens into a small bar of options
/// (flip the panes, share evenly); double-tap it to share evenly at once.
class SplitPanes extends StatefulWidget {
  const SplitPanes({
    super.key,
    required this.first,
    required this.second,
    this.ratio = .5,
    this.onRatioChanged,
    this.onSwap,
    this.minPaneHeight = 150,
    this.minPaneWidth = 300,
    this.semanticLabel = 'Pane divider',
  });

  /// Top (stacked) or left (side by side).
  final Widget first;
  final Widget second;

  /// Share of the space for [first], between 0 and 1.
  final double ratio;

  /// Called when a resize ends, to keep the choice.
  final ValueChanged<double>? onRatioChanged;

  /// Puts each pane in the other's place; offered as Flip on the handle.
  final VoidCallback? onSwap;

  /// Each pane keeps at least this height. When the window can't fit two,
  /// both keep it and the panes scroll together instead of being crushed.
  final double minPaneHeight;

  /// Side by side only when each pane gets at least this width.
  final double minPaneWidth;
  final String semanticLabel;

  /// Space the divider and its handle take between the panes.
  static const dividerExtent = 20.0;

  /// Whether a window of [size] puts the panes side by side.
  static bool sideBySide(Size size, {double minPaneWidth = 300}) =>
      size.width > size.height &&
      size.width >= 2 * minPaneWidth + dividerExtent;

  @override
  State<SplitPanes> createState() => _SplitPanesState();
}

class _SplitPanesState extends State<SplitPanes>
    with SingleTickerProviderStateMixin {
  late double ratio = widget.ratio;
  bool dragging = false;

  /// The handle's options open in place over it, above both panes.
  final _anchor = LayerLink();
  final _options = OverlayPortalController();
  bool optionsOpen = false;
  late final AnimationController _reveal;

  @override
  void initState() {
    super.initState();
    _reveal =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 160),
          reverseDuration: const Duration(milliseconds: 100),
        )..addStatusListener((status) {
          if (status == AnimationStatus.dismissed && _options.isShowing) {
            _options.hide();
          }
        });
  }

  void _showOptions() {
    setState(() => optionsOpen = true);
    _options.show();
    _reveal.forward();
  }

  void _hideOptions() {
    if (!optionsOpen) return;
    setState(() => optionsOpen = false);
    _reveal.reverse();
  }

  @override
  void dispose() {
    _reveal.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant SplitPanes oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!dragging && widget.ratio != oldWidget.ratio) ratio = widget.ratio;
  }

  void _commit() => widget.onRatioChanged?.call(ratio);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final horizontal = SplitPanes.sideBySide(
        box.biggest,
        minPaneWidth: widget.minPaneWidth,
      );
      final total = horizontal ? box.maxWidth : box.maxHeight;
      final min = horizontal ? widget.minPaneWidth : widget.minPaneHeight;
      final room = total - SplitPanes.dividerExtent;

      // Too short for two panes: each keeps its minimum and they scroll.
      if (!horizontal && room < 2 * min) {
        return SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: min, child: widget.first),
              _divider(context, horizontal: false, room: 0, min: min),
              SizedBox(height: min, child: widget.second),
            ],
          ),
        );
      }
      final lowest = min / room, highest = 1 - lowest;
      final first = room * ratio.clamp(lowest, highest);
      final panes = Flex(
        direction: horizontal ? Axis.horizontal : Axis.vertical,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: horizontal ? first : null,
            height: horizontal ? null : first,
            child: widget.first,
          ),
          _divider(context, horizontal: horizontal, room: room, min: min),
          Expanded(child: widget.second),
        ],
      );
      // Side by side in a very short window: keep a usable height and
      // scroll, as stacked panes do.
      if (horizontal && box.maxHeight < widget.minPaneHeight) {
        return SingleChildScrollView(
          child: SizedBox(height: widget.minPaneHeight, child: panes),
        );
      }
      return panes;
    },
  );

  Widget _divider(
    BuildContext context, {
    required bool horizontal,
    required double room,
    required double min,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final resizable = room > 0;
    final lowest = resizable ? min / room : .5, highest = 1 - lowest;
    double clamped(double value) => value.clamp(lowest, highest);
    void step(double by) {
      setState(() => ratio = clamped(ratio + by));
      _commit();
    }

    String percent(double value) => '${(clamped(value) * 100).round()}%';
    const extent = SplitPanes.dividerExtent;
    final line = ColoredBox(color: scheme.outlineVariant);
    final handle = AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      width: horizontal ? 4 : 36,
      height: horizontal ? 36 : 4,
      decoration: BoxDecoration(
        color: dragging || optionsOpen ? scheme.primary : scheme.outline,
        borderRadius: BorderRadius.circular(2),
      ),
    );
    final body = SizedBox(
      width: horizontal ? extent : null,
      height: horizontal ? null : extent,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: SizedBox(
              width: horizontal ? 1 : double.infinity,
              height: horizontal ? double.infinity : 1,
              child: line,
            ),
          ),
          if (resizable)
            Center(
              child: CompositedTransformTarget(link: _anchor, child: handle),
            ),
        ],
      ),
    );
    if (!resizable) return body;
    void start(DragStartDetails _) {
      _hideOptions();
      setState(() => dragging = true);
    }

    void update(DragUpdateDetails d) => setState(
      () => ratio = clamped(
        (room * clamped(ratio) + (horizontal ? d.delta.dx : d.delta.dy)) / room,
      ),
    );
    void end([DragEndDetails? _]) {
      setState(() => dragging = false);
      _commit();
    }

    void even() {
      setState(() => ratio = .5);
      _commit();
    }

    void flip() => widget.onSwap?.call();

    return OverlayPortal(
      controller: _options,
      overlayChildBuilder: (context) =>
          _optionsBar(context, horizontal: horizontal, flip: flip, even: even),
      child: _gestures(
        horizontal: horizontal,
        percent: percent,
        step: step,
        even: even,
        flip: flip,
        start: start,
        update: update,
        end: end,
        child: body,
      ),
    );
  }

  /// The handle opened up: Flip (when the panes can swap) and Even, centred
  /// on the handle. Choosing one, or tapping anywhere else, closes it.
  Widget _optionsBar(
    BuildContext context, {
    required bool horizontal,
    required VoidCallback flip,
    required VoidCallback even,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final shown = CurvedAnimation(parent: _reveal, curve: Curves.easeOutCubic);
    Widget option(IconData icon, String label, VoidCallback action) =>
        TextButton.icon(
          onPressed: () {
            _hideOptions();
            action();
          },
          icon: Icon(icon, size: 20),
          label: Text(label),
          style: TextButton.styleFrom(
            foregroundColor: scheme.onSurface,
            shape: const StadiumBorder(),
            minimumSize: const Size(48, 40),
            padding: const EdgeInsets.symmetric(horizontal: 14),
          ),
        );
    return Positioned(
      left: 0,
      top: 0,
      child: CompositedTransformFollower(
        link: _anchor,
        targetAnchor: Alignment.center,
        followerAnchor: Alignment.center,
        child: TapRegion(
          groupId: _anchor,
          onTapOutside: (_) => _hideOptions(),
          child: FadeTransition(
            opacity: shown,
            child: ScaleTransition(
              scale: Tween(begin: .6, end: 1.0).animate(shown),
              child: Material(
                color: scheme.surface,
                elevation: 3,
                shadowColor: scheme.shadow,
                shape: StadiumBorder(
                  side: BorderSide(color: scheme.outlineVariant),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.onSwap != null)
                        option(
                          horizontal
                              ? Icons.swap_horiz_rounded
                              : Icons.swap_vert_rounded,
                          'Flip',
                          flip,
                        ),
                      option(
                        horizontal
                            ? Icons.align_horizontal_center_rounded
                            : Icons.align_vertical_center_rounded,
                        'Even',
                        even,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _gestures({
    required bool horizontal,
    required String Function(double) percent,
    required void Function(double) step,
    required VoidCallback even,
    required VoidCallback flip,
    required GestureDragStartCallback start,
    required GestureDragUpdateCallback update,
    required void Function([DragEndDetails?]) end,
    required Widget child,
  }) {
    return Semantics(
      label: widget.semanticLabel,
      hint: 'Drag to resize. Tap the handle for options.',
      customSemanticsActions: {
        if (widget.onSwap != null)
          const CustomSemanticsAction(label: 'Flip panes'): flip,
        const CustomSemanticsAction(label: 'Share space evenly'): even,
      },
      slider: true,
      value: percent(ratio),
      increasedValue: percent(ratio + .1),
      decreasedValue: percent(ratio - .1),
      onIncrease: () => step(.1),
      onDecrease: () => step(-.1),
      child: MouseRegion(
        cursor: horizontal
            ? SystemMouseCursors.resizeColumn
            : SystemMouseCursors.resizeRow,
        child: TapRegion(
          // Inside the options' group: tapping the handle again closes them
          // rather than closing and reopening.
          groupId: _anchor,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            // The handle stays under the finger from the first pixel.
            dragStartBehavior: DragStartBehavior.down,
            onTap: () => optionsOpen ? _hideOptions() : _showOptions(),
            onDoubleTap: () {
              _hideOptions();
              even();
            },
            onHorizontalDragStart: horizontal ? start : null,
            onHorizontalDragUpdate: horizontal ? update : null,
            onHorizontalDragEnd: horizontal ? end : null,
            onHorizontalDragCancel: horizontal ? end : null,
            onVerticalDragStart: horizontal ? null : start,
            onVerticalDragUpdate: horizontal ? null : update,
            onVerticalDragEnd: horizontal ? null : end,
            onVerticalDragCancel: horizontal ? null : end,
            child: child,
          ),
        ),
      ),
    );
  }
}
