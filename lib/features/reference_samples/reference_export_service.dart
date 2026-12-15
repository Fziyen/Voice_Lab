import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

abstract interface class ReferenceExportService {
  Future<bool> saveZip(String suggestedName, Uint8List bytes);
}

/// The picker writes the bytes, including SAF/iOS document destinations. Do
/// not reinterpret returned content:// URIs as paths or write a second copy.
class PickerReferenceExport implements ReferenceExportService {
  @override
  Future<bool> saveZip(String suggestedName, Uint8List bytes) async {
    final saved = await FilePicker.saveFile(
      fileName: suggestedName,
      bytes: bytes,
      mimeType: 'application/zip',
      dialogTitle: 'Export private reference copy',
    );
    // Browsers download the file and report no location.
    return saved != null || kIsWeb;
  }
}
