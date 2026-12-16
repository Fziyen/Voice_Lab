// The part of dart:io Voice Lab uses, for browsers: the same classes and
// methods, over WebFileSystem. Behaviour follows dart:io where the app relies
// on it (errors for missing files and folders, append and truncate, renames).
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'file_system.dart';

WebFileSystem get _fs => WebFileSystem.instance;

abstract class IOException implements Exception {}

class OSError implements Exception {
  const OSError([this.message = '', this.errorCode = noErrorCode]);
  static const noErrorCode = -1;
  final String message;
  final int errorCode;
  @override
  String toString() => 'OS Error: $message, errno = $errorCode';
}

class FileSystemException implements IOException {
  const FileSystemException([this.message = '', this.path = '', this.osError]);
  final String message;
  final String? path;
  final OSError? osError;
  @override
  String toString() =>
      'FileSystemException: $message, path = \'$path\''
      '${osError == null ? '' : ' ($osError)'}';
}

class PathNotFoundException extends FileSystemException {
  const PathNotFoundException(
    String path,
    OSError osError, [
    String message = '',
  ]) : super(message, path, osError);
}

class PathExistsException extends FileSystemException {
  const PathExistsException(String path, OSError osError, [String message = ''])
    : super(message, path, osError);
}

Never _notFound(String message, String path) => throw PathNotFoundException(
  path,
  const OSError('No such file or directory', 2),
  message,
);

class FileMode {
  const FileMode._(this._name);
  final String _name;
  static const read = FileMode._('read');
  static const write = FileMode._('write');
  static const append = FileMode._('append');
  static const writeOnly = FileMode._('writeOnly');
  static const writeOnlyAppend = FileMode._('writeOnlyAppend');
  @override
  String toString() => 'FileMode.$_name';
}

class FileSystemEntityType {
  const FileSystemEntityType._(this._name);
  final String _name;
  static const file = FileSystemEntityType._('file');
  static const directory = FileSystemEntityType._('directory');
  static const link = FileSystemEntityType._('link');
  static const pipe = FileSystemEntityType._('pipe');
  static const unixDomainSock = FileSystemEntityType._('unixDomainSock');
  static const notFound = FileSystemEntityType._('notFound');
  @override
  String toString() => _name;
}

class FileStat {
  FileStat._(this.type, this.size, this.modified);
  final FileSystemEntityType type;
  final int size;
  final DateTime modified;
  DateTime get changed => modified;
  DateTime get accessed => modified;
  int get mode => type == FileSystemEntityType.notFound ? 0 : 0x1a4;

  static FileStat statSync(String path) {
    final node = _fs[path];
    if (node == null) {
      return FileStat._(FileSystemEntityType.notFound, -1, DateTime(0));
    }
    return FileStat._(
      node.isDirectory
          ? FileSystemEntityType.directory
          : FileSystemEntityType.file,
      node.isDirectory ? 0 : node.length,
      node.modified,
    );
  }

  static Future<FileStat> stat(String path) async => statSync(path);
}

abstract class FileSystemEntity {
  FileSystemEntity._(this.path);
  final String path;

  String get _normalized => WebFileSystem.normalize(path);

  Uri get uri => Uri.file(path);
  FileSystemEntity get absolute;
  bool get isAbsolute => path.startsWith('/');
  Directory get parent => Directory(WebFileSystem.parentOf(_normalized));

  bool existsSync();
  Future<bool> exists() async => existsSync();

  void deleteSync({bool recursive = false});
  Future<FileSystemEntity> delete({bool recursive = false}) async {
    deleteSync(recursive: recursive);
    return this;
  }

  FileStat statSync() => FileStat.statSync(path);
  Future<FileStat> stat() async => statSync();

  static FileSystemEntityType typeSync(
    String path, {
    bool followLinks = true,
  }) => FileStat.statSync(path).type;
  static Future<FileSystemEntityType> type(
    String path, {
    bool followLinks = true,
  }) async => typeSync(path);
  static bool isDirectorySync(String path) =>
      typeSync(path) == FileSystemEntityType.directory;
  static bool isFileSync(String path) =>
      typeSync(path) == FileSystemEntityType.file;
  static Future<bool> isDirectory(String path) async => isDirectorySync(path);
  static Future<bool> isFile(String path) async => isFileSync(path);

  @override
  String toString() => "$runtimeType: '$path'";
}

class File extends FileSystemEntity {
  File(super.path) : super._();

  factory File.fromUri(Uri uri) => File(uri.toFilePath());

  @override
  File get absolute => this;

  Node _file(String message) {
    final node = _fs[path];
    if (node == null || node.isDirectory) _notFound(message, path);
    return node;
  }

  @override
  bool existsSync() => _fs[path]?.isDirectory == false;

  void createSync({bool recursive = false, bool exclusive = false}) {
    final normalized = _normalized, existing = _fs[normalized];
    if (existing != null) {
      if (existing.isDirectory || exclusive) {
        throw PathExistsException(
          path,
          const OSError('File exists', 17),
          'Cannot create file',
        );
      }
      return;
    }
    final parent = WebFileSystem.parentOf(normalized);
    if (recursive) {
      Directory(parent).createSync(recursive: true);
    } else if (_fs[parent]?.isDirectory != true) {
      _notFound('Cannot create file', path);
    }
    _fs.createFile(normalized);
  }

  Future<File> create({bool recursive = false, bool exclusive = false}) async {
    createSync(recursive: recursive, exclusive: exclusive);
    return this;
  }

  @override
  void deleteSync({bool recursive = false}) {
    _file('Cannot delete file');
    _fs.remove(path);
  }

  @override
  Future<File> delete({bool recursive = false}) async {
    deleteSync(recursive: recursive);
    return this;
  }

  File renameSync(String newPath) {
    _file('Cannot rename file');
    final target = WebFileSystem.normalize(newPath);
    if (_fs[target]?.isDirectory == true) {
      throw FileSystemException('Cannot rename file to a folder', newPath);
    }
    if (_fs[WebFileSystem.parentOf(target)]?.isDirectory != true) {
      _notFound('Cannot rename file', newPath);
    }
    _fs.move(path, target);
    return File(newPath);
  }

  Future<File> rename(String newPath) async => renameSync(newPath);

  File copySync(String newPath) {
    final bytes = readAsBytesSync();
    return File(newPath)..writeAsBytesSync(bytes);
  }

  Future<File> copy(String newPath) async => copySync(newPath);

  int lengthSync() => _file('Cannot retrieve length of file').length;
  Future<int> length() async => lengthSync();

  DateTime lastModifiedSync() =>
      _file('Cannot retrieve modification time').modified;
  Future<DateTime> lastModified() async => lastModifiedSync();

  void setLastModifiedSync(DateTime time) {
    _file('Cannot set modification time').modified = time;
    _fs.changed(_normalized, touch: false);
  }

  Future<void> setLastModified(DateTime time) async =>
      setLastModifiedSync(time);

  RandomAccessFile openSync({FileMode mode = FileMode.read}) {
    final normalized = _normalized;
    var node = _fs[normalized];
    if (node != null && node.isDirectory) {
      throw FileSystemException('Cannot open a folder as a file', path);
    }
    if (mode == FileMode.read) {
      if (node == null) _notFound('Cannot open file', path);
    } else {
      if (node == null) {
        if (_fs[WebFileSystem.parentOf(normalized)]?.isDirectory != true) {
          _notFound('Cannot open file', path);
        }
        node = _fs.createFile(normalized);
      } else if (mode == FileMode.write || mode == FileMode.writeOnly) {
        node.resize(0);
        _fs.truncated(normalized, node);
      }
    }
    final append = mode == FileMode.append || mode == FileMode.writeOnlyAppend;
    return RandomAccessFile._(
      path,
      normalized,
      node,
      append ? node.length : 0,
      writable: mode != FileMode.read,
    );
  }

  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) async =>
      openSync(mode: mode);

  Stream<List<int>> openRead([int? start, int? end]) async* {
    final node = _file('Cannot open file');
    final from = start ?? 0, to = min(end ?? node.length, node.length);
    for (var at = from; at < to; at += 64 * 1024) {
      yield Uint8List.fromList(node.bytes(at, min(to, at + 64 * 1024)));
    }
  }

  Uint8List readAsBytesSync() {
    final node = _file('Cannot open file');
    return Uint8List.fromList(node.bytes(0, node.length));
  }

  Future<Uint8List> readAsBytes() async => readAsBytesSync();

  String readAsStringSync({Encoding encoding = utf8}) =>
      encoding.decode(readAsBytesSync());

  Future<String> readAsString({Encoding encoding = utf8}) async =>
      readAsStringSync(encoding: encoding);

  List<String> readAsLinesSync({Encoding encoding = utf8}) =>
      const LineSplitter().convert(readAsStringSync(encoding: encoding));

  Future<List<String>> readAsLines({Encoding encoding = utf8}) async =>
      readAsLinesSync(encoding: encoding);

  void writeAsBytesSync(
    List<int> bytes, {
    FileMode mode = FileMode.write,
    bool flush = false,
  }) {
    final file = openSync(mode: mode);
    try {
      file.writeFromSync(bytes);
    } finally {
      file.closeSync();
    }
  }

  Future<File> writeAsBytes(
    List<int> bytes, {
    FileMode mode = FileMode.write,
    bool flush = false,
  }) async {
    writeAsBytesSync(bytes, mode: mode);
    if (flush) await _fs.flush();
    return this;
  }

  void writeAsStringSync(
    String contents, {
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
    bool flush = false,
  }) => writeAsBytesSync(encoding.encode(contents), mode: mode);

  Future<File> writeAsString(
    String contents, {
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
    bool flush = false,
  }) => writeAsBytes(encoding.encode(contents), mode: mode, flush: flush);
}

class Directory extends FileSystemEntity {
  Directory(super.path) : super._();

  factory Directory.fromUri(Uri uri) => Directory(uri.toFilePath());

  static Directory get current => Directory('/');
  static Directory get systemTemp => Directory(WebFileSystem.memoryOnlyRoot);

  @override
  Directory get absolute => this;

  @override
  bool existsSync() => _fs[path]?.isDirectory == true;

  void createSync({bool recursive = false}) {
    final normalized = _normalized, existing = _fs[normalized];
    if (existing != null) {
      if (!existing.isDirectory) {
        throw PathExistsException(
          path,
          const OSError('Not a directory', 20),
          'Creation failed',
        );
      }
      return;
    }
    final parent = WebFileSystem.parentOf(normalized);
    if (_fs[parent] == null) {
      if (!recursive) _notFound('Creation failed', path);
      Directory(parent).createSync(recursive: true);
    } else if (!_fs[parent]!.isDirectory) {
      throw FileSystemException('Creation failed: not a directory', parent);
    }
    _fs.createDirectory(normalized);
  }

  Future<Directory> create({bool recursive = false}) async {
    createSync(recursive: recursive);
    return this;
  }

  Directory createTempSync([String? prefix]) {
    createSync(recursive: true);
    final random = Random();
    while (true) {
      final name =
          '${prefix ?? ''}${random.nextInt(0x100000000).toRadixString(36)}';
      final dir = Directory('$_normalized/$name');
      if (_fs[dir.path] == null) return dir..createSync();
    }
  }

  Future<Directory> createTemp([String? prefix]) async =>
      createTempSync(prefix);

  @override
  void deleteSync({bool recursive = false}) {
    final node = _fs[path];
    if (node == null || !node.isDirectory) _notFound('Deletion failed', path);
    if (!recursive && _fs.childrenOf(path).isNotEmpty) {
      throw FileSystemException(
        'Deletion failed',
        path,
        const OSError('Directory not empty', 66),
      );
    }
    _fs.remove(path);
  }

  @override
  Future<Directory> delete({bool recursive = false}) async {
    deleteSync(recursive: recursive);
    return this;
  }

  Directory renameSync(String newPath) {
    if (!existsSync()) _notFound('Rename failed', path);
    final target = WebFileSystem.normalize(newPath);
    if (_fs[WebFileSystem.parentOf(target)]?.isDirectory != true) {
      _notFound('Rename failed', newPath);
    }
    final existing = _fs[target];
    if (existing != null &&
        (!existing.isDirectory || _fs.childrenOf(target).isNotEmpty)) {
      throw FileSystemException('Rename failed: target exists', newPath);
    }
    _fs.move(path, target);
    return Directory(newPath);
  }

  Future<Directory> rename(String newPath) async => renameSync(newPath);

  List<FileSystemEntity> listSync({
    bool recursive = false,
    bool followLinks = true,
  }) {
    if (!existsSync()) _notFound('Directory listing failed', path);
    final base = path.endsWith('/') ? path.substring(0, path.length - 1) : path;
    final prefix = _normalized == '/' ? '/' : '$_normalized/';
    return [
      for (final child in _fs.childrenOf(path, recursive: recursive))
        if (_fs[child]!.isDirectory)
          Directory('$base/${child.substring(prefix.length)}')
        else
          File('$base/${child.substring(prefix.length)}'),
    ];
  }

  Stream<FileSystemEntity> list({
    bool recursive = false,
    bool followLinks = true,
  }) {
    try {
      return Stream.fromIterable(listSync(recursive: recursive));
    } on FileSystemException catch (e) {
      return Stream.error(e);
    }
  }
}

/// An open file. Reads and writes go straight to the in-memory file; the
/// browser's storage catches up shortly after (or on [flush]).
class RandomAccessFile {
  RandomAccessFile._(
    this.path,
    this._normalized,
    this._node,
    this._position, {
    required bool writable,
  }) : _writable = writable;
  final String path;
  final String _normalized;
  final Node _node;
  final bool _writable;
  int _position;
  bool _closed = false;

  void _check() {
    if (_closed) throw FileSystemException('File closed', path);
  }

  void _checkWrite() {
    _check();
    if (!_writable) {
      throw FileSystemException('File not open for writing', path);
    }
  }

  int positionSync() {
    _check();
    return _position;
  }

  Future<int> position() async => positionSync();

  RandomAccessFile setPositionSync(int position) {
    _check();
    if (position < 0) throw FileSystemException('Invalid position', path);
    _position = position;
    return this;
  }

  Future<RandomAccessFile> setPosition(int position) async =>
      setPositionSync(position);

  int lengthSync() {
    _check();
    return _node.length;
  }

  Future<int> length() async => lengthSync();

  Uint8List readSync(int count) {
    _check();
    final end = min(_node.length, _position + count);
    if (_position >= end) return Uint8List(0);
    final bytes = Uint8List.fromList(_node.bytes(_position, end));
    _position = end;
    return bytes;
  }

  Future<Uint8List> read(int count) async => readSync(count);

  int readByteSync() {
    final bytes = readSync(1);
    return bytes.isEmpty ? -1 : bytes[0];
  }

  Future<int> readByte() async => readByteSync();

  int readIntoSync(List<int> buffer, [int start = 0, int? end]) {
    _check();
    final want = (end ?? buffer.length) - start;
    final count = max(0, min(want, _node.length - _position));
    if (count > 0) {
      buffer.setRange(
        start,
        start + count,
        _node.bytes(_position, _position + count),
      );
      _position += count;
    }
    return count;
  }

  Future<int> readInto(List<int> buffer, [int start = 0, int? end]) async =>
      readIntoSync(buffer, start, end);

  void writeFromSync(List<int> buffer, [int start = 0, int? end]) {
    _checkWrite();
    final count = (end ?? buffer.length) - start;
    if (count <= 0) return;
    final from = _position;
    _node.place(_position, buffer, count, start);
    _position += count;
    _fs.wrote(_normalized, _node, from, _position);
  }

  Future<RandomAccessFile> writeFrom(
    List<int> buffer, [
    int start = 0,
    int? end,
  ]) async {
    writeFromSync(buffer, start, end);
    return this;
  }

  RandomAccessFile writeByteSync(int value) {
    writeFromSync([value]);
    return this;
  }

  Future<RandomAccessFile> writeByte(int value) async => writeByteSync(value);

  RandomAccessFile writeStringSync(String string, {Encoding encoding = utf8}) {
    writeFromSync(encoding.encode(string));
    return this;
  }

  Future<RandomAccessFile> writeString(
    String string, {
    Encoding encoding = utf8,
  }) async => writeStringSync(string, encoding: encoding);

  RandomAccessFile truncateSync(int length) {
    _checkWrite();
    _node.resize(length);
    _fs.truncated(_normalized, _node);
    return this;
  }

  Future<RandomAccessFile> truncate(int length) async => truncateSync(length);

  RandomAccessFile flushSync() {
    _check();
    unawaited(_fs.flush());
    return this;
  }

  Future<RandomAccessFile> flush() async {
    _check();
    await _fs.flush();
    return this;
  }

  void closeSync() {
    _closed = true;
  }

  Future<void> close() async {
    _closed = true;
  }
}

/// What dart:io's Platform reports, for a browser: no operating system the
/// app treats specially.
abstract final class Platform {
  static const isAndroid = false;
  static const isIOS = false;
  static const isMacOS = false;
  static const isWindows = false;
  static const isLinux = false;
  static const isFuchsia = false;
  static const operatingSystem = 'browser';
  static const pathSeparator = '/';
  static const Map<String, String> environment = {};
  static String get operatingSystemVersion => web.window.navigator.userAgent;
  static String get localeName => web.window.navigator.language;
  static int get numberOfProcessors => web.window.navigator.hardwareConcurrency;
}
