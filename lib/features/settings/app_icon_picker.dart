import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../app/design_tokens.dart';
import '../../app/lab_select.dart';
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
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // A dropdown like the other settings: the chosen icon is shown in
        // the field; open it to pick another.
        LabSelect<AppIcon>(
          label: 'App icon',
          semanticLabel: 'App icon',
          value: selected ?? AppIcon.standard,
          options: [for (final icon in AppIcon.values) (icon, icon.label)],
          onChanged: busy ? null : _choose,
          leadingBuilder: (icon) => ClipRRect(
            borderRadius: BorderRadius.circular(7),
            child: DecoratedBox(
              // A hairline so the light icon shows on a white field.
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(7),
                border: Border.all(color: colors.outlineVariant),
              ),
              child: Image.asset(icon.preview, width: 30, height: 30),
            ),
          ),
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
