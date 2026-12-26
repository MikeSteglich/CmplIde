/// Files of a project folder. In the browser there is no folder; a store for it follows with the web version.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'files_stub.dart' if (dart.library.io) 'files_io.dart' as impl;

/// Text of a file with what is needed to write it back the way it was.
class FileText {
  final String text; // line ends are \n
  final bool latin1;
  final bool crlf;
  final bool bom;
  const FileText(
    this.text, {
    this.latin1 = false,
    this.crlf = false,
    this.bom = false,
  });

  factory FileText.decode(List<int> bytes) {
    final bom =
        bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF;
    String s;
    var isLatin1 = false;
    try {
      s = utf8.decode(bom ? bytes.sublist(3) : bytes);
    } on FormatException {
      s = const Latin1Codec().decode(bytes);
      isLatin1 = true;
    }
    final crlf = s.contains('\r\n');
    return FileText(
      s.replaceAll('\r\n', '\n').replaceAll('\r', '\n'),
      latin1: isLatin1,
      crlf: crlf,
      bom: bom,
    );
  }

  /// bytes of [text] in the form of this file; a text that does not fit into latin1 becomes UTF-8
  List<int> encode(String text) {
    final s = crlf ? text.replaceAll('\n', '\r\n') : text;
    if (latin1 && s.codeUnits.every((c) => c < 256)) {
      return const Latin1Codec().encode(s);
    }
    return [
      if (bom) ...[0xEF, 0xBB, 0xBF],
      ...utf8.encode(s),
    ];
  }
}

abstract class ProjectFiles {
  /// names of the files in the folder, without subfolders and hidden files
  Future<List<String>> list(String dir);

  Future<bool> exists(String dir, String name);
  Future<FileText> read(String dir, String name);
  Future<Uint8List> readBytes(String dir, String name);

  /// writes the whole file or leaves the old one
  Future<void> write(String dir, String name, List<int> bytes);

  /// last change, to notice changes by other programs
  Future<DateTime?> modified(String dir, String name);
}

ProjectFiles createFiles() => impl.createFiles();
