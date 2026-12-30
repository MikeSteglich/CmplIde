import 'dart:js_interop';
import 'dart:typed_data';

import 'package:path/path.dart' as path;

import 'files.dart';
import 'idb.dart';

ProjectFiles createFiles() => BrowserFiles();

/// Projects in the storage of the browser (IndexedDB): the key is /project/file.
class BrowserFiles implements ProjectFiles, ProjectStore {
  final _db = Idb('cmplStudio', 'files');
  final p = path.posix;

  String _key(String dir, String name) => p.normalize(p.join(dir, name));

  Future<_Stored?> _get(String dir, String name) async =>
      (await _db.get(_key(dir, name))) as _Stored?;

  @override
  Future<List<String>> list(String dir) async {
    final keys = await _db.keys(dir);
    if (keys.isEmpty) throw StateError('$dir does not exist');
    return [
      for (final k in keys)
        if (p.dirname(k) == dir && !p.basename(k).startsWith('.'))
          p.basename(k),
    ];
  }

  @override
  Future<bool> exists(String dir, String name) async =>
      await _get(dir, name) != null;

  @override
  Future<Uint8List> readBytes(String dir, String name) async {
    final f = await _get(dir, name);
    if (f == null) throw StateError('$name does not exist');
    return Uint8List.fromList(f.bytes.toDart);
  }

  @override
  Future<FileText> read(String dir, String name) async =>
      FileText.decode(await readBytes(dir, name));

  @override
  Future<void> write(String dir, String name, List<int> bytes) async {
    await _db.put(
      _key(dir, name),
      _Stored(
        bytes: Uint8List.fromList(bytes).toJS,
        modified: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  /// a browser has no trash
  @override
  Future<bool> toTrash(String dir, String name) async => false;

  @override
  Future<void> delete(String dir, String name) => _db.delete(_key(dir, name));

  @override
  Future<DateTime?> modified(String dir, String name) async {
    final f = await _get(dir, name);
    return f == null ? null : DateTime.fromMillisecondsSinceEpoch(f.modified);
  }

  @override
  Future<List<String>> projects() async =>
      {for (final k in await _db.keys('')) '/${p.split(k)[1]}'}.toList();

  @override
  Future<String> newPlace(String name) async {
    final used = {for (final d in await projects()) d.toLowerCase()};
    final plain = name.replaceAll(RegExp(r'[/\\]'), ' ').trim();
    var dir = '/$plain';
    for (var i = 2; used.contains(dir.toLowerCase()); i++) {
      dir = '/$plain $i';
    }
    return dir;
  }

  @override
  Future<void> removePlace(String dir) async {
    for (final k in await _db.keys(dir)) {
      await _db.delete(k);
    }
  }

  @override
  Future<String> create(String name, Map<String, List<int>> files) async {
    final dir = await newPlace(name);
    for (final e in files.entries) {
      await write(dir, e.key, e.value);
    }
    return dir;
  }

  @override
  Future<Map<String, Uint8List>> all(String dir) async => {
    for (final k in await _db.keys(dir))
      p.relative(k, from: dir): await readBytes('/', k),
  };
}

extension type _Stored._(JSObject _) implements JSObject {
  external factory _Stored({JSUint8Array bytes, int modified});
  external JSUint8Array get bytes;
  external int get modified;
}
