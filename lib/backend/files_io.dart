import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'files.dart';
import 'trash_io.dart';

ProjectFiles createFiles() => LocalFiles();

class LocalFiles implements ProjectFiles {
  final Future<bool> Function(String path) _trash;
  LocalFiles({Future<bool> Function(String path) trash = moveToTrash})
    : _trash = trash;

  File _file(String dir, String name) => File(p.normalize(p.join(dir, name)));

  @override
  Future<List<String>> list(String dir) async => [
    await for (final f in Directory(dir).list())
      if (f is File && !p.basename(f.path).startsWith('.')) p.basename(f.path),
  ];

  @override
  Future<bool> exists(String dir, String name) => _file(dir, name).exists();

  @override
  Future<FileText> read(String dir, String name) async =>
      FileText.decode(await _file(dir, name).readAsBytes());

  @override
  Future<Uint8List> readBytes(String dir, String name) =>
      _file(dir, name).readAsBytes();

  @override
  Future<void> write(String dir, String name, List<int> bytes) async {
    var target = _file(dir, name);
    // a link stays a link: its file is written
    if (await FileSystemEntity.isLink(target.path)) {
      target = File(await target.resolveSymbolicLinks());
    }
    if (!await target.exists()) {
      await target.parent.create(recursive: true);
      await target.writeAsBytes(bytes, flush: true);
      return;
    }
    // over a copy, so that a full disk or a crash cannot destroy the file; the copy keeps the permissions
    final temp = File('${target.path}.tmp$pid');
    try {
      await target.copy(temp.path);
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(target.path);
    } catch (_) {
      if (await temp.exists()) await temp.delete();
      rethrow;
    }
  }

  @override
  Future<bool> toTrash(String dir, String name) async {
    final file = File(p.normalize(p.absolute(dir, name)));
    return await _trash(file.path) &&
        await FileSystemEntity.type(file.path, followLinks: false) ==
            FileSystemEntityType.notFound;
  }

  @override
  Future<void> delete(String dir, String name) => _file(dir, name).delete();

  @override
  Future<DateTime?> modified(String dir, String name) async {
    final s = await _file(dir, name).stat();
    return s.type == FileSystemEntityType.notFound ? null : s.modified;
  }

  @override
  Future<Map<String, Uint8List>> all(String dir) async => {
    await for (final f in Directory(dir).list(recursive: true))
      if (p.split(p.relative(f.path, from: dir)) case final parts
          when f is File && !parts.any((x) => x.startsWith('.')))
        parts.join('/'): await f.readAsBytes(),
  };

  static final _places = <String>{};

  @override
  Future<String> newPlace(String name) async {
    final dir = await Directory.systemTemp.createTemp('cmplStudio');
    _places.add(dir.path);
    return dir.path;
  }

  /// only a folder made by [newPlace]
  @override
  Future<void> removePlace(String dir) async {
    if (!_places.remove(dir)) return;
    try {
      await Directory(dir).delete(recursive: true);
    } on FileSystemException {
      // still in use, the system clears its folder for temporary files
    }
  }
}
