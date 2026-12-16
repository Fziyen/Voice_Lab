import 'dart:async';
import 'dart:js_interop';
import 'dart:math';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Another tab of the same site already has the files open.
class FileStorageInUse implements Exception {
  const FileStorageInUse();
  @override
  String toString() => 'Voice Lab is already open in another tab';
}

/// The browser's file system for Voice Lab: a tree of files and folders kept
/// in memory, so the synchronous dart:io calls the app makes work as they do
/// natively, and written through to IndexedDB so it survives reloads.
///
/// Contents are stored in fixed blocks, so appending to a long recording
/// writes only its last block. Everything under [memoryOnlyRoot] (temporary
/// files, such as decrypted audio for playback) stays in memory and never
/// reaches the browser's storage.
class WebFileSystem {
  WebFileSystem._({bool exclusive = true}) : _exclusive = exclusive;

  static final instance = WebFileSystem._();

  /// Another view of the same stored files, as a reloaded page would see
  /// them (for tests).
  factory WebFileSystem.reloaded() => WebFileSystem._(exclusive: false);

  static const memoryOnlyRoot = '/tmp';
  static const blockBytes = 64 * 1024;
  static const _database = 'voice_lab_files';
  static const _entries = 'entries', _blocks = 'blocks';

  final bool _exclusive;
  final _nodes = <String, Node>{'/': Node.directory(0)};
  var _nextId = 1;
  web.IDBDatabase? _db;
  Future<void>? _opening;

  // Changes not yet in IndexedDB.
  final _putEntries = <String>{};
  final _deleteEntries = <String>{};
  final _dirtyBlocks = <int, Set<int>>{};
  final _dropBlocksFrom = <int, int>{};
  Timer? _flushTimer;
  Future<void> _flushing = Future.value();

  /// Loads the stored files. Until it completes, the file system is empty and
  /// nothing is stored; call it once before the app touches any file.
  Future<void> open() => _opening ??= _open();

  Future<void> _open() async {
    // One tab at a time: each keeps the files in memory, so a second one
    // would overwrite the first one's changes. The lock lasts until the page
    // closes.
    final granted = Completer<bool>();
    if (!_exclusive) {
      granted.complete(true);
    } else {
      web.window.navigator.locks.request(
        _database,
        web.LockOptions(ifAvailable: true),
        ((web.Lock? lock) {
          granted.complete(lock != null);
          return lock == null ? null : Completer<JSAny?>().future.toJS;
        }).toJS,
      );
    }
    if (!await granted.future) {
      _opening = null;
      throw const FileStorageInUse();
    }
    final request = web.window.indexedDB.open(_database, 1);
    request.onupgradeneeded = ((web.Event _) {
      final db = request.result! as web.IDBDatabase;
      if (!db.objectStoreNames.contains(_entries)) {
        db.createObjectStore(_entries);
      }
      if (!db.objectStoreNames.contains(_blocks)) {
        db.createObjectStore(_blocks);
      }
    }).toJS;
    final db = (await _complete(request))! as web.IDBDatabase;
    final tx = db.transaction([_entries.toJS, _blocks.toJS].toJS, 'readonly');
    final entries = tx.objectStore(_entries), blocks = tx.objectStore(_blocks);
    final entryKeys = _complete(entries.getAllKeys());
    final entryValues = _complete(entries.getAll());
    final blockKeys = _complete(blocks.getAllKeys());
    final blockValues = _complete(blocks.getAll());
    final paths = ((await entryKeys)! as JSArray<JSString>).toDart;
    final metas = ((await entryValues)! as JSArray<JSObject>).toDart;
    final byId = <int, Node>{};
    for (var i = 0; i < paths.length; i++) {
      final meta = metas[i].dartify()! as Map<Object?, Object?>;
      final id = (meta['id']! as num).toInt();
      final node = meta['dir'] == true
          ? Node.directory(id)
          : Node.file(id, length: (meta['length']! as num).toInt());
      node.modified = DateTime.fromMillisecondsSinceEpoch(
        (meta['modified']! as num).toInt(),
      );
      _nodes[paths[i].toDart] = node;
      byId[id] = node;
      _nextId = max(_nextId, id + 1);
    }
    final keys = ((await blockKeys)! as JSArray<JSString>).toDart;
    final values = ((await blockValues)! as JSArray<JSUint8Array>).toDart;
    for (var i = 0; i < keys.length; i++) {
      final key = keys[i].toDart, slash = key.indexOf('/');
      final node = byId[int.parse(key.substring(0, slash))];
      if (node == null || node.isDirectory) continue;
      final start = int.parse(key.substring(slash + 1)) * blockBytes;
      if (start >= node.length) continue;
      final bytes = values[i].toDart;
      node.place(start, bytes, min(bytes.length, node.length - start));
    }
    _db = db;
    // Write what the app did before the stored files arrived (normally
    // nothing), and flush when the page is hidden or closed.
    for (final path in _nodes.keys) {
      if (path != '/' && _persisted(path)) _putEntries.add(path);
    }
    _scheduleFlush();
    web.document.addEventListener(
      'visibilitychange',
      ((web.Event _) {
        if (web.document.visibilityState == 'hidden') unawaited(flush());
      }).toJS,
    );
    web.window.addEventListener(
      'pagehide',
      ((web.Event _) => unawaited(flush())).toJS,
    );
  }

  static Future<JSAny?> _complete(web.IDBRequest request) {
    final done = Completer<JSAny?>();
    request.onsuccess = ((web.Event _) => done.complete(request.result)).toJS;
    request.onerror = ((web.Event _) => done.completeError(
      StateError('Browser storage: ${request.error?.message ?? 'failed'}'),
    )).toJS;
    return done.future;
  }

  // ---- Paths ----

  /// An absolute, normalised path: no '.', '..', repeated or trailing '/'.
  static String normalize(String path) {
    final parts = <String>[];
    for (final part in path.split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..') {
        if (parts.isNotEmpty) parts.removeLast();
      } else {
        parts.add(part);
      }
    }
    return '/${parts.join('/')}';
  }

  static String parentOf(String normalized) {
    final i = normalized.lastIndexOf('/');
    return i <= 0 ? '/' : normalized.substring(0, i);
  }

  static bool _persisted(String normalized) =>
      normalized != memoryOnlyRoot &&
      !normalized.startsWith('$memoryOnlyRoot/');

  // ---- Tree ----

  Node? operator [](String path) => _nodes[normalize(path)];

  /// Paths directly inside [directory], or everywhere below it.
  Iterable<String> childrenOf(String directory, {bool recursive = false}) {
    final dir = normalize(directory);
    final prefix = dir == '/' ? '/' : '$dir/';
    return _nodes.keys
        .where(
          (path) =>
              path != dir &&
              path.startsWith(prefix) &&
              (recursive || !path.substring(prefix.length).contains('/')),
        )
        .toList();
  }

  Node createFile(String path) => _add(path, Node.file(_nextId++));

  Node createDirectory(String path) => _add(path, Node.directory(_nextId++));

  Node _add(String path, Node node) {
    final normalized = normalize(path);
    _nodes[normalized] = node;
    changed(normalized);
    return node;
  }

  /// Removes [path] (and everything below a folder).
  void remove(String path) {
    final normalized = normalize(path);
    for (final child in childrenOf(normalized, recursive: true)) {
      _removeOne(child);
    }
    _removeOne(normalized);
  }

  void _removeOne(String normalized) {
    final node = _nodes.remove(normalized);
    if (node == null || !_persisted(normalized)) return;
    _putEntries.remove(normalized);
    _deleteEntries.add(normalized);
    _dirtyBlocks.remove(node.id);
    if (!node.isDirectory) _dropBlocksFrom[node.id] = 0;
    _scheduleFlush();
  }

  /// Moves [from] (and everything below a folder) to [to], replacing a file
  /// there.
  void move(String from, String to) {
    final source = normalize(from), target = normalize(to);
    if (source == target) return;
    final existing = _nodes[target];
    if (existing != null) remove(target);
    final moves = {
      source: target,
      for (final child in childrenOf(source, recursive: true))
        child: '$target${child.substring(source.length)}',
    };
    final nodes = {for (final path in moves.keys) path: _nodes[path]!};
    for (final entry in moves.entries) {
      final node = nodes[entry.key]!;
      _nodes.remove(entry.key);
      if (_persisted(entry.key)) {
        _putEntries.remove(entry.key);
        _deleteEntries.add(entry.key);
      }
      _nodes[entry.value] = node;
      if (!_persisted(entry.value)) {
        // Into memory-only storage: the stored copy goes.
        if (_persisted(entry.key) && !node.isDirectory) {
          _dirtyBlocks.remove(node.id);
          _dropBlocksFrom[node.id] = 0;
        }
      } else if (!_persisted(entry.key) && !node.isDirectory) {
        // Out of memory-only storage: every block needs storing.
        _dirtyBlocks[node.id] = {
          for (var b = 0; b * blockBytes < node.length; b++) b,
        };
      }
      changed(entry.value, touch: false);
    }
  }

  // ---- Changes ----

  /// Records that [path]'s entry (type, length or time) changed.
  void changed(String normalized, {bool touch = true}) {
    final node = _nodes[normalized];
    if (node == null) return;
    if (touch) node.modified = DateTime.now();
    if (!_persisted(normalized)) return;
    _deleteEntries.remove(normalized);
    _putEntries.add(normalized);
    _scheduleFlush();
  }

  /// Records that bytes [start, end) of [path] changed.
  void wrote(String normalized, Node node, int start, int end) {
    changed(normalized);
    if (!_persisted(normalized) || end <= start) return;
    final blocks = _dirtyBlocks.putIfAbsent(node.id, () => <int>{});
    for (var b = start ~/ blockBytes; b <= (end - 1) ~/ blockBytes; b++) {
      blocks.add(b);
    }
  }

  /// Records that [path] was cut to [node]'s current length.
  void truncated(String normalized, Node node) {
    changed(normalized);
    if (!_persisted(normalized)) return;
    final keep = (node.length + blockBytes - 1) ~/ blockBytes;
    _dropBlocksFrom.update(node.id, (v) => min(v, keep), ifAbsent: () => keep);
    _dirtyBlocks[node.id]?.removeWhere((b) => b >= keep);
    // The last kept block may now be shorter.
    if (keep > 0) {
      _dirtyBlocks.putIfAbsent(node.id, () => <int>{}).add(keep - 1);
    }
  }

  void _scheduleFlush() {
    if (_db == null || _flushTimer != null) return;
    _flushTimer = Timer(const Duration(milliseconds: 300), () {
      _flushTimer = null;
      unawaited(flush());
    });
  }

  /// Writes every change so far to IndexedDB.
  Future<void> flush() {
    final db = _db;
    if (db == null) return Future.value();
    _flushing = _flushing.then((_) => _write(db)).catchError((Object e) {
      web.console.error('Voice Lab could not save files: $e'.toJS);
    });
    return _flushing;
  }

  static String _blockKey(int id, int index) =>
      '$id/${index.toString().padLeft(8, '0')}';

  Future<void> _write(web.IDBDatabase db) async {
    if (_putEntries.isEmpty &&
        _deleteEntries.isEmpty &&
        _dirtyBlocks.isEmpty &&
        _dropBlocksFrom.isEmpty) {
      return;
    }
    final deletes = _deleteEntries.toList(), puts = _putEntries.toList();
    final drops = Map.of(_dropBlocksFrom), dirty = Map.of(_dirtyBlocks);
    _deleteEntries.clear();
    _putEntries.clear();
    _dropBlocksFrom.clear();
    _dirtyBlocks.clear();
    final tx = db.transaction([_entries.toJS, _blocks.toJS].toJS, 'readwrite');
    final entries = tx.objectStore(_entries), blocks = tx.objectStore(_blocks);
    for (final path in deletes) {
      entries.delete(path.toJS);
    }
    for (final MapEntry(key: id, value: from) in drops.entries) {
      blocks.delete(
        web.IDBKeyRange.bound(_blockKey(id, from).toJS, '$id/￿'.toJS),
      );
    }
    final byId = <int, Node>{};
    for (final path in puts) {
      final node = _nodes[path];
      if (node == null) continue;
      byId[node.id] = node;
      entries.put(
        {
          'dir': node.isDirectory,
          'length': node.length,
          'modified': node.modified.millisecondsSinceEpoch,
          'id': node.id,
        }.jsify(),
        path.toJS,
      );
    }
    for (final MapEntry(key: id, value: indexes) in dirty.entries) {
      final node = byId[id] ?? _findById(id);
      if (node == null) continue;
      for (final b in indexes) {
        final start = b * blockBytes;
        if (start >= node.length) continue;
        final end = min(node.length, start + blockBytes);
        blocks.put(
          Uint8List.fromList(node.bytes(start, end)).toJS,
          _blockKey(id, b).toJS,
        );
      }
    }
    final done = Completer<void>();
    tx.oncomplete = ((web.Event _) => done.complete()).toJS;
    tx.onerror = ((web.Event _) => done.completeError(
      StateError(tx.error?.message ?? 'transaction failed'),
    )).toJS;
    tx.onabort = ((web.Event _) => done.completeError(
      StateError(tx.error?.message ?? 'transaction aborted'),
    )).toJS;
    await done.future;
  }

  Node? _findById(int id) {
    for (final node in _nodes.values) {
      if (node.id == id) return node;
    }
    return null;
  }
}

/// A file or folder. A file's bytes are [length] long; [_data] may be larger.
class Node {
  Node.file(this.id, {int length = 0})
    : isDirectory = false,
      _data = Uint8List(length),
      _length = length;
  Node.directory(this.id) : isDirectory = true, _data = Uint8List(0);

  final int id;
  final bool isDirectory;
  Uint8List _data;
  int _length = 0;
  DateTime modified = DateTime.now();

  int get length => _length;

  Uint8List bytes(int start, int end) =>
      Uint8List.sublistView(_data, start, end);

  void _reserve(int size) {
    if (size <= _data.length) return;
    final grown = Uint8List(max(size, max(4096, _data.length * 2)));
    grown.setRange(0, _length, _data);
    _data = grown;
  }

  /// Copies [count] bytes of [source] to [start], growing the file (with
  /// zeros) when [start] is beyond its end.
  void place(int start, List<int> source, int count, [int from = 0]) {
    final end = start + count;
    _reserve(end);
    if (start > _length) _data.fillRange(_length, start, 0);
    _data.setRange(start, end, source, from);
    if (end > _length) _length = end;
  }

  /// Cuts (or extends with zeros) to [size] bytes.
  void resize(int size) {
    if (size > _length) {
      _reserve(size);
      _data.fillRange(_length, size, 0);
    }
    _length = size;
  }
}
