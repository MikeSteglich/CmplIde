/// Projects as ZIP files, for the way into the browser and out of it.
library;

import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import 'backend.dart';

/// ending of a bundle: a model with all its files in one ZIP file
const bundleEnding = '.cmplz';
bool isBundle(String name) => name.toLowerCase().endsWith(bundleEnding);

Uint8List zip(Map<String, Uint8List> files) {
  final a = Archive();
  files.forEach((name, bytes) => a.add(ArchiveFile.bytes(name, bytes)));
  return ZipEncoder().encodeBytes(a);
}

/// Whether a file of a ZIP file stays in the folder it is unpacked to, on every system: Windows takes C:/x and C:x for
/// a path of its own, and a file name with : for a hidden part of another file.
bool _isInside(String name) =>
    !p.posix.isAbsolute(name) &&
    !p.windows.isAbsolute(name) &&
    !name.contains(':') &&
    !name.split('/').contains('..');

/// Files of a ZIP file, without hidden ones and without a folder around all of them. A file that would
/// be written elsewhere makes the whole ZIP file
/// invalid: BackendException bundle.outside.
Map<String, Uint8List> unzip(Uint8List bytes) {
  final result = <String, Uint8List>{};
  for (final f in ZipDecoder().decodeBytes(bytes)) {
    final name = p.posix.normalize(f.name.replaceAll(r'\', '/'));
    if (!f.isFile) continue;
    if (!_isInside(name)) {
      throw BackendException('bundle.outside', {'file': f.name});
    }
    if (name.split('/').any((x) => x.startsWith('.') || x == '__MACOSX')) {
      continue;
    }
    result[name] = f.content;
  }
  while (result.isNotEmpty) {
    final top = result.keys.first.split('/').first;
    if (!result.keys.every((n) => n.startsWith('$top/'))) break;
    final inner = {
      for (final e in result.entries) e.key.substring(top.length + 1): e.value,
    };
    result
      ..clear()
      ..addAll(inner);
  }
  return result;
}
