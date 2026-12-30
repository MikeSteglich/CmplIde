import 'package:cmpl_ide/model/element_entry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('entries', () {
    for (final t in ['S set', 'S set[3]', 'a', 'a[S]', 'c[S,D]']) {
      expect('${ElementEntry.parse(t)}', t);
    }
    expect('${ElementEntry.parse(' c [ S , D ] ')}', 'c[S,D]');
    for (final t in ['x[S,D].activity', 'z.name', 'x']) {
      expect('${ElementEntry.parse(t, output: true)}', t);
    }
    for (final t in ['', 'S set[0]', 'a b', 'a[S', 'x[S].activity']) {
      expect(ElementEntry.parse(t), isNull, reason: t);
    }
    expect(ElementEntry.parse('x.quatsch', output: true), isNull);
  });

  test('sets for rows and columns', () {
    const s = (name: 'S', size: 3), d = (name: 'D', size: 4);
    const w = (name: 'W', size: 3), t = (name: 'T', size: 2);
    String fit(List<KnownSet> sets, int r, int c) =>
        fittingSets(sets, r, c).map((f) => f.join(',')).join(' ');
    expect(fit([s, d], 3, 4), 'S,D');
    expect(fit([s, d], 4, 3), 'D,S', reason: 'rows first');
    expect(fit([s, d, w], 3, 4), 'S,D W,D');
    expect(fit([s, d], 1, 4), 'D');
    expect(fit([s, d], 3, 1), 'S');
    expect(fit([s, d], 12, 1), 'S,D D,S', reason: 'below each other');
    expect(fit([s, d], 3, 3), 'S,S');
    expect(fit([s, d], 3, 5), '');
    expect(fit([s, d, t], 6, 4), 'S,T,D T,S,D');
    expect(fittingSets([s, d], 1, 1), [<String>[]]);
    expect(fit(const [], 3, 4), '');
  });

  test('rank of a set', () {
    expect(rankOf(3, 1), 1);
    expect(rankOf(16, 2), 2);
    expect(rankOf(1, 4), 1);
    expect(rankOf(1, 4, single: true), 4);
  });

  test('pasted cells', () {
    expect(pastedCells(' \n'), isEmpty);
    expect(pastedCells('1 2  3'), [
      ['1', '2', '3'],
    ]);
    expect(pastedCells('a b\r\nc\r\n'), [
      ['a b'],
      ['c'],
    ]);
    expect(pastedCells('1\t2\n3\n\n'), [
      ['1', '2'],
      ['3', ''],
    ]);
  });
}
