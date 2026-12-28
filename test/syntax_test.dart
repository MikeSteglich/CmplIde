import 'package:cmpl_ide/model/cmpl_syntax.dart';
import 'package:cmpl_ide/ui/editor_view.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_highlight/re_highlight.dart';

/// Colours of the words in a model.
void main() {
  /// the word at the mark | has this meaning
  Meaning? at(String marked, [Map<String, Meaning> others = const {}]) {
    final pos = marked.indexOf('^');
    final text = marked.replaceFirst('^', '');
    for (final w in ModelSyntax(text, others).words) {
      if (w.start <= pos && pos < w.end) return w.meaning;
    }
    return null;
  }

  test('words of the language, types, functions and values', () {
    expect(at('^variables:\n x: real;'), Meaning.keyword);
    expect(at('^declare x := 1;'), Meaning.keyword);
    expect(at('a := b^[]T * c[];'), isNull);
    expect(at('a := b[]^T * c[];'), Meaning.keyword);
    expect(at('var: x: ^binary;'), Meaning.keyword);
    expect(at('a := ^sqrt(2);'), Meaning.function);
    expect(at('a := ^sum{ i in 1..3: i };'), Meaning.keyword);
    expect(at('a := ^max{ i in 1..3: i };'), Meaning.keyword);
    expect(at('a := ^max(1, 2);'), Meaning.function);
    expect(at('obj: x -> ^max;'), Meaning.keyword);
    expect(at('a := ^set(1, 2);'), Meaning.keyword);
    expect(at('var: sos.^sos1(a, b);'), Meaning.function);
    expect(at('a := ^inf;'), Meaning.value);
    expect(at('a := 1^..3;'), isNull);
    expect(at('a := 1..^3;'), Meaning.number);
    expect(at('a := "x # ^y";'), Meaning.text);
    expect(at('/* a\n ^b */ c := 1;'), Meaning.comment);
  });

  test('names by the section', () {
    const model = '''
par:
  S := set("a", "b");
  T1 := 1..3;
  c[S] := (1, 2);
  f := &{ \$arg * 2 };
var:
  x[S]: real[0..];
  u, v: binary;
  { i in S: y[i]: integer; }
obj:
  cost: sum{ i in S: c[i] * x[i] } -> min;
con:
  { i in S: { c[i] > 1: big[i]: x[i] <= 5; } }
  named { i in S: x[i] >= 0; }
  sum{ i in S: x[i] } >= 1;
''';
    expect(ModelSyntax(model).names, {
      'S': Meaning.set,
      'T1': Meaning.set,
      'c': Meaning.parameter,
      'f': Meaning.function,
      'x': Meaning.variable,
      'u': Meaning.variable,
      'v': Meaning.variable,
      'y': Meaning.variable,
      'cost': Meaning.line,
      'big': Meaning.line,
      'named': Meaning.line,
    });
  });

  test('an index only counts in its block', () {
    const model = 'par:\n i := 5;\n a := sum{ i in 1..3: i };\n b := i;';
    final loops = [
      for (final w in ModelSyntax(model).words)
        if (w.meaning == Meaning.loop)
          model.substring(0, w.start).split('\n').length,
    ];
    expect(loops, [3, 3]);
    expect(at('{ [i,j] in A: x[i,^j] := 1; }'), Meaning.loop);
  });

  test('names of the data files', () {
    const others = {'c': Meaning.parameter, 'S': Meaning.set};
    expect(at('%data a.cdat : ^S set, c[S]', others), Meaning.set);
    expect(at('%data ^a.cdat : S set, c[S]', others), Meaning.text);
    expect(at('%data\nobj: ^c[] * x[] -> max;', others), Meaning.parameter);
    // the data file is not there yet
    expect(at('{ i in ^S: x[i] := 1; }'), Meaning.set);
    // the model's own names come first
    expect(at('var: ^c: real;', others), Meaning.variable);
  });

  test('data files with the same meanings', () {
    List<(String, String)> parts(Mode language, String text) {
      final h = Highlight()..registerLanguage('x', language);
      final r = TextSpanRenderer(null, {
        for (final m in Meaning.values) m.name: TextStyle(fontFamily: m.name),
      });
      h.highlight(code: text, language: 'x').render(r);
      final result = <(String, String)>[];
      void walk(InlineSpan s, String of) {
        if (s is! TextSpan) return;
        final now = s.style?.fontFamily ?? of;
        if (s.text case final x? when now.isNotEmpty)
          result.add((now, x.trim()));
        for (final c in s.children ?? const <InlineSpan>[]) {
          walk(c, now);
        }
      }

      walk(r.span!, '');
      return result;
    }

    const cdat = '# S\n%S set < a "b c" >\n%c[S] < 1 2.5 >\n%d < 7 >\n';
    expect(parts(cdatLanguage, cdat), [
      ('comment', '# S'),
      ('set', '%S'),
      ('keyword', 'set'),
      ('text', '"b c"'),
      ('parameter', '%c'),
      ('set', 'S'),
      ('number', '1'),
      ('number', '2.5'),
      ('parameter', '%d'),
      ('number', '7'),
    ]);
    const xdat =
        '@source\n%file < a.xlsx >\n@input\n%S set < B3:B5 >\n%c[S] < C3:C5 >\n';
    expect(parts(xdatLanguage, xdat).where((p) => p.$1 != 'number'), [
      ('directive', '@source'),
      ('directive', '%file'),
      ('directive', '@input'),
      ('set', '%S'),
      ('keyword', 'set'),
      ('parameter', '%c'),
      ('set', 'S'),
    ]);
  });

  test('unfinished models and a long one', () {
    for (final t in [
      '{',
      '}',
      '{ i in',
      '"',
      '/*',
      'x[',
      '%data',
      '%',
      '::=',
      '{ |',
      ')]}',
    ]) {
      ModelSyntax(t);
    }
    final long = 'con:\n${'{ i in S: r[i]: 2 * x[i] <= b[i]; }\n' * 5000}';
    final watch = Stopwatch()..start();
    expect(ModelSyntax(long).words.length, greaterThan(40000));
    expect(watch.elapsedMilliseconds, lessThan(1500));
    // ignore: avoid_print
    print('5000 lines: ${watch.elapsedMilliseconds} ms');
  });
}
