import 'file_system.dart';

/// Loads the files kept in the browser's storage. Call it once, before the
/// app reads or writes any file.
Future<void> openFileStorage() => WebFileSystem.instance.open();

/// Writes every change so far to the browser's storage.
Future<void> flushFileStorage() => WebFileSystem.instance.flush();
