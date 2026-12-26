import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:path/path.dart' as p;

const _home = String.fromEnvironment('CMPL_HOME');
String cmplHome = Platform.environment['CMPL_HOME'] ?? _home;
const isWeb = false;

/// Runs cmpl directly, without start script and Python. Returns CmplSolution and output.
Future<(String, String)> solve(String model, String cmplData) async {
  final exe = p.join(cmplHome, 'bin', Platform.isWindows ? 'cmpl.exe' : 'cmpl');
  if (cmplHome.isEmpty || !File(exe).existsSync()) throw Exception('cmpl wurde nicht gefunden: "$exe". Bitte CMPL_HOME setzen.');
  final dir = await Directory.systemTemp.createTemp('cmpl_prototype_');
  try {
    await File(p.join(dir.path, 'model.cmpl')).writeAsString(prepareModel(model));
    await File(p.join(dir.path, 'model.cdat')).writeAsString(cmplData);
    final r = await Process.run(exe, ['model.cmpl', '-solver', 'highs', '-solution', 'model.csol'],
        workingDirectory: dir.path, environment: {'CMPLHOME': '$cmplHome${p.separator}'});
    final out = '${r.stdout}${r.stderr}', sol = File(p.join(dir.path, 'model.csol'));
    if (!sol.existsSync()) throw Exception(out.trim());
    return (await sol.readAsString(), out);
  } finally {
    await dir.delete(recursive: true);
  }
}

String prepareModel(String m) =>
    m.replaceAll(RegExp(r'^[ \t]*%solver.*$', multiLine: true), '').replaceFirst(RegExp(r'^[ \t]*%xlsdata', multiLine: true), '%data');

Future<Map<String, Uint8List>?> openFiles_() async {
  final f = await openFile(acceptedTypeGroups: [const XTypeGroup(label: 'XlsData', extensions: ['xdat'])]);
  return f == null ? null : filesBeside(f.path);
}

/// The .xdat file, the model of the same name and the Excel files of the folder.
Map<String, Uint8List> filesBeside(String xdat) {
  final r = {p.basename(xdat): File(xdat).readAsBytesSync()};
  final model = '${p.withoutExtension(xdat)}.cmpl', dir = p.dirname(xdat);
  if (File(model).existsSync()) r[p.basename(model)] = File(model).readAsBytesSync();
  for (final f in Directory(dir).listSync().whereType<File>()) {
    final n = p.basename(f.path);
    if (n.toLowerCase().endsWith('.xlsx') && !n.startsWith('~\$')) r[n] = f.readAsBytesSync();
  }
  return r;
}

Future<String?> saveBytes(String name, Uint8List data) async {
  final l = await getSaveLocation(suggestedName: name);
  if (l == null) return null;
  await File(l.path).writeAsBytes(data);
  return l.path;
}
