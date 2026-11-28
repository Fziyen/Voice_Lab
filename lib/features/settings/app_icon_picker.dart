import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../app/design_tokens.dart';
import '../../core/platform/app_icon_service.dart';

/// Three tappable icon previews; the selected one has a ring.
class AppIconPicker extends StatefulWidget {
  const AppIconPicker({super.key, this.service});

  /// Defaults to the platform channel.
  final AppIconService? service;
  @override
  State<AppIconPicker> createState() => _AppIconPickerState();
}

class _AppIconPickerState extends State<AppIconPicker> {
  late final AppIconService service =
      widget.service ?? PlatformAppIconService();
  // Shown as the default until the system reports the actual icon.
  AppIcon? selected = AppIcon.standard;
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    if (service.supported) unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final icon = await service.current();
      if (mounted) setState(() => selected = icon);
    } catch (_) {
      if (mounted) setState(() => selected = AppIcon.standard);
    }
  }

  Future<void> _choose(AppIcon icon) async {
    if (busy || icon == selected) return;
    final previous = selected;
    setState(() {
      busy = true;
      selected = icon;
      error = null;
    });
    try {
      await service.set(icon);
    } catch (_) {
      if (mounted) {
        setState(() {
          selected = previous;
          error = 'Could not change the app icon. Please try again.';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (!service.supported) {
      return Text(
        'The app icon can be changed on iPhone, iPad and Android.',
        style: theme.textTheme.bodySmall,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('App icon', style: theme.textTheme.titleSmall),
        const SizedBox(height: LabSpace.sm),
        Wrap(
          spacing: LabSpace.lg,
          runSpacing: LabSpace.sm,
          children: [
            for (final icon in AppIcon.values)
              Semantics(
                button: true,
                selected: icon == selected,
                label: '${icon.label} app icon',
                excludeSemantics: true,
                child: InkWell(
                  onTap: busy ? null : () => _choose(icon),
                  borderRadius: BorderRadius.circular(LabRadius.panel),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Column(
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: icon == selected
                                  ? colors.primary
                                  : Colors.transparent,
                              width: 2.5,
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: DecoratedBox(
                              // A hairline so the light icon shows on a
                              // white card.
                              position: DecorationPosition.foreground,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: colors.outlineVariant,
                                ),
                              ),
                              child: Image.asset(
                                icon.preview,
                                width: 56,
                                height: 56,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          icon.label,
                          style: theme.textTheme.labelMedium!.copyWith(
                            color: icon == selected
                                ? colors.onSurface
                                : colors.onSurfaceVariant,
                            fontWeight: icon == selected
                                ? FontWeight.w600
                                : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: LabSpace.xs),
        Text(
          defaultTargetPlatform == TargetPlatform.android
              ? 'Your home screen can take a moment to update, and the app may close once.'
              : 'iOS confirms the change with a short message.',
          style: theme.textTheme.bodySmall,
        ),
        if (error != null) ...[
          const SizedBox(height: LabSpace.xs),
          Text(error!, style: TextStyle(color: colors.error)),
        ],
      ],
    );
  }
}
