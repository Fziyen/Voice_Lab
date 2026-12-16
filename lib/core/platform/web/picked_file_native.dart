import 'package:file_picker/file_picker.dart';

Future<String?> pickedFilePath(PlatformFile file) async => file.path;

/// Nothing to release: the picker's own files are used.
Future<void> releasePickedCopies() async {}
