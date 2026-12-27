/// IndexedDB of the browser with one store.
library;

import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

class Idb {
  final String name, store;
  Idb(this.name, this.store);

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
    final r = web.window.indexedDB.open(name, 1);
    r.onupgradeneeded = ((web.Event _) {
      (r.result as web.IDBDatabase).createObjectStore(store);
    }).toJS;
    return (await _done(r)) as web.IDBDatabase;
  }

  Future<web.IDBObjectStore> _objects([String mode = 'readonly']) async {
    final db = await (_db ??= _open());
    return db.transaction(store.toJS, mode).objectStore(store);
  }

  Future<JSAny?> get(String key) async =>
      _done((await _objects()).get(key.toJS));
  Future<void> put(String key, JSAny value) async =>
      _done((await _objects('readwrite')).put(value, key.toJS));
  Future<void> delete(String key) async =>
      _done((await _objects('readwrite')).delete(key.toJS));

  /// keys below the folder [dir]; 0 follows / in the order of the characters
  Future<List<String>> keys(String dir) async {
    final r = await _done(
      (await _objects()).getAllKeys(
        web.IDBKeyRange.bound('$dir/'.toJS, '${dir}0'.toJS, false, true),
      ),
    );
    return [for (final k in (r as JSArray<JSString>).toDart) k.toDart];
  }
}
