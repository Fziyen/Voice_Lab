import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:voice_io/io.dart';

import '../../features/practice_sessions/audio_picker.dart';

/// Audio files shared or opened into Voice Lab from other apps (Share →
/// Voice Lab on iPhone and Android).
///
/// The platform keeps each file, as a copy the app owns, until [take]
/// collects it, so nothing is lost while the app starts, waits for
/// onboarding or is busy. [arrived] fires when more files are waiting.
///
/// Copies live in `Documents/Inbox` (made by iOS) or `<cache>/incoming`
/// (made by the app); [release] deletes one after its import and [sweep]
/// deletes any an earlier run left behind.
class IncomingFiles {
  IncomingFiles({
    MethodChannel channel = const MethodChannel('voice_lab/incoming'),
    Future<List<Directory>> Function()? folders,
  }) : _channel = channel,
       _folders = folders ?? _platformFolders;

  final MethodChannel _channel;
  final Future<List<Directory>> Function() _folders;
  final _arrived = StreamController<void>.broadcast();

  /// The phone or tablet the app runs on, not the platform the UI imitates.
  static bool get supported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  static Future<List<Directory>> _platformFolders() async => [
    Directory('${(await getTemporaryDirectory()).path}/incoming'),
    if (Platform.isIOS)
      Directory('${(await getApplicationDocumentsDirectory()).path}/Inbox'),
  ];

  /// The copy folders; none when they can't be found, so nothing is touched.
  Future<List<Directory>> _copyFolders() async {
    try {
      return await _folders();
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    } on FileSystemException {
      return const [];
    }
  }

  /// Fires when the platform has new files for [take].
  Stream<void> get arrived => _arrived.stream;

  /// Starts hearing about files that arrive while the app runs.
  void listen() => _channel.setMethodCallHandler((call) async {
    if (call.method == 'incoming' && !_arrived.isClosed) _arrived.add(null);
  });

  /// The files that arrived since the last call, oldest first.
  Future<List<PickedAudio>> take() async {
    List<Object?>? list;
    try {
      list = await _channel.invokeListMethod<Object?>('take');
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
    return [
      for (final item in list ?? const [])
        if (item case {'path': final String path} when path.isNotEmpty)
          PickedAudio(path, switch (item['name']) {
            final String name when name.isNotEmpty => name,
            _ => path.split('/').last,
          }, temporary: true),
    ];
  }

  void close() {
    _channel.setMethodCallHandler(null);
    unawaited(_arrived.close());
  }

  /// Deletes a shared copy once its import is over, and the folder made for
  /// it when that's now empty. Only touches the copy folders.
  Future<void> release(PickedAudio file) async {
    if (!file.temporary) return;
    final folders = await _copyFolders();
    try {
      final copy = File(file.path);
      final parent = copy.parent;
      if (!folders.any((f) => _inside(parent.path, f.path))) return;
      if (await copy.exists()) await copy.delete();
      if (!folders.any((f) => f.path == parent.path) &&
          await parent.exists() &&
          await parent.list().isEmpty) {
        await parent.delete();
      }
    } on FileSystemException {
      // Swept at the next launch.
    }
  }

  /// Deletes copies an earlier run left behind (the app closed during an
  /// import), except [keep] and anything from the last hour, which may still
  /// be on its way in.
  Future<void> sweep({Iterable<String> keep = const []}) async {
    final kept = keep.toSet();
    final cutoff = DateTime.now().subtract(const Duration(hours: 1));
    final folders = await _copyFolders();
    try {
      for (final folder in folders) {
        if (!await folder.exists()) continue;
        await for (final e in folder.list(
          recursive: true,
          followLinks: false,
        )) {
          if (e is File &&
              !kept.contains(e.path) &&
              (await e.lastModified()).isBefore(cutoff)) {
            await e.delete();
          }
        }
        // Then the emptied per-file folders, deepest first.
        final dirs = await folder
            .list(recursive: true, followLinks: false)
            .where((e) => e is Directory)
            .toList();
        dirs.sort((a, b) => b.path.length.compareTo(a.path.length));
        for (final d in dirs.cast<Directory>()) {
          if ((await d.stat()).modified.isBefore(cutoff) &&
              await d.list().isEmpty) {
            await d.delete();
          }
        }
      }
    } on FileSystemException {
      // Tried again at the next launch.
    }
  }

  static bool _inside(String path, String folder) =>
      path == folder || path.startsWith('$folder/');
}
