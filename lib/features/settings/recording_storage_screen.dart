import 'package:flutter/material.dart';
import '../../app/analysis_widgets.dart';
import '../practice_sessions/session_repository.dart';
import '../practice_sessions/session_graphs.dart' show sessionTime;

/// Does not request capture, touch reference samples or reset preferences.
class RecordingStorageScreen extends StatefulWidget {
  const RecordingStorageScreen({super.key, this.repository});
  final SessionRepository? repository;
  @override
  State<RecordingStorageScreen> createState() => _RecordingStorageScreenState();
}

class _RecordingStorageScreenState extends State<RecordingStorageScreen> {
  SessionRepository? repo;
  List<SessionEntry>? entries;
  String? error;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      repo ??= widget.repository ?? await SessionRepository.local();
      final items = await repo!.list();
      if (mounted) {
        setState(() {
          entries = items;
          error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Could not read local practice storage. Please retry.',
        );
      }
    }
  }

  Future<void> remove([SessionEntry? entry]) async {
    final all = entry == null;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          all ? 'Delete all practice recordings?' : 'Delete this session?',
        ),
        content: Text(
          all
              ? 'This deletes all saved practice sessions, temporary drafts and their analysis. It cannot be undone. Reference samples and preferences are kept.'
              : 'This deletes the recording and its analysis. It cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: destructiveButtonStyle(context),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => busy = true);
    try {
      for (final e in all ? entries! : [entry]) {
        await repo!.delete(e.id, saved: e.saved);
      }
      await load();
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'Some recordings could not be deleted. Retry after closing any audio player.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Practice recordings & storage')),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Saved sessions and recoverable drafts are stored encrypted in this app’s local storage. The key stays in your device’s secure key store and is never backed up, so a device backup can only hold unreadable copies. Deletion removes app-managed files, not secure erasure.',
              ),
              const SizedBox(height: 16),
              if (error != null) ...[
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: busy ? null : load,
                  child: const Text('Retry'),
                ),
              ],
              if (entries == null && error == null)
                const Center(child: CircularProgressIndicator()),
              if (entries != null) ...[
                Text('${entries!.length} local practice session(s)'),
                if (entries!.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Text('No practice recordings to manage.'),
                  ),
                for (final e in entries!)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            e.session?.name ?? 'Unavailable recording',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text(
                            e.session == null
                                ? e.problem!
                                : '${e.saved ? 'Saved' : 'Recoverable draft'} • ${sessionTime(e.session!.durationUs)}',
                          ),
                          TextButton.icon(
                            onPressed: busy ? null : () => remove(e),
                            icon: const Icon(Icons.delete_outline),
                            label: const Text('Delete session'),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (entries!.isNotEmpty)
                  OutlinedButton(
                    style: destructiveOutlinedStyle(context),
                    onPressed: busy ? null : remove,
                    child: const Text('Delete all local practice data'),
                  ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}
