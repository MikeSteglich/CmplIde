/// What the app has to know of a model file: the files named in its header and the names used in it.
library;

import 'package:path/path.dart' as p;

import 'cmpl_data.dart';

enum FileKind { model, data, xls, excel, other }

FileKind kindOfFile(String name) {
  final n = name.toLowerCase();
  if (n.endsWith('.cmpl')) return FileKind.model;
  if (n.endsWith('.cdat')) return FileKind.data;
  if (n.endsWith('.xdat')) return FileKind.xls;
  // ~$ is the mark of Excel for an open file
  if (n.endsWith('.xlsx') && !n.startsWith(r'~$')) return FileKind.excel;
  return FileKind.other;
}

final _header = RegExp(
  r'''^[ \t]*%(data|xlsdata|include)\b[ \t]*("[^"\n]*"|'[^'\n]*'|[^\s:"']*)''',
  multiLine: true,
);

/// text of a model with blanks in place of the comments, the positions stay
String withoutComments(String text) => text.replaceAllMapped(
  RegExp(r'"[^"\n]*"|/\*[\s\S]*?(\*/|$)|//[^\n]*|#[^\n]*'),
  (m) =>
      m[0]!.startsWith('"') ? m[0]! : m[0]!.replaceAll(RegExp(r'[^\n]'), ' '),
);

/// Files named by %data, %xlsdata and %include in [text] of the model [modelName] - as written there; without a name
/// the data file has the name of the model.
List<String> filesOfModel(String modelName, String text) {
  final dot = modelName.toLowerCase().lastIndexOf('.cmpl');
  final base = dot < 0 ? modelName : modelName.substring(0, dot);
  final result = <String>[];
  for (final m in _header.allMatches(withoutComments(text))) {
    var name = m[2]!.replaceAll(RegExp('["\']'), '').trim();
    if (name.isEmpty) {
      if (m[1] == 'include') continue;
      name = '$base.${m[1] == 'data' ? 'cdat' : 'xdat'}';
    }
    if (!result.contains(name)) result.add(name);
  }
  return result;
}

/// Whether [text] of the model [modelName] uses [file] only because it has the name of the model.
bool namedByModel(String modelName, String text, String file) =>
    _header
        .allMatches(withoutComments(text))
        .any((m) => m[1] != 'include' && m[2]!.isEmpty) &&
    filesOfModel(modelName, '%data\n%xlsdata\n').contains(file) &&
    !_header
        .allMatches(withoutComments(text))
        .any((m) => m[2]!.replaceAll(RegExp('["\']'), '').trim() == file);

String _written(String name) =>
    RegExp(r'''^[^\s:"'#/]+$''').hasMatch(name) ? name : '"$name"';

/// The model with [to] in place of the file [from].
String renameFile(String modelName, String text, String from, String to) {
  final o = StringBuffer();
  var end = 0;
  for (final m in _header.allMatches(withoutComments(text))) {
    if (!filesOfModel(modelName, m[0]!).contains(from)) continue;
    final head = text.substring(end, m.end - m[2]!.length);
    o
      ..write(head)
      ..write(m[2]!.isEmpty && !head.endsWith(' ') ? ' ' : '')
      ..write(_written(to))
      ..write(m[2]!.isEmpty && text.startsWith(':', m.end) ? ' ' : '');
    end = m.end;
  }
  o.write(text.substring(end));
  return o.toString();
}

/// Whether [name] in a model leads out of its folder, on every system.
bool isOutside(String name) {
  final n = name.replaceAll(r'\', '/');
  return p.posix.isAbsolute(n) ||
      RegExp('^[A-Za-z]:').hasMatch(n) ||
      p.posix.normalize(n).split('/').first == '..';
}

final _workbook = RegExp(
  r'^([ \t]*%?file\s*<\s*)([^>\n]*?)\s*>',
  multiLine: true,
);

/// Name of the Excel file in the text of an XlsData file, null if there is none.
String? workbookOf(String xdat) => _workbook.firstMatch(xdat)?[2];

/// The XlsData file with the Excel file [name].
String renameWorkbook(String xdat, String name) =>
    xdat.replaceFirstMapped(_workbook, (m) => '${m[1]}$name >');

/// Whether [line] of an XlsData file starts the section [name], any section without a name: @input or input alone in
/// the line. An entry always has a <.
bool startsSection(String line, [String? name]) {
  final l = line.trim();
  return name == null
      ? l.startsWith('@') || const ['source', 'input', 'output'].contains(l)
      : l.startsWith('@$name') || l == name;
}

/// The model with %data in place of %xlsdata: cmpl gets the values as CmplData under the name of the XlsData file.
String xlsDataAsData(String modelName, String text) {
  final o = StringBuffer();
  var end = 0;
  for (final m in _header.allMatches(withoutComments(text))) {
    if (m[1] != 'xlsdata') continue;
    final name = m[2]!.isEmpty
        ? '"${modelName.replaceFirst(RegExp(r'\.cmpl$', caseSensitive: false), '')}.xdat"'
        : text.substring(m.end - m[2]!.length, m.end);
    o
      ..write(text.substring(end, m.start))
      ..write('%data $name');
    end = m.end;
  }
  o.write(text.substring(end));
  return o.toString();
}

/// The model with other names of its data files.
String renameData(String text, String Function(String name) rename) {
  final o = StringBuffer();
  var end = 0;
  for (final m in _header.allMatches(withoutComments(text))) {
    final name = m[2]!.replaceAll(RegExp('["\']'), '').trim();
    if (m[1] != 'data' || name.isEmpty || rename(name) == name) continue;
    o
      ..write(text.substring(end, m.end - m[2]!.length))
      ..write('"${rename(name)}"');
    end = m.end;
  }
  o.write(text.substring(end));
  return o.toString();
}

/// Name with its origin, for the suggestions while typing.
class CmplName {
  final String name;
  final String kind; // set, parameter, name, keyword
  final String origin; // file name, empty in the model itself
  const CmplName(this.name, this.kind, this.origin);
}

const cmplKeywords = [
  ...['var', 'obj', 'con', 'par'],
  ...[
    'real',
    'integer',
    'binary',
    'string',
    'set',
    'sum',
    'max',
    'min',
    'in',
    'of',
    'len',
    'defset',
    'type',
    'echo',
  ],
  ...[
    'default',
    'break',
    'continue',
    'repeat',
    'return',
    'div',
    'mod',
    'format',
    'ordered',
    'count',
    'prod',
  ],
  ...[
    'true',
    'false',
    'null',
    'inf',
    'initial',
    'extern',
    'local',
    'const',
    'assert',
    'error',
    'exp',
    'sqrt',
    'abs',
  ],
];

final _defined = RegExp(
  r'(?:^|[{;:|,])\s*([A-Za-z_]\w*)\s*(?:\[[^\]\n]*\])?\s*(?::=|:|\s+in\b)',
  multiLine: true,
);

/// names defined in the model and in its data files [data]: file name and content
List<CmplName> namesOfModel(
  String text,
  Map<String, CmplData> data, [
  Map<String, String> xls = const {},
]) {
  final result = <String, CmplName>{};
  xls.forEach((file, xdat) {
    for (final m
        in RegExp(
          r'^[ \t]*%?([A-Za-z_]\w*)\s*(\[[^\]\n]*\])?(\s+set\b[^<\n]*)?\s*<',
          multiLine: true,
        ).allMatches(
          xdat
              .split(RegExp(r'^[ \t]*(@output|output\s*$)', multiLine: true))
              .first,
        )) {
      if (m[1] == 'file' || m[1] == 'sheet') continue;
      result[m[1]!] = CmplName(m[1]!, m[3] == null ? 'parameter' : 'set', file);
    }
  });
  data.forEach((file, d) {
    for (final e in d.elements) {
      result[e.name] = CmplName(
        e.name,
        e.kind == DataKind.set ? 'set' : 'parameter',
        file,
      );
    }
  });
  for (final m in _defined.allMatches(withoutComments(text))) {
    final n = m[1]!;
    if (!cmplKeywords.contains(n)) {
      result.putIfAbsent(n, () => CmplName(n, 'name', ''));
    }
  }
  return result.values.toList()
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
}
