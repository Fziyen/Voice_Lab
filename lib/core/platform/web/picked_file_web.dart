import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:voice_io/io.dart';

import '../../security/random_name.dart';

Future<Directory> _copies() async =>
    Directory('${(await getTemporaryDirectory()).path}/picked');

Future<String?> pickedFilePath(PlatformFile file) async {
  final dir = Directory('${(await _copies()).path}/${randomHex(8)}');
  await dir.create(recursive: true);
  final name = file.name.replaceAll('/', '_');
  final copy = File('${dir.path}/${name.isEmpty ? 'file' : name}');
  await copy.writeAsBytes(await file.readAsBytes());
  return copy.path;
}

/// Deletes the copies made so far.
Future<void> releasePickedCopies() async {
  final dir = await _copies();
  if (await dir.exists()) await dir.delete(recursive: true);
}
