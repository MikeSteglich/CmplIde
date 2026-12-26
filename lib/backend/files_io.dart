import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'files.dart';

ProjectFiles createFiles() => LocalFiles();

class LocalFiles implements ProjectFiles {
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
  Future<DateTime?> modified(String dir, String name) async {
    final s = await _file(dir, name).stat();
    return s.type == FileSystemEntityType.notFound ? null : s.modified;
  }
}
