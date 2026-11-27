import 'package:flutter/material.dart';
import 'analysis_widgets.dart';
import 'design_tokens.dart';

class WorkspacePage extends StatelessWidget {
  const WorkspacePage({
    super.key,
    required this.title,
    this.description,
    required this.children,
    this.action,
  });
  final String title;
  final String? description;
  final List<Widget> children;
  final Widget? action;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    key: PageStorageKey(title),
    padding: LabSpace.page,
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 880),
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
