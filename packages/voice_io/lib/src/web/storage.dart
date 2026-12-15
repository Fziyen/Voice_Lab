import 'file_system.dart';

export 'file_system.dart' show FileStorageInUse;

/// Loads the files kept in the browser's storage. Call it once, before the
/// app reads or writes any file. Throws [FileStorageInUse] when another tab
/// has them open.
Future<void> openFileStorage() => WebFileSystem.instance.open();

/// Writes every change so far to the browser's storage.
Future<void> flushFileStorage() => WebFileSystem.instance.flush();
