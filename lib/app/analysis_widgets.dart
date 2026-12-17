import 'package:material_ui/material_ui.dart';
import 'design_tokens.dart';

class LabCard extends StatelessWidget {
  const LabCard({super.key, required this.child, this.padding = LabSpace.lg});
  final Widget child;
  final double padding;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(padding: EdgeInsets.all(padding), child: child),
  );
}

class ErrorState extends StatelessWidget {
  const ErrorState({super.key, required this.message});
  final String message;
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    container: true,
    child: LabCard(
      child: InfoNote(
        text: message,
        icon: Icons.error_outline_rounded,
        color: Theme.of(context).colorScheme.error,
      ),
    ),
  );
}

class PanelHeading extends StatelessWidget {
  const PanelHeading({
    super.key,
    required this.title,
    required this.icon,
    this.accent,
    this.trailing,
  });

  final String title;
  final IconData icon;
  final Color? accent;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      ExcludeSemantics(
        child: Icon(
          icon,
          size: 17,
          color: accent ?? Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Semantics(
          header: true,
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
      ),
      ?trailing,
    ],
  );
}

class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.label, this.icon, this.color});
  final String label;
  final IconData? icon;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tone = color ?? colors.onSurfaceVariant;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color == null
            ? colors.surfaceContainer
            : tone.withValues(alpha: .08),
        border: Border.all(
          color: color == null
              ? colors.outlineVariant
              : tone.withValues(alpha: .35),
        ),
        borderRadius: BorderRadius.circular(LabRadius.control),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 14, color: tone),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(
                label,
                style: Theme.of(context).textTheme.labelSmall!.copyWith(
                  color: tone,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class InfoNote extends StatelessWidget {
  const InfoNote({
    super.key,
    required this.text,
    this.icon = Icons.info_outline_rounded,
    this.color,
  });
  final String text;
  final IconData icon;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final tone = color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 17, color: tone),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodySmall!.copyWith(color: tone),
          ),
        ),
      ],
    );
  }
}

/// Small muted label above a group of content.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 2, bottom: LabSpace.sm),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              text.toUpperCase(),
              semanticsLabel: text,
              style: Theme.of(context).textTheme.labelSmall!.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                letterSpacing: .6,
              ),
            ),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// Text actions that line up with the text above them: no indent from the
/// button's own padding (the tap target stays full size).
ButtonStyle inlineActionStyle() =>
    TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 2));

/// A start-aligned text action under a block of content, such as "Review
/// pitch" at the end of a card.
class InlineAction extends StatelessWidget {
  const InlineAction({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  });
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: icon == null
        ? TextButton(
            style: inlineActionStyle(),
            onPressed: onPressed,
            child: Text(label),
          )
        : TextButton.icon(
            style: inlineActionStyle(),
            onPressed: onPressed,
            icon: Icon(icon, size: 18),
            label: Text(label),
          ),
  );
}

/// Opens a short sheet explaining what a measurement means and its limits,
/// so caveats are available without cluttering every screen.
class AboutButton extends StatelessWidget {
  const AboutButton({
    super.key,
    required this.title,
    required this.paragraphs,
    this.label = 'About these numbers',
    this.iconOnly = false,
  });
  final String title, label;
  final List<String> paragraphs;

  /// Just the info icon, with [label] as its tooltip, where space is short.
  final bool iconOnly;

  void open(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: LabSpace.md),
            for (final p in paragraphs) ...[
              Text(p, style: Theme.of(context).textTheme.bodyMedium),
              const SizedBox(height: LabSpace.md),
            ],
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => iconOnly
      ? IconButton(
          tooltip: label,
          onPressed: () => open(context),
          icon: const Icon(Icons.info_outline_rounded, size: 20),
        )
      : TextButton.icon(
          style: inlineActionStyle(),
          onPressed: () => open(context),
          icon: const Icon(Icons.info_outline_rounded, size: 16),
          label: Text(label),
        );
}

/// Destructive confirmation (delete, discard): red fill.
ButtonStyle destructiveButtonStyle(BuildContext context) {
  final colors = Theme.of(context).colorScheme;
  return FilledButton.styleFrom(
    backgroundColor: colors.error,
    foregroundColor: colors.onError,
  );
}

/// Outlined destructive action (opens a confirmation).
ButtonStyle destructiveOutlinedStyle(BuildContext context) {
  final colors = Theme.of(context).colorScheme;
  return OutlinedButton.styleFrom(
    foregroundColor: colors.error,
    side: BorderSide(color: colors.error.withValues(alpha: .5)),
  );
}
