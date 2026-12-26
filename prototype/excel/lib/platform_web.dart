import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:web/web.dart' as web;

String cmplHome = '';
const isWeb = true;

/// Sends model and CmplData, nothing else, to the test server.
Future<(String, String)> solve(String model, String cmplData) async {
  final r = await web.window
      .fetch('solve'.toJS, web.RequestInit(method: 'POST', body: jsonEncode({'model': model, 'cmplData': cmplData}).toJS))
      .toDart;
  final j = jsonDecode((await r.text().toDart).toDart) as Map<String, dynamic>;
  if (j['solution'] == null) throw Exception(j['output']);
  return (j['solution'] as String, j['output'] as String);
}

Future<Map<String, Uint8List>?> openFiles_() async {
  final l = await openFiles(acceptedTypeGroups: [const XTypeGroup(label: 'CMPL', extensions: ['xdat', 'cmpl', 'xlsx'])]);
  return l.isEmpty ? null : {for (final f in l) f.name: await f.readAsBytes()};
}

Future<String?> saveBytes(String name, Uint8List data) async {
  await XFile.fromData(data, name: name, mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet').saveTo(name);
  return name;
}
