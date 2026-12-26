import 'dart:io';
import 'dart:typed_data';

import 'package:cmpl_excel_prototype/formula.dart';
import 'package:cmpl_excel_prototype/workbook.dart';
import 'package:cmpl_excel_prototype/xlsdata.dart';
import 'package:flutter_test/flutter_test.dart';

CellKey t(int row, int col) => ('Transport', row, col);

void main() {
  Uint8List example() => File('example/Beispiel.xlsx').readAsBytesSync();

  test('formula text', () {
    expect(normalize('sum(a1,\$b\$2)&"sum(a1)"&\'a1 b\'!c3'), 'SUM(A1,\$B\$2)&"sum(a1)"&\'a1 b\'!C3');
    expect(toFile('RANK.EQ(A1,B1:B3)+SUM(A1)+STDEV.S(A1:A3)'), '_xlfn.RANK.EQ(A1,B1:B3)+SUM(A1)+_xlfn.STDEV.S(A1:A3)');
    expect(fromFile('(_xlfn.RANK.EQ(A1,B1:B3))'), 'RANK.EQ(A1,B1:B3)');
    expect(fromFile('(A1+B1)*(A2+B2)'), '(A1+B1)*(A2+B2)');
    expect(expectsReference('=SUM(', 5), isTrue);
    expect(expectsReference('=A1', 3), isFalse);
    expect(expectsReference('="a(', 4), isFalse);
    expect(expectsReference('12+', 3), isFalse);
    expect(reference(t(3, 2), t(1, 1), 'Transport'), 'A1:B3');
    expect(reference(('Blatt 2', 1, 1), ('Blatt 2', 1, 1), 'Transport'), "'Blatt 2'!A1");
  });

  test('enter, replace and delete formulas, save and open again', () async {
    final lib = await XlsDataLib.load();
    var w = Workbook(example());
    w.edit(t(20, 1), '=sum(b4:c4)');
    expect(w.formula(t(20, 1)), 'SUM(B4:C4)');
    expect(w.text(t(20, 1)), '14');
    w.edit(t(21, 1), '=rank.eq(F4,F4:F6)');
    w.edit(t(22, 1), '=IF(B4>1,"viel","wenig")');
    w.edit(t(23, 1), '=1/0');
    w.edit(t(24, 1), '=A20*2');
    w.edit(t(15, 2), '99'); // formula replaced by a number
    final other = {for (final c in [2, 3, 4, 5]) c: (w.formula(t(13, c)), w.text(t(13, c)))};
    expect(w.clear([t(17, 2), t(30, 9)]), 1);
    expect(() => w.edit(t(20, 1), '=SUM(B4'), throwsA(isA<XlsDataException>()));
    expect(() => w.edit(t(20, 1), '=SUMME(B4;C4)'), throwsA(isA<XlsDataException>()));
    expect(w.formula(t(20, 1)), 'SUM(B4:C4)');
    final data = w.save(lib);
    w.saved(data);
    w.edit(t(24, 1), '=A20*3'); // a second save after the first
    w = Workbook(w.save(lib));
    expect(w.text(t(20, 1)), '14');
    expect(w.formula(t(21, 1)), 'RANK.EQ(F4,F4:F6)');
    expect(w.text(t(22, 1)), 'viel');
    expect(w.isError(t(23, 1)), isTrue);
    expect(w.text(t(24, 1)), '42');
    expect((w.formula(t(15, 2)), w.raw(t(15, 2))), (null, '99'));
    expect(w.raw(t(17, 2)), '');
    other.forEach((c, v) => expect((w.formula(t(13, c)), w.text(t(13, c))), v));
    File('build/Formeln-neu.xlsx').writeAsBytesSync(data);
  });

  // workbooks from Excel with shared formulas: FORMULA_FILES=a.xlsx,b.xlsx
  final files = Platform.environment['FORMULA_FILES'];
  test('replace the first cell of every formula area', () async {
    final lib = await XlsDataLib.load();
    for (final f in files!.split(',')) {
      final bytes = File(f).readAsBytesSync(), w = Workbook(bytes), before = Workbook(bytes);
      final all = <CellKey>[
        for (final s in w.sheets)
          for (var r = 1; r <= w.rows(s); r++)
            for (var c = 1; c <= w.cols(s); c++)
              if (w.formula((s, r, c)) != null) (s, r, c)
      ];
      final first = all.where((k) => w.formula((k.$1, k.$2 - 1 < 1 ? 1 : k.$2 - 1, k.$3)) == null && w.formula((k.$1, k.$2, k.$3 - 1 < 1 ? 1 : k.$3 - 1)) == null).toSet();
      w.clear(first);
      final again = Workbook(w.save(lib));
      var bad = 0;
      for (final k in all) {
        if (first.contains(k) ? again.raw(k) != '' : again.formula(k) != before.formula(k)) bad++;
      }
      // ignore: avoid_print
      print('${f.split('/').last}: ${all.length} Formeln, ${first.length} gelöscht, falsch $bad');
      expect(bad, 0);
    }
  }, skip: files == null, timeout: const Timeout(Duration(minutes: 5)));

}
