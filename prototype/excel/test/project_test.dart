import 'dart:io';

import 'package:cmpl_excel_prototype/platform_io.dart';
import 'package:cmpl_excel_prototype/project.dart';
import 'package:cmpl_excel_prototype/workbook.dart';
import 'package:cmpl_excel_prototype/xlsdata.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late XlsDataLib lib;
  setUpAll(() async => lib = await XlsDataLib.load());
  Project example() => Project.open(lib, filesBeside('example/Beispiel.xdat'));
  const s = 'Transport';

  test('CmplData from unsaved values', () {
    final p = example();
    p.workbook.edit((s, 4, 2), '7,5');
    expect(p.cmplData(), contains('%c[S,D] <\n7.5 6 10 9\n9 12 13 7\n14 9 16 5\n>'));
    expect(p.cmplData(), contains('%S set <\n"S1"\n"S2"\n"S3"\n>'));
  });

  test('formulas follow the cells, prefixed functions are known', () {
    final w = example().workbook;
    expect([for (var c = 2; c < 5; c++) w.text((s, 17, c))], ['3', '1', '2']);
    w.edit((s, 10, 2), '10');
    expect(w.text((s, 10, 6)), '10');
    expect(w.text((s, 15, 2)), '80.00');
  });

  test('errors name the line or the cell', () {
    final p = example();
    expect(() => p.workbook.set({(s, 10, 6): ('n', '1')}), throwsA(isA<XlsDataException>()));
    p.workbook.edit((s, 5, 1), 'S1');
    expect(p.cmplData, throwsA(isA<XlsDataException>().having((e) => e.line, 'line', 6)));
    p.workbook.edit((s, 5, 1), '');
    expect(p.cmplData, throwsA(isA<XlsDataException>()));
  });

  test('solve, save, open again', () async {
    final p = example();
    final (csol, _) = await solve(p.model, p.cmplData());
    expect(p.applySolution(csol), 13);
    final data = p.workbook.save(lib);
    File('build/Beispiel-neu.xlsx')
      ..createSync(recursive: true)
      ..writeAsBytesSync(data);
    final again = Workbook(data);
    for (var r = 1; r <= 17; r++) {
      for (var c = 1; c <= 6; c++) {
        expect(again.text((s, r, c)), p.workbook.text((s, r, c)));
      }
    }
    expect(again.text((s, 16, 2)), 'OPTIMAL');
    expect(double.parse(again.raw((s, 15, 2))), greaterThan(0));
  }, skip: cmplHome.isEmpty ? 'CMPL_HOME is not set' : false);

  // XLSDATA_DIR=<folder>: solves every project below that folder and saves to build/projects
  final dir = Platform.environment['XLSDATA_DIR'];
  test('own projects', () async {
    for (final f in Directory(dir!).listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.xdat'))) {
      final name = f.uri.pathSegments.last;
      try {
        final p = Project.open(lib, filesBeside(f.path)), w = Stopwatch()..start();
        final data = p.cmplData(), t1 = w.elapsedMilliseconds;
        final (csol, _) = await solve(p.model, data).timeout(const Duration(seconds: 20));
        w.reset();
        final n = p.applySolution(csol), out = p.workbook.save(lib);
        File('build/projects/$name.xlsx')
          ..createSync(recursive: true)
          ..writeAsBytesSync(out);
        // ignore: avoid_print
        print('$name: $n Zellen, lesen $t1 ms, eintragen und speichern ${w.elapsedMilliseconds} ms');
      } catch (e) {
        // ignore: avoid_print
        print('$name: ${'$e'.split('\n').first}');
      }
    }
  }, skip: dir == null, timeout: const Timeout(Duration(minutes: 10)));
}
