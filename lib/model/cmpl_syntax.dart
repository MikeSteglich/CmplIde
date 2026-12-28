/// Meaning of the words of a model for the colours in the editor: words of the language, functions, and the names of
/// parameters, sets, variables and constraints. The words are those of the scanner and the predefined symbols of CMPL
/// (CMPL_Scanner.l, PredefSymbols.hh, src/Extensions).
///
/// The model is not parsed completely: it may be unfinished while it is typed. A name has the meaning of the section it
/// is defined in, a set is known by its values or by the use after "in".
library;

enum Meaning {
  comment,
  directive,
  text,
  number,

  /// true, inf ...
  value,

  /// words of the language: sections, in, sum, real, set ...
  keyword,
  function,
  parameter,
  set,
  variable,

  /// constraint or objective
  line,

  /// index of a loop, valid in its block only
  loop,
}

const _sections = {
  'par': Meaning.parameter,
  'parameters': Meaning.parameter,
  'var': Meaning.variable,
  'variables': Meaning.variable,
  'obj': Meaning.line,
  'objectives': Meaning.line,
  'con': Meaning.line,
  'constraints': Meaning.line,
};
const _modifiers = {
  ...{'public', 'private', 'local', 'const', 'new', 'extern', 'assert'},
  ...{'declare', 'initial', 'nocond', 'ref', 'ordered'},
  ...{'break', 'continue', 'repeat', 'return'},
};
const _types = {
  ...{'real', 'integer', 'int', 'binary', 'bin', 'string', 'set', 'tuple'},
  ...{'interval', 'indexpart', 'formula', 'container', 'function', 'numeric'},
  ...{'type', 'objecttype'},
};
const _values = {'true', 'false', 'null', 'inf', 'invalid'};

/// sum{ i in S: ... }
const _loops = {'sum', 'and', 'or', 'array'};

/// max and min are words of the language as well: max{ ... } and -> max
const _functions = {
  ...{'max', 'min', 'count', 'len', 'dim', 'def'},
  ...{'valid', 'defset', 'validset', 'rank', 'format', 'echo', 'error'},
  ...{'div', 'mod', 'rand', 'srand', 'readcsv', 'readstdin'},
  ...{'abs', 'ceil', 'floor', 'round', 'exp', 'sqrt', 'ln', 'lg', 'ld'},
  ...{'sin', 'cos', 'tan', 'asin', 'acos', 'atan', 'sinh', 'cosh', 'tanh'},
};

/// for the suggestions while typing
final List<String> cmplWords = [
  ..._sections.keys,
  ..._modifiers,
  ...['in', 'of'],
  ..._types,
  ..._values,
  ..._loops,
  ..._functions,
];

bool _predefined(String w) => _functions.contains(w) || _loops.contains(w);

/// cannot be names in CMPL
bool _reserved(String w) =>
    _modifiers.contains(w) || w == 'in' || w == 'of' || w == 'T';

class Word {
  final int start, end;
  final Meaning meaning;
  const Word(this.start, this.end, this.meaning);
}

final _token = RegExp(
  r'(?<comment>//[^\n]*|#[^\n]*|/\*[\s\S]*?(?:\*/|$))'
  r'|(?<text>"(?:\\"|[^"\n])*"?)'
  r'|(?<name>[@\\`]?[A-Za-z_$]\w*)'
  r'|(?<points>\.\.)'
  r'|(?<number>(?:\d+(?:\.\d+)?|\.\d+)(?:[eE][+-]?\d+)?)'
  r'|(?<sign>::=|:=|\+=|-=|\*=|/=|[^\s\w])',
);
final _directive = RegExp(r'[ \t]*(%\w+)([^\n]*)');

class _Part {
  final int start, end;
  final String kind, text;
  _Part(this.start, this.end, this.kind, this.text);
}

/// block in braces, or the whole model
class _Block {
  Meaning section;

  /// before the colon of { i in S: ... }
  bool header;
  final Set<String> indices = {};
  _Block(this.section, this.header);
}

class ModelSyntax {
  /// names defined in the model
  final Map<String, Meaning> names = {};

  /// coloured parts in the order of the text; what is missing has no meaning of its own
  final List<Word> words = [];

  /// [others]: names of the data files and of included models
  ModelSyntax(String text, [Map<String, Meaning> others = const {}]) {
    final parts = _split(text);
    _define(parts, others);
    final all = {...others, ...names};
    _colour(parts, all);
  }

  List<_Part> _split(String text) {
    final parts = <_Part>[];
    var pos = 0, lineStart = true;
    while (pos < text.length) {
      if (lineStart) {
        if (_directive.matchAsPrefix(text, pos) case final m?) {
          final at = m.end - m[2]!.length;
          words.add(Word(at - m[1]!.length, at, Meaning.directive));
          _ofDirective(m[1]!, m[2]!, at);
          pos = m.end;
          lineStart = false;
          continue;
        }
      }
      final c = text.codeUnitAt(pos);
      if (c == 10) {
        lineStart = true;
        pos++;
        continue;
      }
      if (c <= 32) {
        pos++;
        continue;
      }
      lineStart = false;
      final m = _token.matchAsPrefix(text, pos) as RegExpMatch?;
      if (m == null) {
        pos++;
        continue;
      }
      final kind = m.groupNames.firstWhere((g) => m.namedGroup(g) != null);
      if (kind == 'comment') {
        words.add(Word(pos, m.end, Meaning.comment));
      } else {
        parts.add(_Part(pos, m.end, kind, m[0]!));
      }
      pos = m.end;
    }
    return parts;
  }

  /// the file, the names after the colon and a comment
  void _ofDirective(String name, String rest, int at) {
    var end = rest.length;
    final comment = RegExp(r'"[^"]*"|(#|//)').allMatches(rest);
    for (final m in comment) {
      if (m[1] == null) continue;
      words.add(Word(at + m.start, at + end, Meaning.comment));
      end = m.start;
      break;
    }
    final body = rest.substring(0, end);
    if (name == '%display') {
      for (final n in RegExp(r'[A-Za-z_$]\w*').allMatches(body)) {
        if (_sections.containsKey(n[0])) {
          words.add(Word(at + n.start, at + n.end, Meaning.keyword));
        } else {
          _listed.add(_Part(at + n.start, at + n.end, 'name', n[0]!));
        }
      }
    }
    if (!const {'%data', '%xlsdata', '%include'}.contains(name)) return;
    final m = RegExp(
      r'''\s*("[^"]*"?|'[^']*'?|[^\s:]+)?''',
    ).matchAsPrefix(body)!;
    if (m[1] case final file?) {
      words.add(Word(at + m.end - file.length, at + m.end, Meaning.text));
    }
    for (final n in RegExp(
      r'([A-Za-z_$]\w*)(\s+set\b)?',
    ).allMatches(body, m.end)) {
      final start = at + n.start, stop = start + n[1]!.length;
      _listed.add(_Part(start, stop, 'name', n[1]!));
      if (n[2] != null) {
        words.add(Word(at + n.end - 3, at + n.end, Meaning.keyword));
        names[n[1]!] = Meaning.set;
      }
    }
  }

  /// names in a line with %data or %display
  final List<_Part> _listed = [];

  static String _plain(String name) =>
      name.startsWith(RegExp(r'[@\\`]')) ? name.substring(1) : name;

  static const _assign = {':=', '::=', '+=', '-=', '*=', '/='};

  /// goes over the blocks and statements: [names] and the indices of every block
  void _define(List<_Part> parts, Map<String, Meaning> others) {
    final blocks = [_Block(Meaning.parameter, false)];
    var section = Meaning.parameter, depth = 0;
    Meaning? statement; // section of this statement only
    var start = true; // names may be defined here
    var open = <String>[]; // names before := or :
    final depths = <int>[];

    String at(int i) => i >= 0 && i < parts.length ? parts[i].text : '';
    void begin() {
      start = true;
      open = [];
      statement = null;
      _defined = false;
    }

    for (var i = 0; i < parts.length; i++) {
      final part = parts[i], t = part.text, block = blocks.last;
      if (part.kind == 'name') {
        final n = _plain(t);
        if (t.startsWith('`')) {
          names.putIfAbsent(n, () => Meaning.line);
          start = false;
        } else if (n == 'in') {
          // { i in S: ...}, { [i,j] in A: ...}
          if (block.header && depth == 0) {
            if (at(i - 1) == ']') {
              for (var k = i - 2; k >= 0 && at(k) != '['; k--) {
                if (parts[k].kind == 'name') block.indices.add(_plain(at(k)));
              }
            } else if (i > 0 && parts[i - 1].kind == 'name') {
              block.indices.add(_plain(at(i - 1)));
            }
          }
          if (i + 1 < parts.length && parts[i + 1].kind == 'name') {
            final s = at(i + 1), next = at(i + 2);
            if (!_reserved(s) &&
                !_types.contains(s) &&
                !_predefined(s) &&
                !const {'(', '.', '..', '+', '-', '*', '/'}.contains(next)) {
              _used.add(s);
            }
          }
          start = false;
        } else if (_sections[t] case final s? when depth == 0 && start) {
          if (at(i + 1) == ':') {
            section = blocks.last.section = s;
            i++;
            begin();
          } else {
            statement = s;
          }
        } else if (_modifiers.contains(n)) {
          // stays at the start of the statement
        } else if (start && depth == 0) {
          if (at(i - 1) != '.') open.add(n);
          start = false;
        } else if (depth == 0) {
          open = [];
        }
        continue;
      }
      switch (t) {
        case '{':
          // name { i in S: ... } names the lines of the block
          final of = statement ?? section;
          if (of == Meaning.line && depth == 0) {
            for (final n in open) {
              if (!_predefined(n)) {
                names.putIfAbsent(n, () => Meaning.line);
              }
            }
          }
          blocks.add(_Block(statement ?? section, true));
          depths.add(depth);
          section = blocks.last.section;
          depth = 0;
          begin();
        case '}':
          if (blocks.length > 1) {
            blocks.removeLast();
            depth = depths.removeLast();
            section = blocks.last.section;
          }
          begin();
        case '|':
          if (blocks.length > 1) block.header = true;
          begin();
        case ';':
          depth = 0;
          begin();
        case '(' || '[':
          if (t == '(' || i > 0 && parts[i - 1].kind != 'name') {
            if (depth == 0) open = [];
          }
          depth++;
        case ')' || ']':
          if (depth > 0) depth--;
        case ',' when depth == 0:
          // x, y: real   and   x: real, y: int
          start = true;
          if (_defined) open = [];
          _defined = false;
        case ':' when depth == 0:
          if (block.header) {
            block.header = false;
          } else {
            final kind = statement ?? section;
            for (final n in open) {
              final set = kind == Meaning.parameter && at(i + 1) == 'set';
              names.putIfAbsent(n, () => set ? Meaning.set : kind);
            }
            if (open.isNotEmpty) {
              open = [];
              _defined = true;
              start = false;
              continue;
            }
          }
          begin();
        default:
          if (_assign.contains(t) && depth == 0) {
            for (final n in open) {
              if (block.header) {
                block.indices.add(n);
              } else {
                final kind = statement ?? section;
                names.putIfAbsent(
                  n,
                  () => kind == Meaning.variable
                      ? kind
                      : _isSet(parts, i + 1)
                      ? Meaning.set
                      : at(i + 1) == '&' && at(i + 2) != '&'
                      ? Meaning.function
                      : Meaning.parameter,
                );
              }
            }
            open = [];
          } else if (depth == 0) {
            open = [];
          }
          start = false;
      }
    }
    // only used so far, for example a set of a data file that is not there yet
    for (final n in _used) {
      final now = names[n] ?? others[n];
      if (now == null || names[n] == Meaning.parameter) {
        if (!_indexNames(parts).contains(n)) names[n] = Meaning.set;
      }
    }
  }

  bool _defined = false;
  final Set<String> _used = {};

  Set<String>? _indices;
  Set<String> _indexNames(List<_Part> parts) => _indices ??= {
    for (var i = 1; i < parts.length; i++)
      if (parts[i].text == 'in' && parts[i - 1].kind == 'name')
        _plain(parts[i - 1].text),
  };

  /// whether the value from [i] on is a set: set(...), 1..n, 1(1)n, [1..n], defset(...)
  static bool _isSet(List<_Part> parts, int i) {
    if (i >= parts.length) return false;
    final first = parts[i].text;
    if (first == 'set' || first == 'defset') return true;
    var depth = 0;
    final bracket = first == '[';
    for (var k = i; k < parts.length && k < i + 60; k++) {
      final p = parts[k];
      if (p.text == ';' || p.text == '{' || p.text == '}') return false;
      if (p.kind == 'points') return depth == 0 || bracket && depth == 1;
      if (p.text == '(' || p.text == '[') depth++;
      if (p.text == ')' || p.text == ']') depth--;
      if (depth < 0 || bracket && depth == 0) return false;
      // 1(1)n
      if (p.text == '(' &&
          depth == 1 &&
          k > i &&
          parts[k - 1].kind == 'number') {
        return true;
      }
    }
    return false;
  }

  void _colour(List<_Part> parts, Map<String, Meaning> all) {
    for (final p in _listed) {
      if (all[p.text] case final m?) words.add(Word(p.start, p.end, m));
    }
    // indices of the blocks around a word; those of a header are known before its end
    final blocks = <Set<String>>[{}];
    for (var i = 0; i < parts.length; i++) {
      final p = parts[i];
      if (p.text == '{') blocks.add(_headerIndices(parts, i + 1));
      if (p.text == '}' && blocks.length > 1) blocks.removeLast();
      if (p.text == '|' && blocks.length > 1) {
        blocks.last = _headerIndices(parts, i + 1);
      }
      final Meaning? m = switch (p.kind) {
        'text' => Meaning.text,
        'number' => Meaning.number,
        'name' => _meaning(parts, i, all, blocks),
        _ => null,
      };
      if (m != null) words.add(Word(p.start, p.end, m));
    }
    words.sort((a, b) => a.start.compareTo(b.start));
  }

  static Set<String> _headerIndices(List<_Part> parts, int from) {
    final result = <String>{};
    var depth = 0;
    for (var i = from; i < parts.length; i++) {
      final t = parts[i].text;
      if (t == '(' || t == '[') depth++;
      if (t == ')' || t == ']') depth--;
      if (depth < 0 || const {'{', '}', ';'}.contains(t)) return {};
      if (depth > 0) continue;
      if (t == ':') return result;
      if (t == 'in' || _assign.contains(t)) {
        if (parts[i - 1].kind == 'name') {
          result.add(_plain(parts[i - 1].text));
        } else if (parts[i - 1].text == ']') {
          for (var k = i - 2; k >= from && parts[k].text != '['; k--) {
            if (parts[k].kind == 'name') result.add(_plain(parts[k].text));
          }
        }
      }
    }
    return {};
  }

  static Meaning? _meaning(
    List<_Part> parts,
    int i,
    Map<String, Meaning> all,
    List<Set<String>> blocks,
  ) {
    final t = parts[i].text, n = _plain(t);
    final next = i + 1 < parts.length ? parts[i + 1].text : '';
    if (i > 0 && parts[i - 1].text == '.') {
      // sos.sos1(...), x.activity
      return next == '(' ? Meaning.function : Meaning.parameter;
    }
    if (t == n) {
      if (_reserved(n)) return Meaning.keyword;
    }
    if (t.startsWith('`')) return Meaning.line;
    if (blocks.any((b) => b.contains(n))) return Meaning.loop;
    if (n.startsWith(r'$')) return Meaning.keyword;
    if (t == n &&
        _sections.containsKey(n) &&
        (next == ':' || !all.containsKey(n))) {
      return Meaning.keyword;
    }
    if (all[n] case final m?) return m;
    if (n == 'default' && next == ':') return Meaning.keyword;
    if (_types.contains(n)) return Meaning.keyword;
    if (_values.contains(n)) return Meaning.value;
    if (_loops.contains(n) || (n == 'max' || n == 'min') && next != '(') {
      return Meaning.keyword;
    }
    if (_functions.contains(n) || next == '(' || next == '.') {
      return Meaning.function;
    }
    return null;
  }
}
