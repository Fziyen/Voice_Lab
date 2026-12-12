import 'package:material_ui/material_ui.dart';
import '../../core/models/voice_preferences.dart';

/// Optional interests affect shortcuts only; never the acoustic estimator.
class PersonalGoalsScreen extends StatefulWidget {
  const PersonalGoalsScreen({
    super.key,
    required this.initial,
    required this.onSave,
  });
  final List<PracticeGoal> initial;
  final Future<void> Function(List<PracticeGoal>) onSave;
  @override
  State<PersonalGoalsScreen> createState() => _PersonalGoalsScreenState();
}

class _PersonalGoalsScreenState extends State<PersonalGoalsScreen> {
  late final selected = widget.initial.toSet();
  bool busy = false;
  String? error;
  Future<void> save() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.onSave(selected.toList());
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Could not save your goals. Please retry.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Personal practice goals')),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Choose what interests you. Select any combination or just explore. No identity or numerical target is required.',
              ),
              const SizedBox(height: 16),
              for (final goal in PracticeGoal.values)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(goal.label),
                  value: selected.contains(goal),
                  onChanged: busy
                      ? null
                      : (v) => setState(() {
                          v! ? selected.add(goal) : selected.remove(goal);
                        }),
                ),
              OutlinedButton(
                onPressed: busy ? null : () => setState(selected.clear),
                child: const Text('Just explore'),
              ),
              const SizedBox(height: 16),
              const Text(
                'These goals personalise shortcuts. They do not change measurements or set a pitch target. You can edit your own pitch range separately in Settings.',
              ),
              if (error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: busy ? null : save,
                child: Text(busy ? 'Saving…' : 'Save goals'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
