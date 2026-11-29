import 'dart:io';
import 'package:file_picker/file_picker.dart';

/// A WAV file the user chose to import.
class PickedWav {
  const PickedWav(this.path, this.name);
  final String path, name;

  /// The session name: the file name without its extension.
  String get sessionName {
    final base = name.replaceAll(RegExp(r'\.wave?$', caseSensitive: false), '');
    final trimmed = base.trim();
    if (trimmed.isEmpty) return 'Imported recording';
    return trimmed.length > 80 ? trimmed.substring(0, 80) : trimmed;
  }
}

typedef WavPicker = Future<PickedWav?> Function();

/// Opens the system file picker for one WAV file.
Future<PickedWav?> pickWavFile() async {
  final file = await FilePicker.pickFile(
    dialogTitle: 'Choose a WAV file',
    type: FileType.custom,
    allowedExtensions: const ['wav', 'wave'],
  );
  final path = file?.path;
  if (file == null || path == null) return null;
  return PickedWav(path, file.name);
}

/// On phones the picker hands over a copy in the app's cache; remove it once
/// the import (which stores its own encrypted copy) is done.
Future<void> releasePickedFiles() async {
  if (!Platform.isAndroid && !Platform.isIOS) return;
  try {
    await FilePicker.clearTemporaryFiles();
  } catch (_) {
    // Nothing to clear.
  }
}
