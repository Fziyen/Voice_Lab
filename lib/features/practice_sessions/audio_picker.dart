import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:voice_decode/voice_decode.dart';

/// An audio file chosen to import.
class PickedAudio {
  const PickedAudio(this.path, this.name, {this.temporary = false});
  final String path, name;

  /// A copy made for the import (shared from another app), deleted after.
  final bool temporary;

  /// The session name: the file name without its extension.
  String get sessionName {
    final base = name.replaceAll(
      RegExp(
        r'\.(wave?|m4a|mp4|aac|adts|mp3|caf|aiff?|flac|3gpp?|amr|ogg|opus)$',
        caseSensitive: false,
      ),
      '',
    );
    final trimmed = base.trim();
    if (trimmed.isEmpty) return 'Imported recording';
    return trimmed.length > 80 ? trimmed.substring(0, 80) : trimmed;
  }
}

typedef AudioPicker = Future<PickedAudio?> Function();

/// File types offered in the picker. The import checks the content, not the
/// name, so these only filter what the picker shows.
const pickerExtensions = ['wav', 'wave', 'm4a', 'aac', 'mp3'];

Future<PickedAudio?> pickAudioFile() async {
  final decoder = AudioDecoder.available;
  final file = await FilePicker.pickFile(
    dialogTitle: decoder ? 'Choose a recording' : 'Choose a WAV file',
    // Android maps extensions to file types unreliably (some M4A files would
    // be hidden), so it shows every audio file.
    type: Platform.isAndroid ? FileType.audio : FileType.custom,
    allowedExtensions: Platform.isAndroid
        ? null
        : decoder
        ? pickerExtensions
        : const ['wav', 'wave'],
  );
  final path = file?.path;
  if (file == null || path == null) return null;
  return PickedAudio(path, file.name);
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
