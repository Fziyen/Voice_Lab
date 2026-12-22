import 'package:material_ui/material_ui.dart';
import 'design_tokens.dart';

/// Select field with an optional label. The menu opens below the field, at
/// least as wide (the stock dropdown covers nearby text), and checks the
/// chosen option.
class LabSelect<T> extends StatefulWidget {
  const LabSelect({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.label,
    this.semanticLabel,
    this.icon,
    this.dense = false,
    this.leadingBuilder,
    this.optionIcons,
    this.menuHeight = 360,
  });

  final T value;
  final List<(T, String)> options;
  final ValueChanged<T>? onChanged;

  /// Small label shown above the field (never overlapping it).
  final String? label;
  final String? semanticLabel;
  final IconData? icon;

  /// Compact (36 px) field for toolbars.
  final bool dense;

  /// Optional picture beside each option (and the chosen value in the
  /// field), e.g. app icon previews.
  final Widget Function(T value)? leadingBuilder;

  /// Optional icons beside each option in the menu. The field itself keeps
  /// [icon].
  final Widget Function(T value)? optionIcons;

  /// The menu's tallest height before it scrolls (it never leaves the
  /// window, whatever this is).
  final double menuHeight;

  @override
  State<LabSelect<T>> createState() => _LabSelectState<T>();
}

class _LabSelectState<T> extends State<LabSelect<T>> {
  final _menu = MenuController();

  String get _selected => widget.options
      .firstWhere(
        (o) => o.$1 == widget.value,
        orElse: () => (widget.value, '—'),
      )
      .$2;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    final enabled = widget.onChanged != null;
    final field = LayoutBuilder(
      builder: (context, constraints) => MenuAnchor(
        controller: _menu,
        alignmentOffset: const Offset(0, 4),
        style: MenuStyle(
          minimumSize: WidgetStatePropertyAll(
            Size(constraints.maxWidth.isFinite ? constraints.maxWidth : 180, 0),
          ),
          // At the field's width, but wider when a label needs it (large
          // text), so options are never cut off; the window still bounds it.
          maximumSize: WidgetStatePropertyAll(
            Size(double.infinity, widget.menuHeight),
          ),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(vertical: 4),
          ),
          elevation: const WidgetStatePropertyAll(6),
          shadowColor: WidgetStatePropertyAll(
            Colors.black.withValues(alpha: .25),
          ),
        ),
        menuChildren: [
          for (final (value, label) in widget.options)
            MenuItemButton(
              onPressed: () {
                if (value != widget.value) widget.onChanged?.call(value);
              },
              style: MenuItemButton.styleFrom(
                minimumSize: Size(0, widget.leadingBuilder != null ? 52 : 40),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(LabRadius.control - 2),
                ),
              ),
              leadingIcon: SizedBox(
                width: 18,
                child: value == widget.value
                    ? Icon(
                        Icons.check_rounded,
                        size: 16,
                        color: colors.onSurface,
                      )
                    : null,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: constraints.maxWidth.isFinite
                      ? (constraints.maxWidth - 62).clamp(0, double.infinity)
                      : 0,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.leadingBuilder ?? widget.optionIcons
                        case final leading?) ...[
                      leading(value),
                      const SizedBox(width: 10),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium!.copyWith(
                          fontWeight: value == widget.value
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
        builder: (context, controller, _) => Semantics(
          button: true,
          enabled: enabled,
          label: widget.semanticLabel ?? widget.label,
          value: _selected,
          child: Material(
            color: colors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(LabRadius.control),
              side: BorderSide(
                color: controller.isOpen
                    ? colors.onSurfaceVariant
                    : colors.outlineVariant,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: !enabled
                  ? null
                  : () => controller.isOpen
                        ? controller.close()
                        : controller.open(),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: widget.dense ? 36 : 44),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      if (widget.leadingBuilder != null) ...[
                        ExcludeSemantics(
                          child: widget.leadingBuilder!(widget.value),
                        ),
                        const SizedBox(width: 10),
                      ] else if (widget.icon != null) ...[
                        Icon(
                          widget.icon,
                          size: 17,
                          color: colors.onSurfaceVariant,
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: ExcludeSemantics(
                          child: Text(
                            _selected,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium!.copyWith(
                              fontWeight: FontWeight.w500,
                              color: enabled
                                  ? colors.onSurface
                                  : colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        controller.isOpen
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        size: 20,
                        color: colors.onSurfaceVariant,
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
    if (widget.label == null) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              widget.label!,
              style: theme.textTheme.labelMedium!.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ),
        field,
      ],
    );
  }
}
