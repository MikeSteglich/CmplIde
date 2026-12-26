// One XlsData file with its model and its workbook.
import 'dart:convert';
import 'dart:typed_data';

import 'workbook.dart';
import 'xlsdata.dart';

class Project {
  Project._(this.lib, this.name, this.xdat, this.model, this.plan, this.fileName, this.workbook);

  factory Project.open(XlsDataLib lib, Map<String, Uint8List> files) {
    String find(String end) => files.keys.firstWhere((n) => n.toLowerCase().endsWith(end),
        orElse: () => throw XlsDataException(0, 'Es fehlt eine Datei mit der Endung $end.'));
    final x = find('.xdat'), m = find('.cmpl'), xdat = utf8.decode(files[x]!), plan = XlsDataPlan.read(lib, xdat);
    final wanted = plan.file.split(RegExp(r'[/\\]')).last.toLowerCase();
    final f = files.keys.firstWhere((n) => n.toLowerCase() == wanted, orElse: () => throw XlsDataException(0, 'Die Excel-Datei ${plan.file} fehlt.'));
    final wb = Workbook(files[f]!);
    for (final g in plan.ranges) {
      if (!wb.sheets.contains(wb.sheetName(g.sheet))) throw XlsDataException(0, 'Das Blatt ${g.sheet} gibt es in $f nicht.');
    }
    return Project._(lib, x.substring(0, x.length - 5), xdat, utf8.decode(files[m]!), plan, f, wb);
  }

  final XlsDataLib lib;
  final String name, xdat, model, fileName;
  final XlsDataPlan plan;
  final Workbook workbook;

  String cmplData() => checked(lib.call('xd_cmpldata', [xdat, workbook.inputCells(plan)]));

  int applySolution(String csol) => workbook.applySolution(checked(lib.call('xd_solution', [xdat, workbook.inputCells(plan), csol])));
}
