/// Projects as ZIP files, for the way into the browser and out of it.
library;

import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

/// ending of a bundle: a model with all its files in one ZIP file
const bundleEnding = '.cmplz';
bool isBundle(String name) => name.toLowerCase().endsWith(bundleEnding);

Uint8List zip(Map<String, Uint8List> files) {
  final a = Archive();
  files.forEach((name, bytes) => a.add(ArchiveFile.bytes(name, bytes)));
  return ZipEncoder().encodeBytes(a);
}

/// Files of a ZIP file, without hidden ones and without a folder around all of them.
Map<String, Uint8List> unzip(Uint8List bytes) {
  final result = <String, Uint8List>{};
  for (final f in ZipDecoder().decodeBytes(bytes)) {
    final name = p.posix.normalize(f.name.replaceAll(r'\', '/'));
    if (!f.isFile || p.posix.isAbsolute(name)) continue;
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
