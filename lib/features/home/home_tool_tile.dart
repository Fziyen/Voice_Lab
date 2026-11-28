import 'package:flutter/material.dart';
import '../../app/design_tokens.dart';

/// A tappable tool row (or the prominent primary action card).
/// Material supplies keyboard activation and button semantics; text wraps
/// freely so narrow windows and large type stay readable.
class HomeToolTile extends StatelessWidget {
  const HomeToolTile({
    super.key,
    required this.title,
    required this.description,
    required this.icon,
    required this.accent,
    this.onPressed,
    this.prominent = false,
    this.vertical = false,
  });

  final String title, description;
  final IconData icon;
  final Color accent;
  final VoidCallback? onPressed;
  final bool prominent;

  /// Retained for callers; rows always lay out horizontally now.
  final bool vertical;

  @override
  Widget build(BuildContext context) =>
      prominent ? _prominent(context) : _row(context);

  ButtonStyle _style(
    BuildContext context, {
    required Color background,
    required Color foreground,
    required EdgeInsets padding,
    required double radius,
  }) {
    final colors = Theme.of(context).colorScheme;
    return ButtonStyle(
      alignment: Alignment.centerLeft,
      padding: WidgetStatePropertyAll(padding),
      backgroundColor: WidgetStatePropertyAll(background),
      foregroundColor: WidgetStatePropertyAll(foreground),
      overlayColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.pressed) ||
                states.contains(WidgetState.hovered) ||
                states.contains(WidgetState.focused)
            ? foreground.withValues(alpha: .07)
            : null,
      ),
      side: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.focused)
            ? BorderSide(color: colors.onSurface, width: 2)
            : BorderSide.none,
      ),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
      ),
    );
  }

  Widget _row(BuildContext context) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    final enabled = onPressed != null;
    return OutlinedButton(
      onPressed: onPressed,
      style: _style(
        context,
        background: Colors.transparent,
        foreground: colors.onSurface,
        padding: const EdgeInsets.symmetric(
          horizontal: LabSpace.md,
          vertical: 10,
        ),
        radius: 0,
      ),
      child: Opacity(
        opacity: enabled ? 1 : .45,
        child: Row(
          children: [
            ExcludeSemantics(
              child: Container(
                width: 34,
                height: 34,
                // A soft tint of the tool's colour makes each tool easy to
                // find again; text stays ink.
                decoration: BoxDecoration(
                  color: accent.withValues(
                    alpha: theme.brightness == Brightness.dark ? .16 : .09,
                  ),
                  border: Border.all(color: accent.withValues(alpha: .28)),
                  borderRadius: BorderRadius.circular(LabRadius.control),
                ),
                child: Icon(icon, size: 18, color: accent),
              ),
            ),
            const SizedBox(width: LabSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleMedium!.copyWith(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(description, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            const SizedBox(width: LabSpace.sm),
            ExcludeSemantics(
              child: Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _prominent(BuildContext context) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    final enabled = onPressed != null;
    // Monochrome call to action: ink on paper (inverted in dark mode).
    final fg = enabled ? colors.surface : colors.onSurface;
    return OutlinedButton(
      onPressed: onPressed,
      style: _style(
        context,
        background: enabled ? colors.onSurface : colors.surfaceContainerHigh,
        foreground: fg,
        padding: const EdgeInsets.fromLTRB(18, 16, 16, 16),
        radius: LabRadius.panel,
      ),
      child: Opacity(
        opacity: enabled ? 1 : .5,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleLarge!.copyWith(
                      color: fg,
                      fontSize: 17,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    description,
                    style: theme.textTheme.bodyMedium!.copyWith(
                      color: fg.withValues(alpha: .75),
                      fontSize: 13.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: LabSpace.md),
            ExcludeSemantics(
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: fg.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(LabRadius.control),
                ),
                child: Icon(icon, color: fg, size: 20),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
