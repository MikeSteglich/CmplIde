import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:path/path.dart' as path;
import 'package:web/web.dart' as web;

import 'files.dart';

ProjectFiles createFiles() => BrowserFiles();

/// Projects in the storage of the browser (IndexedDB): the key is /project/file.
class BrowserFiles implements ProjectFiles, ProjectStore {
  static const _store = 'files';
  final p = path.posix;
  Future<web.IDBDatabase>? _db;

  static Future<JSAny?> _done(web.IDBRequest r) {
    final c = Completer<JSAny?>();
    r.onsuccess = ((web.Event _) => c.complete(r.result)).toJS;
    r.onerror = ((web.Event _) => c.completeError(
      StateError(r.error?.message ?? 'IndexedDB'),
    )).toJS;
    return c.future;
  }

  Future<web.IDBDatabase> _open() async {
    final r = web.window.indexedDB.open('cmplStudio', 1);
    r.onupgradeneeded = ((web.Event _) {
      (r.result as web.IDBDatabase).createObjectStore(_store);
    }).toJS;
    return (await _done(r)) as web.IDBDatabase;
  }

  Future<web.IDBObjectStore> _files([String mode = 'readonly']) async {
    final db = await (_db ??= _open());
    return db.transaction(_store.toJS, mode).objectStore(_store);
  }

  String _key(String dir, String name) => p.normalize(p.join(dir, name));

  Future<_Stored?> _get(String dir, String name) async =>
      (await _done((await _files()).get(_key(dir, name).toJS))) as _Stored?;

  /// keys below [dir]; 0 follows / in the order of the characters
  Future<List<String>> _keys(String dir) async {
    final r = await _done(
      (await _files()).getAllKeys(
        web.IDBKeyRange.bound('$dir/'.toJS, '${dir}0'.toJS, false, true),
      ),
    );
    return [for (final k in (r as JSArray<JSString>).toDart) k.toDart];
  }

  @override
  Future<List<String>> list(String dir) async {
    final keys = await _keys(dir);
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
    await _done(
      (await _files('readwrite')).put(
        _Stored(
          bytes: Uint8List.fromList(bytes).toJS,
          modified: DateTime.now().millisecondsSinceEpoch,
        ),
        _key(dir, name).toJS,
      ),
    );
  }

  @override
  Future<DateTime?> modified(String dir, String name) async {
    final f = await _get(dir, name);
    return f == null ? null : DateTime.fromMillisecondsSinceEpoch(f.modified);
  }

  @override
  Future<List<String>> projects() async =>
      {for (final k in await _keys('')) '/${p.split(k)[1]}'}.toList();

  @override
  Future<String> create(String name, Map<String, List<int>> files) async {
    final used = {for (final d in await projects()) d.toLowerCase()};
    final plain = name.replaceAll(RegExp(r'[/\\]'), ' ').trim();
    var dir = '/$plain';
    for (var i = 2; used.contains(dir.toLowerCase()); i++) {
      dir = '/$plain $i';
    }
    for (final e in files.entries) {
      await write(dir, e.key, e.value);
    }
    return dir;
  }

  @override
  Future<Map<String, Uint8List>> all(String dir) async => {
    for (final k in await _keys(dir))
      p.relative(k, from: dir): await readBytes('/', k),
  };

  @override
  Future<void> delete(String dir, [String? name]) async {
    for (final k in name == null ? await _keys(dir) : [_key(dir, name)]) {
      await _done((await _files('readwrite')).delete(k.toJS));
    }
  }
}

extension type _Stored._(JSObject _) implements JSObject {
  external factory _Stored({JSUint8Array bytes, int modified});
  external JSUint8Array get bytes;
  external int get modified;
}
