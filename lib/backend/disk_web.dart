import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:path/path.dart' as path;
import 'package:web/web.dart' as web;

import 'bundle.dart';
import 'disk.dart';
import 'files.dart';
import 'idb.dart';

Disk createDisk(ProjectFiles files) => _Disk(files);

/// What the database holds: /project/file -> file on the disk, /project -> folder on the disk.
extension type _Link._(JSObject _) implements JSObject {
  external factory _Link({
    web.FileSystemHandle? handle,

    /// last change of the file on the disk and in the browser when both were the same
    int disk,
    int browser,
    bool stays,

    /// name of the bundle, for the key of [_bundle]
    String name,
  });
  external web.FileSystemHandle? get handle;
  external int? get disk;
  external int? get browser;
  external bool? get stays;
  external String? get name;
}

extension type _Mode._(JSObject _) implements JSObject {
  external factory _Mode({String mode});
}

/// methods of the File System Access API that package:web does not have
extension on web.FileSystemHandle {
  @JS('queryPermission')
  external JSPromise<JSString> _query(_Mode mode);
  @JS('requestPermission')
  external JSPromise<JSString> _request(_Mode mode);

  Future<bool> may(String mode, {bool ask = false}) async {
    final m = _Mode(mode: mode);
    if ((await _query(m).toDart).toDart == 'granted') return true;
    if (!ask) return false;
    try {
      return (await _request(m).toDart).toDart == 'granted';
    } catch (_) {
      return false; // the click is too long ago
    }
  }
}

class _Disk implements Disk {
  final ProjectFiles _files;
  final _db = Idb('cmplStudioDisk', 'links');
  final p = path.posix;
  _Disk(this._files);

  String _key(String dir, String name) => p.normalize(p.join(dir, name));
  Future<_Link?> _get(String key) async => (await _db.get(key)) as _Link?;

  @override
  bool get writes => web.window.has('showDirectoryPicker');

  //*********** choice of the user ************

  /// result of a picker, null if the user has closed it
  Future<JSAny?> _picker(String name, JSObject options) async {
    try {
      return await web.window
          .callMethod<JSPromise<JSAny?>>(name.toJS, options)
          .toDart;
    } catch (e) {
      if ('$e'.contains('AbortError')) return null;
      rethrow;
    }
  }

  static Future<Uint8List> _bytes(web.FileSystemFileHandle h) async =>
      (await (await h.getFile().toDart).arrayBuffer().toDart).toDart
          .asUint8List();

  FolderFile _file(String name, web.FileSystemFileHandle h) =>
      FolderFile(name, () => _bytes(h), h);

  @override
  Future<Picked?> pickFiles(List<String> extensions) async {
    final r = await _picker(
      'showOpenFilePicker',
      {
            'multiple': true,
            'types': [
              {
                'description': 'CMPL',
                'accept': {'application/octet-stream': extensions},
              },
            ],
          }.jsify()!
          as JSObject,
    );
    if (r == null) return null;
    final list = (r as JSArray<web.FileSystemFileHandle>).toDart;
    return Picked('', [for (final h in list) _file(h.name, h)]);
  }

  @override
  Future<Picked?> pickFolder({bool write = false}) async {
    final r = await _picker(
      'showDirectoryPicker',
      _Mode(mode: write ? 'readwrite' : 'read'),
    );
    if (r == null) return null;
    final h = r as web.FileSystemDirectoryHandle;
    final list = <FolderFile>[];
    if (!write) await _walk(h, '', list);
    return Picked(h.name, list, h);
  }

  /// All files of the folder, in the order of the levels. The limit is for a folder like the home directory.
  Future<void> _walk(
    web.FileSystemDirectoryHandle top,
    String prefix,
    List<FolderFile> result,
  ) async {
    var level = [(prefix, top)];
    for (var depth = 0; level.isNotEmpty && depth < 8; depth++) {
      final next = <(String, web.FileSystemDirectoryHandle)>[];
      for (final (path, folder) in level) {
        final it = folder.callMethod<JSObject>('values'.toJS);
        while (true) {
          final step = await it
              .callMethod<JSPromise<JSObject>>('next'.toJS)
              .toDart;
          if ((step['done'] as JSBoolean?)?.toDart ?? false) break;
          final h = step['value'] as web.FileSystemHandle;
          if (h.name.startsWith('.')) continue;
          if (h.kind == 'file') {
            result.add(_file('$path${h.name}', h as web.FileSystemFileHandle));
          } else {
            next.add(('$path${h.name}/', h as web.FileSystemDirectoryHandle));
          }
          if (result.length > 5000) return;
        }
      }
      level = next;
    }
  }

  @override
  void onDrop(void Function(Picked chosen) f) {
    web.window.addEventListener(
      'dragover',
      ((web.DragEvent e) {
        // without it the browser would open the file itself
        if (e.dataTransfer?.types.toDart.any((t) => t.toDart == 'Files') ??
            false) {
          e.preventDefault();
        }
      }).toJS,
    );
    web.window.addEventListener(
      'drop',
      ((web.DragEvent e) {
        final items = e.dataTransfer?.items;
        if (items == null) return;
        final handles = <Future<web.FileSystemHandle?>>[];
        final entries = <web.FileSystemDirectoryEntry>[];
        final files = <web.File>[];
        // only during the event, so all are asked before the first is read
        for (var i = 0; i < items.length; i++) {
          final item = items[i];
          if (item.kind != 'file') continue;
          if (writes && item.has('getAsFileSystemHandle')) {
            handles.add(
              item
                  .callMethod<JSPromise<web.FileSystemHandle?>>(
                    'getAsFileSystemHandle'.toJS,
                  )
                  .toDart,
            );
          } else if (item.webkitGetAsEntry() case final x? when x.isDirectory) {
            entries.add(x as web.FileSystemDirectoryEntry);
          } else if (item.getAsFile() case final f?) {
            files.add(f);
          }
        }
        if (handles.isEmpty && entries.isEmpty && files.isEmpty) return;
        e.preventDefault();
        _dropped(handles, entries, files).then(f);
      }).toJS,
    );
  }

  Future<Picked> _dropped(
    List<Future<web.FileSystemHandle?>> handles,
    List<web.FileSystemDirectoryEntry> entries,
    List<web.File> files,
  ) async {
    final list = <FolderFile>[];
    for (final h in (await Future.wait(handles)).nonNulls) {
      if (h.kind == 'directory') {
        final d = h as web.FileSystemDirectoryHandle;
        final all = <FolderFile>[];
        await _walk(d, '', all);
        return Picked(d.name, all, d);
      }
      list.add(_file(h.name, h as web.FileSystemFileHandle));
    }
    if (entries.firstOrNull case final x?) {
      final all = <FolderFile>[];
      await _walkEntries(x, all);
      return Picked(x.name, all);
    }
    for (final f in files) {
      list.add(
        FolderFile(
          f.name,
          () async => (await f.arrayBuffer().toDart).toDart.asUint8List(),
        ),
      );
    }
    return Picked('', list);
  }

  static FolderFile _entry(String name, web.FileSystemFileEntry x) =>
      FolderFile(name, () async {
        final c = Completer<web.File>();
        x.file(
          ((web.File f) => c.complete(f)).toJS,
          ((JSAny e) => c.completeError(StateError(name))).toJS,
        );
        return (await (await c.future).arrayBuffer().toDart).toDart
            .asUint8List();
      });

  /// as [_walk], for a browser that only reads
  static Future<void> _walkEntries(
    web.FileSystemDirectoryEntry top,
    List<FolderFile> result,
  ) async {
    var level = [('', top)];
    for (var depth = 0; level.isNotEmpty && depth < 8; depth++) {
      final next = <(String, web.FileSystemDirectoryEntry)>[];
      for (final (path, folder) in level) {
        final reader = folder.createReader();
        while (true) {
          final c = Completer<List<web.FileSystemEntry>>();
          reader.readEntries(
            ((JSArray<web.FileSystemEntry> l) => c.complete(l.toDart)).toJS,
            ((JSAny e) => c.completeError(StateError(folder.name))).toJS,
          );
          // the entries come in parts
          final part = await c.future;
          if (part.isEmpty) break;
          for (final x in part) {
            if (x.name.startsWith('.')) continue;
            if (x.isDirectory) {
              next.add(('$path${x.name}/', x as web.FileSystemDirectoryEntry));
            } else {
              result.add(
                _entry('$path${x.name}', x as web.FileSystemFileEntry),
              );
            }
          }
          if (result.length > 5000) return;
        }
      }
      level = next;
    }
  }

  //*********** places ************

  @override
  Future<String?> projectOf(Picked chosen) async {
    final wanted = (chosen.folder ?? chosen.files.firstOrNull?.handle);
    if (wanted == null) return null;
    final h = wanted as web.FileSystemHandle;
    for (final k in await _db.keys('')) {
      final other = (await _get(k))?.handle;
      if (other == null || other.kind != h.kind || other.name != h.name) {
        continue;
      }
      if ((await other.isSameEntry(h).toDart).toDart) {
        return '/${p.split(k)[1]}';
      }
    }
    return null;
  }

  Future<void> _synced(
    String dir,
    String name,
    web.FileSystemFileHandle h,
  ) async => _db.put(
    _key(dir, name),
    _Link(
      handle: h,
      disk: (await h.getFile().toDart).lastModified,
      browser: (await _files.modified(dir, name))!.millisecondsSinceEpoch,
    ),
  );

  @override
  Future<void> link(
    String dir,
    Map<String, FolderFile> files, [
    Object? folder,
  ]) async {
    if (folder != null) {
      await _db.put(dir, _Link(handle: folder as web.FileSystemHandle));
    }
    for (final e in files.entries) {
      if (e.value.handle case final h?) {
        await _synced(dir, e.key, h as web.FileSystemFileHandle);
      } else {
        await downloaded(dir, e.key);
      }
    }
  }

  @override
  Future<void> downloaded(String dir, String name) async =>
      _db.put(_key(dir, name), _Link(browser: (await _time(dir, name))!));

  @override
  Future<void> moveTo(String dir, Object folder) async {
    await forget(dir);
    await link(dir, const {}, folder);
  }

  @override
  Future<void> stayInBrowser(String dir) => _db.put(dir, _Link(stays: true));
  @override
  Future<bool> staysInBrowser(String dir) async =>
      (await _get(dir))?.stays ?? false;

  @override
  Future<String?> folderOf(String dir) async => (await _get(dir))?.handle?.name;

  @override
  Future<bool> hasPlace(String dir, String name) async =>
      await folderOf(dir) != null ||
      (await _get(_key(dir, name)))?.handle != null;

  @override
  Future<bool> allow(String dir, Iterable<String> names) async {
    final folder = (await _get(dir))?.handle;
    if (folder != null && !await folder.may('readwrite', ask: true)) {
      return false;
    }
    for (final n in names) {
      // allowed with its folder, else asked for each file
      final h = (await _get(_key(dir, n)))?.handle;
      if (h != null && !await h.may('readwrite', ask: true)) return false;
    }
    return true;
  }

  //*********** files ************

  /// file on the disk in the folder of the project, null if there is no folder or no such file
  Future<web.FileSystemFileHandle?> _inFolder(
    String dir,
    String name, {
    bool create = false,
  }) async {
    final folder = (await _get(dir))?.handle as web.FileSystemDirectoryHandle?;
    return folder == null ? null : _fileIn(folder, name, create: create);
  }

  static Future<web.FileSystemFileHandle?> _fileIn(
    web.FileSystemDirectoryHandle top,
    String name, {
    bool create = false,
  }) async {
    final p = path.posix;
    var folder = top;
    try {
      final parts = p.split(name);
      for (final x in parts.take(parts.length - 1)) {
        folder = await folder
            .getDirectoryHandle(
              x,
              web.FileSystemGetDirectoryOptions(create: create),
            )
            .toDart;
      }
      return await folder
          .getFileHandle(
            parts.last,
            web.FileSystemGetFileOptions(create: create),
          )
          .toDart;
    } catch (e) {
      if (!create && '$e'.contains('NotFoundError')) return null;
      rethrow;
    }
  }

  static bool _same(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  Future<DiskResult> write(
    String dir,
    String name, {
    bool force = false,
  }) async {
    final link = await _get(_key(dir, name));
    final bytes = await _files.readBytes(dir, name);
    var h = link?.handle as web.FileSystemFileHandle?;
    if (h == null) {
      h = await _inFolder(dir, name);
      if (h != null && !force && !_same(await _bytes(h), bytes)) {
        return DiskResult.changed;
      }
      h ??= await _inFolder(dir, name, create: true);
      if (h == null) return DiskResult.unplaced;
    } else if (!force) {
      int? time;
      try {
        time = (await h.getFile().toDart).lastModified;
      } catch (e) {
        // deleted or moved on the disk: written again
        if (!'$e'.contains('NotFoundError')) rethrow;
      }
      if (time != null &&
          time != link!.disk &&
          !_same(await _bytes(h), bytes)) {
        return DiskResult.changed;
      }
    }
    await writeTo(h, bytes);
    await _synced(dir, name, h);
    return DiskResult.written;
  }

  @override
  Future<void> writeTo(Object handle, Uint8List bytes) async {
    final h = handle as web.FileSystemFileHandle;
    // The browser writes a second file, which replaces the old one only when it is closed.
    final out = await h.createWritable().toDart;
    try {
      await out.write(bytes.toJS).toDart;
      await out.close().toDart;
    } catch (_) {
      try {
        await out.abort().toDart;
      } catch (_) {
        // already ended by the error
      }
      rethrow;
    }
    if (!_same(await _bytes(h), bytes)) {
      throw StateError('${h.name}: the file on the disk is not complete');
    }
  }

  //*********** bundle ************

  /// the bundle among the files of a project, hidden so that it is none of them
  static const _bundle = '.bundle';

  @override
  Future<void> linkBundle(String dir, String name, [Object? handle]) async {
    final h = handle as web.FileSystemFileHandle?;
    final names = (await _files.all(dir)).keys.toSet();
    for (final n in names) {
      await downloaded(dir, n);
    }
    for (final k in await _db.keys(dir)) {
      if (!names.contains(p.relative(k, from: dir))) await _db.delete(k);
    }
    await _db.put(
      _key(dir, _bundle),
      h == null
          ? _Link(name: name)
          : _Link(
              name: name,
              handle: h,
              disk: (await h.getFile().toDart).lastModified,
            ),
    );
  }

  @override
  Future<String?> bundleOf(String dir) async =>
      (await _get(_key(dir, _bundle)))?.name;

  @override
  Future<bool> bundleChanged(String dir) async {
    final l = await _get(_key(dir, _bundle));
    final h = l?.handle as web.FileSystemFileHandle?;
    if (h == null) return false;
    try {
      return (await h.getFile().toDart).lastModified != l!.disk;
    } catch (e) {
      // deleted or moved on the disk: written again
      if ('$e'.contains('NotFoundError')) return false;
      rethrow;
    }
  }

  @override
  Future<DiskResult> writeBundle(
    String dir,
    Uint8List bytes, {
    bool force = false,
  }) async {
    final l = await _get(_key(dir, _bundle));
    final h = l?.handle;
    if (h == null) return DiskResult.unplaced;
    if (!force && await bundleChanged(dir)) return DiskResult.changed;
    await writeTo(h, bytes);
    await linkBundle(dir, l!.name!, h);
    return DiskResult.written;
  }

  @override
  Future<({String name, Object handle})?> pickNew(String name) async {
    final r = await _picker(
      'showSaveFilePicker',
      {
            'suggestedName': name,
            'types': [
              {
                'description': 'CMPL',
                'accept': {
                  'application/octet-stream': [path.extension(name)],
                },
              },
            ],
          }.jsify()!
          as JSObject,
    );
    if (r == null) return null;
    final h = r as web.FileSystemFileHandle;
    return (name: h.name, handle: h as Object);
  }

  @override
  Future<Object?> fileIn(Object folder, String name, {bool create = false}) =>
      _fileIn(folder as web.FileSystemDirectoryHandle, name, create: create);

  @override
  Future<Uint8List> read(Object handle) =>
      _bytes(handle as web.FileSystemFileHandle);

  @override
  Future<Set<String>> pending(String dir) async {
    final folder = await folderOf(dir) != null;
    final bundle = await bundleOf(dir) != null;
    final result = <String>{};
    for (final name in await _files.list(dir)) {
      final l = await _get(_key(dir, name));
      final old = l != null && l.browser != await _time(dir, name);
      if (bundle
          ? l == null || old
          : l?.handle == null
          ? folder || (!writes && old)
          : old) {
        result.add(name);
      }
    }
    // deleted here, but still in the bundle
    if (bundle) {
      for (final k in await _db.keys(dir)) {
        final name = p.relative(k, from: dir);
        if (name != _bundle && !await _files.exists(dir, name)) {
          result.add(name);
        }
      }
    }
    return result;
  }

  Future<int?> _time(String dir, String name) async =>
      (await _files.modified(dir, name))?.millisecondsSinceEpoch;

  @override
  Future<void> pull(String dir, {Iterable<String>? names}) async {
    for (final key in await _db.keys(dir)) {
      final name = p.relative(key, from: dir);
      if (name == _bundle) continue; // read again when it is opened
      if (names != null && !names.contains(name)) continue;
      final l = await _get(key);
      final h = l?.handle as web.FileSystemFileHandle?;
      if (h == null) continue;
      try {
        if (!await h.may('read')) continue;
        if (names == null &&
            ((await h.getFile().toDart).lastModified == l!.disk ||
                l.browser != await _time(dir, name))) {
          continue;
        }
        final bytes = await _bytes(h);
        // Excel empties a file for a moment while it is saving
        if (bytes.isEmpty && names == null) continue;
        await _files.write(dir, name, bytes);
        await _synced(dir, name, h);
      } catch (_) {
        if (names != null) rethrow;
        // deleted or locked at the moment: the copy in the browser stays
      }
    }
  }

  @override
  Future<bool> exists(String dir, String name) async {
    try {
      return await _inFolder(dir, name) != null;
    } catch (_) {
      return false; // not allowed
    }
  }

  @override
  Future<void> delete(String dir, String name) async {
    if (await bundleOf(dir) != null) return;
    final h =
        await _inFolder(dir, name) ?? (await _get(_key(dir, name)))?.handle;
    await _remove(h);
    await _db.delete(_key(dir, name));
  }

  @override
  Future<void> deleteBundle(String dir) async =>
      _remove((await _get(_key(dir, _bundle)))?.handle);

  /// remove() is a method of Chrome and Edge, which are the browsers that have handles
  static Future<void> _remove(web.FileSystemHandle? h) async {
    if (h == null) return;
    try {
      await h.callMethod<JSPromise<JSAny?>>('remove'.toJS).toDart;
    } catch (e) {
      if (!'$e'.contains('NotFoundError')) rethrow; // already gone
    }
  }

  @override
  Future<void> forget(String dir) async {
    for (final k in await _db.keys(dir)) {
      await _db.delete(k);
    }
    await _db.delete(dir);
  }
}
