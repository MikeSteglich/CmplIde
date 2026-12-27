/// The files that belong to the models of a project. A browser does not read the neighbours of a chosen file, so they
/// are looked up in what the user chooses.
library;

import 'dart:typed_data';

import 'package:path/path.dart' as path;

import '../model/cmpl_model.dart';
import 'files.dart';

final _p = path.posix;

/// file of a folder chosen in the browser: path below the folder, read only if it is needed
class FolderFile {
  final String name;
  final Future<Uint8List> Function() read;

  /// the file itself, if the browser can write it
  final Object? handle;
  const FolderFile(this.name, this.read, [this.handle]);
}

/// Files named by the models, included files and XlsData files among [files] (path in the project -> content), that are
/// not there. Paths out of the project are left out, nothing could be stored for them.
Set<String> lackingFiles(Map<String, Uint8List> files) {
  final result = <String>{};
  final lower = {for (final n in files.keys) n.toLowerCase()};
  void need(String owner, String name, {bool excel = false}) {
    // names in an included file belong to its own folder
    final n = _p.normalize(
      _p.join(excel ? '' : _p.dirname(owner), name.replaceAll(r'\', '/')),
    );
    if (_p.isAbsolute(n) || n.startsWith('..') || n.contains(':')) return;
    if (excel ? !lower.contains(n.toLowerCase()) : !files.containsKey(n)) {
      result.add(n);
    }
  }

  files.forEach((name, bytes) {
    switch (kindOfFile(name)) {
      case FileKind.model:
        for (final f in filesOfModel(
          _p.basename(name),
          FileText.decode(bytes).text,
        )) {
          need(name, f);
        }
      case FileKind.xls:
        final book = workbookOf(FileText.decode(bytes).text);
        if (book != null && book.isNotEmpty) need(name, book, excel: true);
      default:
    }
  });
  return result;
}

/// The one of [names] that is meant by [wanted]: the same path, else the end of a path, else only the file name.
String? findFile(String wanted, Iterable<String> names) {
  final w = wanted.toLowerCase(), base = _p.basename(w);
  for (final fits in <bool Function(String)>[
    (n) => n == w,
    (n) => n.endsWith('/$w'),
    (n) => _p.basename(n) == base,
  ]) {
    final list = names.where((n) => fits(n.toLowerCase())).toList()
      ..sort((a, b) => a.length.compareTo(b.length));
    if (list.isNotEmpty) return list.first;
  }
  return null;
}

/// Files from [source] that [files] lack, also those named in the files found on the way.
Future<Map<String, FolderFile>> findLacking(
  Map<String, Uint8List> files,
  List<FolderFile> source,
) async {
  final all = {...files}, result = <String, FolderFile>{};
  final byName = {for (final f in source) f.name: f};
  while (true) {
    var found = false;
    for (final name in lackingFiles(all)) {
      final f = byName[findFile(name, byName.keys)];
      if (f == null) continue;
      all[name] = await f.read();
      result[name] = f;
      found = true;
    }
    if (!found) return result;
  }
}
