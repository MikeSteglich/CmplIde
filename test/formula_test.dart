import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cmpl_ide/xls/formula.dart';
import 'package:cmpl_ide/xls/workbook.dart';
import 'package:cmpl_ide/xls/xlsdata.dart';
import 'package:flutter_test/flutter_test.dart';

CellKey t(int row, int col) => ('Transport', row, col);

void main() {
  Uint8List example() =>
      File('test/data/excel/transport.xlsx').readAsBytesSync();

  test('formula text', () {
    expect(
      normalize('sum(a1,\$b\$2)&"sum(a1)"&\'a1 b\'!c3'),
      'SUM(A1,\$B\$2)&"sum(a1)"&\'a1 b\'!C3',
    );
    expect(
      toFile('RANK.EQ(A1,B1:B3)+SUM(A1)+STDEV.S(A1:A3)'),
      '_xlfn.RANK.EQ(A1,B1:B3)+SUM(A1)+_xlfn.STDEV.S(A1:A3)',
    );
    expect(fromFile('(_xlfn.RANK.EQ(A1,B1:B3))'), 'RANK.EQ(A1,B1:B3)');
    expect(fromFile('(A1+B1)*(A2+B2)'), '(A1+B1)*(A2+B2)');
    expect(expectsReference('=SUM(', 5), isTrue);
    expect(expectsReference('=A1', 3), isFalse);
    expect(expectsReference('="a(', 4), isFalse);
    expect(expectsReference('12+', 3), isFalse);
    expect(reference(t(3, 2), t(1, 1), 'Transport'), 'A1:B3');
    expect(
      reference(('Blatt 2', 1, 1), ('Blatt 2', 1, 1), 'Transport'),
      "'Blatt 2'!A1",
    );
  });

  test('enter, replace and delete formulas, save and open again', () async {
    final lib = await XlsDataLib.load();
    var w = Workbook(example());
    w.edit({t(20, 1): '=sum(b4:c4)'});
    expect(w.formula(t(20, 1)), 'SUM(B4:C4)');
    expect(w.text(t(20, 1)), '14');
    w.edit({t(21, 1): '=rank.eq(F4,F4:F6)'});
    w.edit({t(22, 1): '=IF(B4>1,"viel","wenig")'});
    w.edit({t(23, 1): '=1/0'});
    w.edit({t(24, 1): '=A20*2'});
    w.edit({t(15, 2): '99'}); // formula replaced by a number
    final other = {
      for (final c in [2, 3, 4, 5]) c: (w.formula(t(13, c)), w.text(t(13, c))),
    };
    expect(w.clear([t(17, 2), t(30, 9)]), 1);
    expect(
      () => w.edit({t(20, 1): '=SUM(B4'}),
      throwsA(isA<XlsDataException>()),
    );
    expect(
      () => w.edit({t(20, 1): '=SUMME(B4;C4)'}),
      throwsA(isA<XlsDataException>()),
    );
    expect(w.formula(t(20, 1)), 'SUM(B4:C4)');
    final data = w.save(lib);
    w.saved(data);
    w.edit({t(24, 1): '=A20*3'}); // a second save after the first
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

  test('undo, booleans and moved references', () async {
    final lib = await XlsDataLib.load();
    final w = Workbook(example())..german = true;
    final sum = w.text(t(13, 2)), formula = w.formula(t(13, 2));
    w.edit({t(10, 2): '10', t(10, 3): 'wahr', t(13, 2): 'x'});
    expect(
      (w.content(t(10, 3)), w.text(t(13, 2)), w.modified),
      ('WAHR', 'x', true),
    );
    w.undo();
    expect(
      (w.formula(t(13, 2)), w.text(t(13, 2)), w.modified, w.canUndo),
      (formula, sum, false, false),
    );
    w.redo();
    expect(w.text(t(13, 2)), 'x');
    w.saved(w.save(lib));
    expect(w.modified, isFalse);
    w.undo(); // beyond the saved state
    expect((w.formula(t(13, 2)), w.modified), (formula, true));
    final again = Workbook(w.save(lib));
    expect(
      (again.formula(t(13, 2)), again.raw(t(10, 3))),
      (formula, w.raw(t(10, 3))),
    );
    expect(
      () => w.edit({t(30, 1): '=SUMME('}),
      throwsA(isA<XlsDataException>()),
    );
    expect((w.raw(t(30, 1)), w.canUndo), ('', false));
    expect(moved(r'SUM(A1:$B$2)+C$3&"A1"', 1, 2), r'SUM(C2:$B$2)+E$3&"A1"');
    expect(moved('A1', -1, 0), '#REF!');
  });

  test('German formulas', () {
    // English and German text of the same formula in Excel
    final pairs = [
      ['IF(A2>1.5,"a,b;c""1.5",1250)', 'WENN(A2>1,5;"a,b;c""1.5";1250)'],
      ['SUM((B2:B3,D2:D3))', 'SUMME((B2:B3;D2:D3))'],
      ['SUM({1.5,2;3,4})', 'SUMME({1,5.2;3.4})'],
      ['IFERROR(NA(),#N/A)', 'WENNFEHLER(NV();#NV)'],
      ['ISERROR(#VALUE!)', 'ISTFEHLER(#WERT!)'],
      ['ISERROR(#DIV/0!)', 'ISTFEHLER(#DIV/0!)'],
      ['ISERROR(#REF!)', 'ISTFEHLER(#BEZUG!)'],
      ['AND(TRUE,FALSE())', 'UND(WAHR;FALSCH())'],
      ['-0.5+A2%', '-0,5+A2%'],
      ['RANK.EQ(C1,C1:C3)', 'RANG.GLEICH(C1;C1:C3)'],
      ['IF(,1,)', 'WENN(;1;)'],
      ['SUM(\$B\$2:C\$3)*2^0.5', 'SUMME(\$B\$2:C\$3)*2^0,5'],
      ["SUM('a,b'!A1,SUM!B1)", "SUMME('a,b'!A1;SUM!B1)"],
    ];
    final more = Platform.environment['FORMULA_PAIRS'];
    if (more != null) {
      for (final p in jsonDecode(File(more).readAsStringSync()) as List) {
        pairs.add([
          (p[0] as String).substring(1),
          (p[1] as String).substring(1),
        ]);
      }
    }
    for (final [en, de] in pairs) {
      expect(toGerman(en), de);
      expect(fromGerman(de), en);
    }
    expect(
      normalize(fromGerman('zählenwenn(a1:a3;">1,5")')),
      'COUNTIF(A1:A3,">1,5")',
    );
    expect(fromGerman('SUM(A1;2)'), 'SUM(A1,2)');
    for (final wrong in ['SUMME(A1,B1)', 'WENN(A1,1;2)', 'A1*1.5']) {
      expect(() => fromGerman(wrong), throwsFormatException);
    }
    expect(
      [
        for (final s in ['1,234.50', '-0.5', '12 %', '1.5E-7', '01.02.2025'])
          germanNumber(s),
      ],
      ['1.234,50', '-0,5', '12 %', '1,5E-7', '01.02.2025'],
    );
    expect(
      [
        for (final s in ['7,5', '1.000', '1.234,5', '1.5', 'x'])
          parseNumber(s, german: true),
      ],
      [7.5, 1000, 1234.5, 1.5, null],
    );
    expect(
      [
        for (final s in ['7.5', '1,000', '1,234.5', '-3'])
          parseNumber(s, german: false),
      ],
      [7.5, 1000, 1234.5, -3],
    );
  });

  test('German input is stored in English', () async {
    final w = Workbook(example())..german = true;
    w.edit({t(20, 1): '=summe(b4:c4;1,5)'});
    w.edit({t(21, 1): '=1/0+NV()'});
    w.edit({t(22, 1): '=NV()'});
    w.edit({t(23, 1): '1.234,5'});
    expect(
      (w.formula(t(20, 1)), w.content(t(20, 1)), w.text(t(20, 1))),
      ('SUM(B4:C4,1.5)', '=SUMME(B4:C4;1,5)', '15,5'),
    );
    expect(w.text(t(22, 1)), '#NV');
    expect((w.raw(t(23, 1)), w.content(t(23, 1))), ('1234.5', '1234,5'));
    expect(
      () => w.edit({t(20, 1): '=SUMME(B4,C4)'}),
      throwsA(isA<XlsDataException>()),
    );
    final again = Workbook(w.save(await XlsDataLib.load()));
    expect(
      (again.formula(t(20, 1)), again.text(t(20, 1))),
      ('SUM(B4:C4,1.5)', '15.5'),
    );
  });

  // workbooks from Excel with shared formulas: FORMULA_FILES=a.xlsx,b.xlsx
  final files = Platform.environment['FORMULA_FILES'];
  test(
    'replace the first cell of every formula area',
    () async {
      final lib = await XlsDataLib.load();
      for (final f in files!.split(',')) {
        final bytes = File(f).readAsBytesSync(),
            w = Workbook(bytes),
            before = Workbook(bytes);
        final all = <CellKey>[
          for (final s in w.sheets)
            for (var r = 1; r <= w.rows(s); r++)
              for (var c = 1; c <= w.cols(s); c++)
                if (w.formula((s, r, c)) != null) (s, r, c),
        ];
        final first = all
            .where(
              (k) =>
                  w.formula((k.$1, k.$2 - 1 < 1 ? 1 : k.$2 - 1, k.$3)) ==
                      null &&
                  w.formula((k.$1, k.$2, k.$3 - 1 < 1 ? 1 : k.$3 - 1)) == null,
            )
            .toSet();
        w.clear(first);
        final again = Workbook(w.save(lib));
        var bad = 0;
        for (final k in all) {
          if (first.contains(k)
              ? again.raw(k) != ''
              : again.formula(k) != before.formula(k))
            bad++;
        }
        // ignore: avoid_print
        print(
          '${f.split('/').last}: ${all.length} Formeln, ${first.length} gelöscht, falsch $bad',
        );
        expect(bad, 0);
      }
    },
    skip: files == null,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
