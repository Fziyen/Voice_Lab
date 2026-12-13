import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/analysis_widgets.dart';
import '../../app/design_tokens.dart';
import '../../core/storage/input_boost_store.dart';

/// The switch for a quiet microphone's boost. Shown only once Live has
/// offered one, so nobody else ever sees it.
class MicrophoneBoostSection extends StatefulWidget {
  const MicrophoneBoostSection({super.key, required this.store});
  final InputBoostStore store;

  @override
  State<MicrophoneBoostSection> createState() => _MicrophoneBoostSectionState();
}

class _MicrophoneBoostSectionState extends State<MicrophoneBoostSection> {
  InputBoost? boost;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final loaded = await widget.store.load();
      if (mounted) setState(() => boost = loaded);
    } catch (_) {
      // Unreadable: leave the section hidden.
    }
  }

  Future<void> _set(bool enabled) async {
    final current = boost;
    if (current == null) return;
    final next = current.copyWith(enabled: enabled);
    setState(() => boost = next);
    try {
      await widget.store.save(next);
    } catch (_) {
      if (mounted) setState(() => boost = current);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = boost;
    if (b == null || !b.offered || b.boostDb <= 0) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: LabSpace.xl),
        const SectionLabel('Microphone'),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.all(LabSpace.lg),
            child: SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text('Boost quiet microphone (+${b.boostDb.round()} dB)'),
              subtitle: const Text(
                'For a phone microphone that picks you up too quietly to '
                'hear your voice. Turn it off if Live says to reduce the '
                'input level. Applies the next time the microphone starts.',
              ),
              value: b.enabled,
              onChanged: (v) => unawaited(_set(v)),
            ),
          ),
        ),
      ],
    );
  }
}
