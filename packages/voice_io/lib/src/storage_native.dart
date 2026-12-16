/// Only browsers can have the app's files open twice (in two tabs).
class FileStorageInUse implements Exception {
  const FileStorageInUse();
}

/// Native platforms use the device's file system directly: nothing to open.
Future<void> openFileStorage() async {}

/// Native file writes need no extra step to reach storage.
Future<void> flushFileStorage() async {}
