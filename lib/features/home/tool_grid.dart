import 'package:flutter/material.dart';
import '../../app/design_tokens.dart';
import 'home_tool_tile.dart';

/// Tools as a grouped list on a single surface, with hairline dividers.
/// Wide layouts (and normal text sizes) split the list into two groups.
class ToolGrid extends StatelessWidget {
  const ToolGrid({super.key, required this.tiles});
  final List<(String, String, IconData, Color, VoidCallback?)> tiles;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final columns = constraints.maxWidth >= 720 && scale <= 1.3 ? 2 : 1;
      Widget group(
        Iterable<(String, String, IconData, Color, VoidCallback?)> items,
      ) {
        final list = items.toList();
        return Card(
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < list.length; i++) ...[
                  if (i > 0) const Divider(),
                  HomeToolTile(
                    title: list[i].$1,
                    description: list[i].$2,
                    icon: list[i].$3,
                    accent: list[i].$4,
                    onPressed: list[i].$5,
                  ),
                ],
              ],
            ),
          ),
        );
      }

      if (columns == 1) return group(tiles);
      final half = (tiles.length + 1) ~/ 2;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: group(tiles.take(half))),
          const SizedBox(width: LabSpace.lg),
          Expanded(child: group(tiles.skip(half))),
        ],
      );
    },
  );
}
