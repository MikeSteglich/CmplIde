/// What the app has to know of a model file: the files named in its header and the names used in it.
library;

import 'cmpl_data.dart';

enum FileKind { model, data, xls, other }

FileKind kindOfFile(String name) {
  final n = name.toLowerCase();
  if (n.endsWith('.cmpl')) return FileKind.model;
  if (n.endsWith('.cdat')) return FileKind.data;
  if (n.endsWith('.xdat')) return FileKind.xls;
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
List<CmplName> namesOfModel(String text, Map<String, CmplData> data) {
  final result = <String, CmplName>{};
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
