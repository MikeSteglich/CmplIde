import 'dart:io';
import 'dart:typed_data';

import 'package:cmpl_ide/document.dart';
import 'package:cmpl_ide/i18n/strings.dart';
import 'package:cmpl_ide/ui/sheet_view.dart';
import 'package:cmpl_ide/ui/theme.dart';
import 'package:cmpl_ide/xls/layout.dart';
import 'package:cmpl_ide/xls/formula.dart';
import 'package:cmpl_ide/xls/workbook.dart';
import 'package:cmpl_ide/xls/xlsdata.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const sheet = 'Formate';
Uint8List file(String name) =>
    File('test/data/excel/$name.xlsx').readAsBytesSync();

/// everything about the look of a cell
String look(SheetLayout l, int r, int c) {
  final f = l.format(r, c);
  return f == null
      ? '-'
      : [
          ...[f.color, f.fill, f.bold, f.italic, f.underline, f.strike, f.size],
          ...[f.font, f.horizontal, f.vertical, f.wrap, f.indent, f.rotation],
          ...[f.left, f.right, f.top, f.bottom, l.merge(r, c)],
          ...[l.width(c), l.height(r)],
        ].join('|');
}

void main() {
  test('look of the cells', () {
    final w = Workbook(file('formats')), l = w.layout(sheet);
    CellFormat f(int r, int c) => l.format(r, c)!;
    expect((f(1, 1).size, f(1, 1).bold, l.height(1)), (18, true, 28));
    expect(f(1, 1).color, 0xFF4F81BD); // theme
    expect(f(3, 1).fill, 0xFFB9CDE5); // theme with tint
    expect(l.merge(3, 2), (row1: 3, col1: 1, row2: 3, col2: 3));
    expect(l.merge(6, 5)?.row1, 3);
    expect(f(3, 3).right, (style: 'medium', color: null));
    expect((f(3, 5).rotation, f(3, 5).vertical), (90, 'center'));
    expect(f(11, 7).top, (style: 'double', color: 0xFFC00000));
    expect((f(3, 9).horizontal, f(5, 9).horizontal), ('left', 'right'));
    expect((f(6, 9).indent, f(8, 9).wrap), (2, true));
    expect((f(12, 9).underline, f(13, 9).strike), (true, true));
    expect(f(16, 9).font, 'Courier New');
    expect(l.width(1), 18);
    expect((l.width(4), l.height(18)), (0, 0)); // hidden
    expect((l.grid, w.layout('ohne Gitter').grid), (true, false));
    expect(w.isRed((sheet, 8, 2)), isTrue);
    w.language = FormulaLanguage.of('de');
    expect(
      [for (var r = 5; r <= 11; r++) w.text((sheet, r, 2))],
      [
        ...['3,14', '1.234.567,89 €', '12,3%', '-4.200', '1,23E+05'],
        ...['27.12.2026', '0,3333333333'],
      ],
    );
  });

  test('saving keeps the look', () async {
    final lib = await XlsDataLib.load();
    for (final name in ['formats', 'transport', 'sheets']) {
      final w = Workbook(file(name)), before = readLayout(w.bytes);
      for (final s in w.sheets) {
        w.edit({
          for (var r = 1; r <= w.rows(s); r++)
            for (var c = 1; c <= w.cols(s); c++)
              if (w.layout(s).merge(r, c) == null) (s, r, c): '${r * c}',
        });
        w.clear([(s, 5, 2), (s, 5, 7)]);
      }
      final after = readLayout(w.save(lib));
      expect(after.keys, before.keys);
      for (final s in w.sheets) {
        final a = before[s]!, b = after[s]!;
        expect(b.merges, a.merges, reason: s);
        expect(b.grid, a.grid);
        for (var r = 1; r <= w.rows(s) + 1; r++) {
          for (var c = 1; c <= w.cols(s) + 1; c++) {
            // a cell without format may have been added
            final x = look(a, r, c), y = look(b, r, c);
            if (x != '-') expect(y, x, reason: '$name $s $r $c');
          }
        }
      }
    }
  });

  testWidgets('merged and hidden cells in the table', (t) async {
    t.view.physicalSize = const Size(1600, 1200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final book = WorkbookFile('formats.xlsx', Workbook(file('formats')), null);
    for (final dark in [false, true]) {
      Ui.dark = dark;
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: SheetView(
              key: ValueKey(dark),
              file: book,
              strings: Strings('de', const {}),
            ),
          ),
        ),
      );
      expect(t.takeException(), isNull);
      expect(find.text('nach der versteckten Zeile'), findsOneWidget);
      expect(find.text('versteckt'), findsNothing);
    }
    Ui.dark = false;
    await t.tap(find.text('Verbunden und zentriert'));
    await t.pump(const Duration(seconds: 1));
    expect(book.cell, (sheet, 3, 1));
    Future<CellKey?> press(LogicalKeyboardKey k) async {
      await t.sendKeyEvent(k);
      await t.pump();
      return book.cell;
    }

    // over the merged cells A3:C3 and the hidden column D into E3:E6
    expect(await press(LogicalKeyboardKey.arrowRight), (sheet, 3, 5));
    expect(await press(LogicalKeyboardKey.arrowDown), (sheet, 7, 5));
    expect(await press(LogicalKeyboardKey.arrowUp), (sheet, 3, 5));
    expect(await press(LogicalKeyboardKey.arrowLeft), (sheet, 3, 1));
    // over the hidden row 18
    book.cell = book.end = (sheet, 17, 1);
    expect(await press(LogicalKeyboardKey.arrowDown), (sheet, 19, 1));
    expect(await press(LogicalKeyboardKey.arrowUp), (sheet, 17, 1));
    // far down and back again
    for (var i = 0; i < 20; i++) {
      await press(LogicalKeyboardKey.pageDown);
    }
    expect(t.takeException(), isNull);
  });

  testWidgets('a large sheet scrolls smoothly', (t) async {
    t.view.physicalSize = const Size(1600, 1200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final w = Workbook(file('formats'));
    w.set({
      for (var r = 20; r < 600; r++)
        for (var c = 1; c < 30; c += 2)
          (sheet, r, c): c % 3 == 0 ? ('n', '1234.5') : ('s', 'Text $r $c'),
    });
    final book = WorkbookFile('a.xlsx', w, null);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SheetView(file: book, strings: Strings('de', const {})),
        ),
      ),
    );
    final time = Stopwatch()..start();
    for (var i = 0; i < 20; i++) {
      await t.drag(find.byType(SheetView), const Offset(0, -300));
      await t.pump();
    }
    debugPrint('${time.elapsedMilliseconds / 20} ms per step');
    expect(t.takeException(), isNull);
  });
}
