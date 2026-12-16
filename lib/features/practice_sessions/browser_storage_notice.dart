import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// In a browser, says once, before the first practice session is saved, that
/// recordings stay in this browser and are never uploaded. True when saving
/// may go ahead: always on other platforms, and on the web once the notice
/// has been accepted. Cancelling saves nothing and shows the notice again
/// next time.
Future<bool> confirmBrowserStorage(
  BuildContext context, {
  @visibleForTesting bool? web,
  @visibleForTesting Future<bool> Function()? seen,
  @visibleForTesting Future<void> Function()? markSeen,
}) async {
  if (!(web ?? kIsWeb)) return true;
  if (await (seen ?? _seen)()) return true;
  if (!context.mounted) return false;
  final accepted =
      await showDialog<bool>(
        context: context,
        builder: (context) => const BrowserStorageNotice(),
      ) ??
      false;
  if (accepted) await (markSeen ?? _markSeen)();
  return accepted;
}

const _key = 'voice_lab.browser_storage_notice.v1';

Future<bool> _seen() async {
  try {
    return await SharedPreferencesAsync().getBool(_key) ?? false;
  } catch (_) {
    return false;
  }
}

Future<void> _markSeen() async {
  try {
    await SharedPreferencesAsync().setBool(_key, true);
  } catch (_) {
    // At worst the notice shows again before the next save.
  }
}

class BrowserStorageNotice extends StatelessWidget {
  const BrowserStorageNotice({super.key});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      constraints: const BoxConstraints(minWidth: 280, maxWidth: 460),
      icon: const Icon(Icons.lock_outline),
      title: const Text('Your recordings stay in this browser'),
      content: const SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Point(
              icon: Icons.cloud_off_outlined,
              text:
                  'Voice Lab saves your practice sessions only in this browser, on this device. They are never uploaded to a server or sent anywhere.',
            ),
            _Point(
              icon: Icons.delete_outline,
              text:
                  'Clearing this site\'s data in your browser deletes them, and so does closing a private window. Safari can also clear them if you don\'t open Voice Lab for a while.',
            ),
            _Point(
              icon: Icons.download_outlined,
              text:
                  'To keep a copy or move them to another device, use Settings › Back up & restore.',
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Save in this browser'),
        ),
      ],
    );
  }
}

class _Point extends StatelessWidget {
  const _Point({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 12),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}
