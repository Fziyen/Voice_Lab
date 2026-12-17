import 'package:material_ui/material_ui.dart';
import 'analysis_widgets.dart';
import 'design_tokens.dart';

class WorkspacePage extends StatelessWidget {
  const WorkspacePage({
    super.key,
    required this.title,
    this.description,
    required this.children,
    this.action,
    this.wideMaxWidth,
  });
  final String title;
  final String? description;
  final List<Widget> children;
  final Widget? action;

  /// How wide the page may grow when there is room for two columns
  /// ([isWide]); 880 otherwise.
  final double? wideMaxWidth;

  /// Room for two columns of cards at a comfortable text size.
  static bool isWide(BuildContext context, double width) =>
      width >= 960 && MediaQuery.textScalerOf(context).scale(1) <= 1.3;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    key: PageStorageKey(title),
    padding: LabSpace.page,
    child: Center(
      child: LayoutBuilder(
        builder: (context, box) => ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: wideMaxWidth != null && isWide(context, box.maxWidth)
                ? wideMaxWidth!
                : 880,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                    ),
                  ),
                  ?action,
                ],
              ),
              if (description != null) ...[
                const SizedBox(height: LabSpace.xs),
                Text(
                  description!,
                  style: Theme.of(context).textTheme.bodyMedium!.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: LabSpace.xl),
              ...children,
            ],
          ),
        ),
      ),
    ),
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    required this.description,
    this.icon = Icons.history_rounded,
    this.action,
  });
  final String title, description;
  final IconData icon;
  final Widget? action;
  @override
  Widget build(BuildContext context) => LabCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          icon,
          size: 32,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        const SizedBox(height: LabSpace.lg),
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: LabSpace.sm),
        Text(description),
        if (action != null) ...[const SizedBox(height: LabSpace.lg), action!],
      ],
    ),
  );
}

class FeatureCard extends StatelessWidget {
  const FeatureCard({
    super.key,
    required this.title,
    required this.description,
    required this.icon,
    this.onPressed,
    this.actionLabel,
    this.unavailable = false,
  });
  final String title, description;
  final IconData icon;
  final VoidCallback? onPressed;
  final String? actionLabel;
  final bool unavailable;
  @override
  Widget build(BuildContext context) => LabCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PanelHeading(
          title: title,
          icon: icon,
          accent: Theme.of(context).colorScheme.secondary,
        ),
        const SizedBox(height: LabSpace.md),
        Text(description),
        if (unavailable) ...[
          const SizedBox(height: LabSpace.md),
          const StatusPill(
            label: 'Not available yet',
            icon: Icons.lock_outline,
          ),
        ],
        if (actionLabel != null) ...[
          const SizedBox(height: LabSpace.lg),
          OutlinedButton(onPressed: onPressed, child: Text(actionLabel!)),
        ],
      ],
    ),
  );
}

/// Equal-width tiles in rows that fill the available width: as many columns
/// as fit at [minTileWidth], without leaving a lone tile on the last row
/// when an even split is possible. Tiles in a row share the tallest height.
class TileGrid extends StatelessWidget {
  const TileGrid({
    super.key,
    required this.children,
    this.minTileWidth = 140,
    this.spacing = LabSpace.sm + 2,
  });
  final List<Widget> children;
  final double minTileWidth, spacing;

  /// Columns for [count] tiles in [width]: the widest even split that fits.
  static int columnsFor(int count, double width, double minTile, double gap) {
    if (count <= 1) return 1;
    final fit = ((width + gap) / (minTile + gap)).floor().clamp(1, count);
    for (var c = fit; c > 1; c--) {
      if (count % c == 0) return c;
    }
    return fit;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final columns = columnsFor(
        children.length,
        constraints.maxWidth,
        minTileWidth * scale.clamp(1, 2),
        spacing,
      );
      final rows = <Widget>[];
      for (var start = 0; start < children.length; start += columns) {
        final row = children.skip(start).take(columns).toList();
        rows.add(
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < columns; i++) ...[
                  if (i > 0) SizedBox(width: spacing),
                  Expanded(
                    child: i < row.length ? row[i] : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) SizedBox(height: spacing),
            rows[i],
          ],
        ],
      );
    },
  );
}

class AdaptivePanels extends StatelessWidget {
  const AdaptivePanels({super.key, required this.first, required this.second});
  final Widget first, second;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth < 780 ||
          MediaQuery.textScalerOf(context).scale(1) > 1.5) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            first,
            const SizedBox(height: LabSpace.lg),
            second,
          ],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: first),
          const SizedBox(width: LabSpace.lg),
          Expanded(child: second),
        ],
      );
    },
  );
}
