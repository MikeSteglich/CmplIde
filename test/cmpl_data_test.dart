import 'dart:io';

import 'package:cmpl_ide/model/cmpl_data.dart';
import 'package:flutter_test/flutter_test.dart';

/// Values as cmpl reads them: a model writes every set and parameter of the file, one line for each value.
/// Needs CMPLHOME. Further files: CDAT_FILES=folder:folder
Map<String, Object> _byCmpl(String path, CmplData d) {
  final dir = Directory.systemTemp.createTempSync('cdat');
  try {
    File('${dir.path}/d.cdat').writeAsStringSync(d.text);
    final m = StringBuffer('%data d.cdat\npar:\n');
    for (final e in d.elements) {
      final loops = <String>[], keys = <String>[];
      if (e.kind == DataKind.set) {
        keys.addAll([for (var i = 0; i < e.rank; i++) 'zz$i']);
        loops.add(
          '${e.rank == 1 ? 'zz0' : '[${keys.join(',')}]'} in ${e.name}',
        );
      } else if (e.kind == DataKind.indices) {
        keys.addAll([for (var i = 0; i < e.indexRank; i++) 'zz$i']);
        loops.add(
          '${keys.length == 1 ? 'zz0' : '[${keys.join(',')}]'} in defset(${e.name})',
        );
      } else {
        for (final s in e.sets) {
          final k = [for (var i = 0; i < s.rank; i++) 'zz${keys.length + i}'];
          keys.addAll(k);
          loops.add(
            '${k.length == 1 ? k.single : '[${k.join(',')}]'} in ${s.name}',
          );
        }
      }
      final value = e.kind == DataKind.set
          ? '"in"'
          : keys.isEmpty
          ? e.name
          : '${e.name}[${keys.join(',')}]';
      final echo =
          'echo("@${e.name}|"${keys.map((k) => '+$k+"|"').join()}+$value);';
      m.writeln(
        '${loops.map((l) => '{$l: ').join()}$echo${'}' * loops.length}',
      );
    }
    File('${dir.path}/m.cmpl').writeAsStringSync(m.toString());
    final r = Process.runSync('${Platform.environment['CMPLHOME']}/bin/cmpl', [
      'm.cmpl',
    ], workingDirectory: dir.path);
    final out = '${r.stdout}${r.stderr}'.replaceAll('\r\n', '\n');
    if (out.contains('error (module')) {
      fail('$path: ${out.split('\n').firstWhere((l) => l.contains('error'))}');
    }
    return {
      for (final l in out.split('\n'))
        if (l.startsWith('@'))
          l.substring(0, l.lastIndexOf('|')): CmplData.parseValue(
            l.split('|').last,
          ),
    };
  } finally {
    dir.deleteSync(recursive: true);
  }
}

Map<String, Object> _byReader(CmplData d) {
  final r = <String, Object>{};
  for (final e in d.elements) {
    String key(List<Object> t) => ['@${e.name}', ...t.map(showValue)].join('|');
    switch (e.kind) {
      case DataKind.scalar:
        r[key([])] = e.tokens.single.value;
      case DataKind.set:
        for (final t in e.tuples) {
          r[key(t)] = 'in';
        }
      case DataKind.array:
        for (var i = 0; i < e.tokens.length; i++) {
          var rest = i;
          final t = <Object>[];
          for (final s in e.sets.reversed) {
            t.insertAll(0, s.tuples[rest % s.tuples.length]);
            rest ~/= s.tuples.length;
          }
          r[key(t)] = e.tokens[i].value;
        }
      case DataKind.indices:
        if (e.defaultValue != null) {
          var all = <List<Object>>[[]];
          for (final s in e.sets) {
            all = [
              for (final a in all)
                for (final t in s.tuples) [...a, ...t],
            ];
          }
          for (final t in all) {
            r[key(t)] = e.defaultValue!.value;
          }
        }
        for (var i = 0; i < e.rowCount; i++) {
          final row = e.row(i);
          r[key(row.take(e.indexRank).map((t) => t.value).toList())] =
              row.last.value;
        }
    }
  }
  return r;
}

void _compare(String path, String text) {
  final d = CmplData.parse(text);
  expect(
    d.errors.map((e) => '${e.key} ${e.args} line ${e.line}'),
    isEmpty,
    reason: path,
  );
  final a = _byCmpl(path, d), b = _byReader(d);
  expect(
    b.keys.toSet().difference(a.keys.toSet()),
    isEmpty,
    reason: '$path: only read here',
  );
  expect(
    a.keys.toSet().difference(b.keys.toSet()),
    isEmpty,
    reason: '$path: only read by cmpl',
  );
  for (final k in a.keys) {
    final x = a[k]!, y = b[k]!;
    final same = x is num && y is num
        ? (x - y).abs() <= 1e-4 * (1 + y.abs())
        : showValue(x) == showValue(y);
    expect(same, isTrue, reason: '$path $k: cmpl $x, here $y');
  }
}

void main() {
  const text = '''
# comment
%S set < Berlin
   Hamburg
   Leipzig >
%D set < Nord Ost >  rest
%a[S] < 1 2 3 >
%c[S,D] <
   1  2
   # second
   3  4
   5  6
>
%u[S,D] = 0 indices <
   Berlin Nord 5
   Leipzig Ost 6
>
%k < "Hallo Welt" >
''';

  String edit(CmplData d, List<TextEdit>? e) => applyEdits(d.text, e!);

  test('positions, kinds and errors', () {
    final d = CmplData.parse(text);
    expect(d.errors, isEmpty);
    expect(d.elements.map((e) => e.label), [
      'S',
      'D',
      'a[S]',
      'c[S,D]',
      'u[S,D]',
      'k',
    ]);
    expect(d['S']!.tuples.length, 3);
    final c = d['c']!.tokens[2];
    expect((c.value, text.substring(c.start, c.end)), (3, '3'));
    expect(d['k']!.tokens.single.value, 'Hallo Welt');

    String errors(String s) =>
        CmplData.parse(s).errors.map((e) => '${e.key}:${e.line}').join(' ');
    expect(
      errors(
        '%S set < 1..3 >\n%a[S] < 1 2 >\n%b < 1 2 >\n%c[X] < 1 >\n%d < 5 >',
      ),
      'dataTooFew:2 dataOneValue:3 dataUnknownSet:4',
    );
    expect(errors('%S set < 1..3\n'), startsWith('dataEnd'));
    expect(errors('hello\n%S set < 1 7..9 >'), 'dataNoSymbol:1 dataRange:2');
    expect(errors('%S set < 1..3 >\n%a[S] indices < 4 5 >'), 'dataIndex:2');
  });

  test('elements without %', () {
    final plain = text.replaceAll('%', '');
    final d = CmplData.parse(plain), old = CmplData.parse(text);
    expect(d.errors, isEmpty);
    expect(
      d.elements.map((e) => (e.label, e.kind, e.tokens.length, e.items.length)),
      old.elements.map(
        (e) => (e.label, e.kind, e.tokens.length, e.items.length),
      ),
    );
    expect((d.prefix, old.prefix, CmplData.parse('').prefix), ('', '%', ''));
    expect(
      edit(d, d.renameSetToken(d['S']!, 0, d['S']!.items[0].tokens[0], 'X')),
      plain.replaceAll('Berlin', 'X'),
    );

    // names like the words of a head, a head as value and in a comment
    final n = CmplData.parse(
      'set < 1 >\nS set < a\nb "x > y"\n# c < 1 > >\nset\n>\nindices[S] = "<" indices <\na 1 >',
    );
    expect(n.errors, isEmpty);
    expect(n.elements.map((e) => e.label), ['set', 'S', 'indices[S]']);
    expect(n['S']!.tuples.length, 4);

    // a missing > is reported with both lines
    List<Object> errors(String s) => [
      for (final e in CmplData.parse(s).errors) (e.key, e.line, e.args['n']),
    ];
    const missing = ('dataUnclosed', 2, 3);
    expect(errors('S set < 1 2 >\na[S] < 5 6\nb < 7 >\n'), [missing]);
    expect(errors('S set < 1 2 >\n%a[S] < 5 6\n%b < 7 >\n'), [missing]);
    expect(errors('c < 1 >\nS set < x y\nb < 7 >\n'), [missing]);
    expect(errors('Kosten in Euro\nb < 7 >\n'), [('dataNoSymbol', 1, null)]);
  });

  test('changing a value keeps the rest', () {
    final d = CmplData.parse(text);
    expect(
      edit(d, d.setValue(d['c']!.tokens[2], '3,5 x')),
      text.replaceFirst('   3  4', '   "3,5 x"  4'),
    );
    expect(
      edit(d, d.setValue(d['k']!.tokens.single, '7')),
      text.replaceFirst('Hallo Welt', '7'),
    );
    expect(d.setValue(d['k']!.tokens.single, 'a"b\'c'), isNull);
  });

  test('new, removed and renamed elements of a set', () {
    final d = CmplData.parse(text);
    var s = edit(d, d.addSetItem(d['S']!, ['Bad Belzig']));
    var n = CmplData.parse(s);
    expect(n.errors, isEmpty);
    expect(n['S']!.tuples.last, ['Bad Belzig']);
    expect(n['a']!.tokens.map((t) => t.value), [1, 2, 3, 0]);
    expect(s, contains('   5  6\n   0 0\n>'));

    s = edit(d, d.removeSetItem(d['S']!, 1));
    n = CmplData.parse(s);
    expect(n.errors, isEmpty);
    expect(n['c']!.tokens.map((t) => t.value), [1, 2, 5, 6]);
    expect(s, contains('# second'));

    s = edit(d, d.removeSetItem(d['D']!, 0));
    n = CmplData.parse(s);
    expect(n.errors, isEmpty);
    expect(n['c']!.tokens.map((t) => t.value), [2, 4, 6]);
    expect(n['u']!.tokens.map((t) => t.value), ['Leipzig', 'Ost', 6]);

    s = edit(d, d.addSetItem(d['D']!, ['West']));
    n = CmplData.parse(s);
    expect(n.errors, isEmpty);
    expect(n['c']!.tokens.map((t) => t.value), [1, 2, 0, 3, 4, 0, 5, 6, 0]);

    final set = d['S']!;
    s = edit(
      d,
      d.renameSetToken(set, 0, set.items[0].tokens.single, 'Potsdam'),
    );
    expect(s, text.replaceAll('Berlin', 'Potsdam'));
  });

  test('ranges and rows', () {
    final d = CmplData.parse(
      '%T set < 1..3 >\n%a[T] < 4 5 6 >\n%r[T] indices < 1 7\n 3 8 >\n',
    );
    final n = CmplData.parse(edit(d, d.setItemText(d['T']!, 0, '0..4')));
    expect(n.errors, isEmpty);
    expect(n['a']!.tokens.map((t) => t.value), [0, 4, 5, 6, 0]);
    expect(edit(d, d.addRow(d['r']!, ['2', '9'])), contains(' 3 8\n 2 9 >'));
    expect(CmplData.parse(edit(d, d.removeRow(d['r']!, 0)))['r']!.rowCount, 1);
    expect(edit(d, d.removeRow(d['r']!, 1)), contains('< 1 7\n'));
  });

  group(
    'compared with cmpl',
    () {
      final files = <String>['test/data/formats.cdat'];
      for (final dir
          in (Platform.environment['CDAT_FILES'] ?? '')
              .split(':')
              .where((s) => s.isNotEmpty)) {
        files.addAll(
          Directory(dir)
              .listSync(recursive: true)
              .map((f) => f.path)
              .where((f) => f.endsWith('.cdat')),
        );
      }
      for (final f in files) {
        test(f, () => _compare(f, File(f).readAsStringSync()));
      }
      test('without %', () {
        _compare('without %', text.replaceAll('%', ''));
      });
      test('after changes in the table', () {
        final d = CmplData.parse(text);
        _compare('added', edit(d, d.addSetItem(d['D']!, ['5'])));
        _compare('removed', edit(d, d.removeSetItem(d['S']!, 0)));
        _compare(
          'renamed',
          edit(
            d,
            d.renameSetToken(d['S']!, 0, d['S']!.items[0].tokens.single, 'A B'),
          ),
        );
      });
    },
    skip: Platform.environment['CMPLHOME'] == null
        ? 'CMPLHOME is not set'
        : false,
  );
}
