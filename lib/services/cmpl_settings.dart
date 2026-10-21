import 'dart:io';

import 'package:path/path.dart' as p;

/// Dart port of Coliop's saveCmplTmp()/readCmplTmp(): persists the last used
/// working directory, CmplServer URL and editor font size across restarts in
/// a `.cmpl` file in the user's home directory, in the same 3-line format.
/// The IDE no longer solves on a CmplServer itself (that is done with the cmpl
/// option -url); [url] is only kept so the file format stays unchanged.
class CmplSettings {
  String cwd = '';
  String url = 'http://';
  double editorFontSize = -1;

  static String get _path => p.join(_homeDir, '.cmpl');

  static String get _homeDir {
    if (Platform.isWindows) {
      return Platform.environment['USERPROFILE'] ?? '.';
    }
    return Platform.environment['HOME'] ?? '.';
  }

  Future<bool> load() async {
    final file = File(_path);
    if (!await file.exists()) {
      return false;
    }

    try {
      final lines = (await file.readAsString()).split(RegExp(r'\r\n|\n'));
      if (lines.isNotEmpty) cwd = lines[0];
      if (lines.length > 1) url = lines[1];
      if (lines.length > 2) {
        editorFontSize = double.tryParse(lines[2].trim()) ?? -1;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> save() async {
    final file = File(_path);
    final buffer = StringBuffer()
      ..writeln(cwd)
      ..writeln(url)
      ..writeln(editorFontSize.round());
    await file.writeAsString(buffer.toString());
  }
}
