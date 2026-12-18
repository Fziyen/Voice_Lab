import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:voice_io/io.dart';
import 'package:voice_vault/voice_vault.dart';

import '../../app/analysis_widgets.dart';
import '../../app/design_tokens.dart';
import '../../core/backup/backup_archive.dart';
import '../../core/platform/picked_file.dart';
import '../practice_sessions/practice_log.dart';
import '../practice_sessions/session_repository.dart';

/// Device access the backup screen needs; replaced in tests.
abstract interface class BackupService {
  /// Loads the recording key and says where recordings live.
  Future<(BackupPlaces, VaultKey)> open();
  Future<String?> practiceLog();
  Future<int> mergePracticeLog(String encoded);

  /// A fresh temporary path for the backup being built.
  Future<String> temporaryPath();

  /// Hands the finished backup to the user (save dialog or share sheet).
  /// True when it was saved or shared.
  Future<bool> deliver(String path, String fileName, Rect? origin);

  /// Lets the user choose a backup file; its path, or null.
  Future<String?> pick();

  Future<void> createBackup({
    required String out,
    required String passphrase,
    required BackupPlaces places,
    required VaultKey key,
    String? practiceLog,
    required void Function(double) onProgress,
    required void Function(BackupSummary) onDone,
  });

  Future<BackupSummary> restoreBackup({
    required String path,
    required String passphrase,
    required BackupPlaces places,
    required VaultKey key,
    required void Function(double) onProgress,
  });
}

class LocalBackupService implements BackupService {
  const LocalBackupService();

  @override
  Future<(BackupPlaces, VaultKey)> open() async {
    final repo = await SessionRepository.local();
    final support = await getApplicationSupportDirectory();
    return (
      BackupPlaces(
        sessions: repo.root.path,
        references: '${support.path}/voice_lab_reference_samples',
      ),
      repo.key,
    );
  }

  @override
  Future<String?> practiceLog() => PracticeLog().raw();

  @override
  Future<int> mergePracticeLog(String encoded) => PracticeLog().merge(encoded);

  @override
  Future<String> temporaryPath() async {
    final dir = await getTemporaryDirectory();
    return '${dir.path}/voice-lab-backup-${DateTime.now().microsecondsSinceEpoch}.$backupExtension';
  }

  @override
  Future<bool> deliver(String path, String fileName, Rect? origin) async {
    if (kIsWeb) {
      // Browsers download the file; there is no location to copy it to.
      await FilePicker.saveFile(
        fileName: fileName,
        bytes: await File(path).readAsBytes(),
        dialogTitle: 'Save backup',
      );
      return true;
    }
    if (Platform.isAndroid || Platform.isIOS) {
      // Large files can't go through the save dialog's memory buffer on
      // phones; the share sheet streams the file (Save to Files, Drive…).
      final result = await SharePlus.instance.share(
        ShareParams(
          files: [XFile(path, mimeType: 'application/octet-stream')],
          fileNameOverrides: [fileName],
          sharePositionOrigin: origin,
        ),
      );
      return result.status == ShareResultStatus.success;
    }
    final target = await FilePicker.saveFile(
      fileName: fileName,
      bytes: Uint8List(0),
      dialogTitle: 'Save backup',
    );
    if (target == null) return false;
    await File(path).copy(target.toFilePath());
    return true;
  }

  @override
  Future<String?> pick() async {
    final file = await FilePicker.pickFile(dialogTitle: 'Choose a backup');
    return file == null ? null : pickedFilePath(file);
  }

  @override
  Future<void> createBackup({
    required String out,
    required String passphrase,
    required BackupPlaces places,
    required VaultKey key,
    String? practiceLog,
    required void Function(double) onProgress,
    required void Function(BackupSummary) onDone,
  }) async => onDone(
    await createBackupFile(
      out: out,
      passphrase: passphrase,
      places: places,
      deviceKey: key,
      practiceLog: practiceLog,
      onProgress: onProgress,
    ),
  );

  @override
  Future<BackupSummary> restoreBackup({
    required String path,
    required String passphrase,
    required BackupPlaces places,
    required VaultKey key,
    required void Function(double) onProgress,
  }) => restoreBackupFile(
    path: path,
    passphrase: passphrase,
    places: places,
    deviceKey: key,
    onProgress: onProgress,
  );
}

/// The backup format's entry points, under names that don't clash with the
/// service methods.
const createBackupFile = createBackup;
const restoreBackupFile = restoreBackup;

String backupFileName(DateTime now) {
  String two(int v) => v.toString().padLeft(2, '0');
  final d = now.toLocal();
  return 'Voice Lab backup ${d.year}-${two(d.month)}-${two(d.day)}.$backupExtension';
}

/// Settings › Back up & restore.
class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key, this.service = const LocalBackupService()});
  final BackupService service;
  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  bool busy = false;
  final _backupButton = GlobalKey();

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  /// Runs [work] behind a progress dialog that can't be dismissed.
  Future<T> _withProgress<T>(
    String label,
    Future<T> Function(void Function(double)) work,
  ) async {
    final progress = ValueNotifier<double>(0);
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => PopScope(
          canPop: false,
          child: AlertDialog(
            title: Text(label),
            content: ValueListenableBuilder<double>(
              valueListenable: progress,
              builder: (context, value, _) => Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LinearProgressIndicator(value: value > 0 ? value : null),
                  const SizedBox(height: LabSpace.sm),
                  Text(
                    value > 0
                        ? '${(value * 100).round()}%'
                        : 'Preparing the encryption key…',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    try {
      return await work((v) => progress.value = v);
    } finally {
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
      progress.dispose();
    }
  }

  Rect? _origin(GlobalKey key) {
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    return box == null ? null : box.localToGlobal(Offset.zero) & box.size;
  }

  Future<void> backUp() async {
    if (busy) return;
    final passphrase = await showDialog<String>(
      context: context,
      builder: (_) => const _PassphraseDialog(create: true),
    );
    if (passphrase == null || !mounted) return;
    setState(() => busy = true);
    String? temp;
    try {
      final (places, key) = await widget.service.open();
      final log = await widget.service.practiceLog();
      temp = await widget.service.temporaryPath();
      BackupSummary? summary;
      await _withProgress(
        'Creating backup',
        (onProgress) => widget.service.createBackup(
          out: temp!,
          passphrase: passphrase,
          places: places,
          key: key,
          practiceLog: log,
          onProgress: onProgress,
          onDone: (s) => summary = s,
        ),
      );
      if (!mounted) return;
      final saved = await widget.service.deliver(
        temp,
        backupFileName(DateTime.now()),
        _origin(_backupButton),
      );
      final s = summary!;
      final what =
          '${s.sessions} ${s.sessions == 1 ? 'session' : 'sessions'}'
          '${s.references > 0 ? ' and ${s.references} reference ${s.references == 1 ? 'recording' : 'recordings'}' : ''}';
      _message(
        saved
            ? 'Backup saved: $what.${s.skippedDamaged > 0 ? ' ${s.skippedDamaged} damaged ${s.skippedDamaged == 1 ? 'session was' : 'sessions were'} left out.' : ''}'
            : 'Backup not saved.',
      );
    } catch (_) {
      _message(
        'Couldn’t create the backup. Check there’s enough free space, then try again. Your recordings are unchanged.',
      );
    } finally {
      if (temp != null) {
        try {
          final f = File(temp);
          if (f.existsSync()) f.deleteSync();
        } catch (_) {
          // The system clears temporary files too.
        }
      }
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> restore() async {
    if (busy) return;
    final path = await widget.service.pick();
    if (path == null || !mounted) return;
    final passphrase = await showDialog<String>(
      context: context,
      builder: (_) => const _PassphraseDialog(create: false),
    );
    if (passphrase == null || !mounted) return;
    setState(() => busy = true);
    try {
      final (places, key) = await widget.service.open();
      final s = await _withProgress(
        'Restoring',
        (onProgress) => widget.service.restoreBackup(
          path: path,
          passphrase: passphrase,
          places: places,
          key: key,
          onProgress: onProgress,
        ),
      );
      final days = s.practiceLog == null
          ? 0
          : await widget.service.mergePracticeLog(s.practiceLog!);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Backup restored'),
          content: Text(
            [
              'Restored ${s.sessions} ${s.sessions == 1 ? 'session' : 'sessions'}'
                  '${s.references > 0 ? ' and ${s.references} reference ${s.references == 1 ? 'recording' : 'recordings'}' : ''}.',
              if (s.skippedExisting > 0)
                '${s.skippedExisting} ${s.skippedExisting == 1 ? 'was' : 'were'} already on this device and left as ${s.skippedExisting == 1 ? 'it was' : 'they were'}.',
              if (s.skippedDamaged > 0)
                '${s.skippedDamaged} incomplete ${s.skippedDamaged == 1 ? 'item was' : 'items were'} skipped.',
              if (days > 0)
                'Added $days practice ${days == 1 ? 'day' : 'days'} to your streak history.',
              'Find your sessions in History.',
            ].join('\n\n'),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    } on BackupException catch (e) {
      _message(e.message);
    } catch (_) {
      _message(
        'Couldn’t restore this backup. Check there’s enough free space, then try again.',
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Back up & restore')),
      body: SafeArea(
        child: ListView(
          padding: LabSpace.page,
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'A backup is one file with all your saved sessions, reference recordings and practice days, encrypted with a passphrase you choose. Keep it somewhere safe, like a cloud drive or a computer.',
                    ),
                    const SizedBox(height: LabSpace.md),
                    const InfoNote(
                      text:
                          'Recordings on this device are encrypted with a key that never leaves it, so a new device or a reinstall can’t open them. A backup is how they move with you.',
                    ),
                    const SizedBox(height: LabSpace.xl),
                    LabCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          PanelHeading(
                            title: 'Back up',
                            icon: Icons.backup_outlined,
                            accent: theme.colorScheme.primary,
                          ),
                          const SizedBox(height: LabSpace.sm),
                          const Text(
                            'Unfinished drafts aren’t included. If you forget the passphrase, nobody can open the backup, so write it down.',
                          ),
                          const SizedBox(height: LabSpace.lg),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: FilledButton.icon(
                              key: _backupButton,
                              onPressed: busy ? null : backUp,
                              icon: const Icon(Icons.lock_outline_rounded),
                              label: const Text('Create backup'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: LabSpace.lg),
                    LabCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          PanelHeading(
                            title: 'Restore',
                            icon: Icons.restore_rounded,
                            accent: theme.colorScheme.secondary,
                          ),
                          const SizedBox(height: LabSpace.sm),
                          const Text(
                            'Adds the sessions and recordings from a backup that aren’t on this device yet. Nothing here is replaced or deleted.',
                          ),
                          const SizedBox(height: LabSpace.lg),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: OutlinedButton.icon(
                              onPressed: busy ? null : restore,
                              icon: const Icon(Icons.folder_open_rounded),
                              label: const Text('Restore from a backup'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks for a passphrase: twice, with a minimum length, when creating.
class _PassphraseDialog extends StatefulWidget {
  const _PassphraseDialog({required this.create});
  final bool create;
  @override
  State<_PassphraseDialog> createState() => _PassphraseDialogState();
}

class _PassphraseDialogState extends State<_PassphraseDialog> {
  final first = TextEditingController(), second = TextEditingController();
  bool hidden = true;
  String? error;

  @override
  void dispose() {
    first.dispose();
    second.dispose();
    super.dispose();
  }

  void submit() {
    final a = first.text, b = second.text;
    if (widget.create) {
      if (a.length < minPassphraseLength) {
        setState(() => error = 'Use at least $minPassphraseLength characters.');
        return;
      }
      if (a != b) {
        setState(() => error = 'The passphrases don’t match.');
        return;
      }
    } else if (a.isEmpty) {
      setState(() => error = 'Enter the backup’s passphrase.');
      return;
    }
    Navigator.pop(context, a);
  }

  @override
  Widget build(BuildContext context) {
    final toggle = IconButton(
      tooltip: hidden ? 'Show passphrase' : 'Hide passphrase',
      onPressed: () => setState(() => hidden = !hidden),
      icon: Icon(hidden ? Icons.visibility_outlined : Icons.visibility_off),
    );
    return AlertDialog(
      title: Text(widget.create ? 'Choose a passphrase' : 'Backup passphrase'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.create
                  ? 'A few words only you know work well, like “maple violet harbour seven”. Nobody can recover it if it’s lost.'
                  : 'The passphrase chosen when this backup was made.',
            ),
            const SizedBox(height: LabSpace.lg),
            TextField(
              controller: first,
              obscureText: hidden,
              autofocus: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: 'Passphrase',
                suffixIcon: toggle,
              ),
              onSubmitted: (_) => widget.create ? null : submit(),
            ),
            if (widget.create) ...[
              const SizedBox(height: LabSpace.md),
              TextField(
                controller: second,
                obscureText: hidden,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  labelText: 'Repeat passphrase',
                ),
                onSubmitted: (_) => submit(),
              ),
            ],
            if (error != null) ...[
              const SizedBox(height: LabSpace.sm),
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: submit,
          child: Text(widget.create ? 'Create backup' : 'Restore'),
        ),
      ],
    );
  }
}
