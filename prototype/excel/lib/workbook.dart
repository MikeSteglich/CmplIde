// The workbook in the window: excel_plus reads it and calculates formulas,
// the shared C++ library writes it.
import 'dart:math';
import 'dart:typed_data';

import 'package:excel_plus/excel_plus.dart';

import 'formula.dart';
import 'xlsdata.dart';

typedef CellKey = (String sheet, int row, int col); // 1-based

class Workbook {
  Workbook(this.bytes) : _excel = Excel.decodeBytes(bytes) {
    for (final name in sheets) {
      for (final row in _excel[name].rows) {
        for (final c in row) {
          final v = c?.value;
          if (v is! FormulaCellValue) continue;
          final key = (name, c!.rowIndex + 1, c.columnIndex + 1);
          // excel_plus knows newer functions only without the prefix of the file
          final f = fromFile(v.formula);
          if (f != v.formula) c.value = FormulaCellValue(f, cachedValue: v.cachedValue);
          _stored[key] = v.cachedValue;
          _original[key] = f;
        }
      }
    }
    _excel.recalculate();
  }

  /// Language of input and display. The file is always English.
  bool german = false;

  Uint8List bytes;
  final Excel _excel;
  final Map<CellKey, String> _original = {}; // formulas in the file
  final Map<CellKey, String?> _stored = {}; // formulas in the window with their result in the file
  final Map<CellKey, (String type, String value)> _changes = {};

  List<String> get sheets => _excel.tables.keys.toList();
  bool get modified => _changes.isNotEmpty;
  int rows(String sheet) => _excel[sheet].maxRows;
  int cols(String sheet) => _excel[sheet].maxColumns;
  double? columnWidth(String sheet, int col) => _excel[sheet].getColumnWidths[col - 1];
  String sheetName(String s) => s.isEmpty ? sheets.first : s;

  Data? _cell(CellKey k) {
    final s = _excel[k.$1];
    return k.$2 > s.maxRows || k.$3 > s.maxColumns ? null : s.cell(CellIndex.indexByColumnRow(columnIndex: k.$3 - 1, rowIndex: k.$2 - 1));
  }

  CellStyle? style(CellKey k) => _cell(k)?.cellStyle;

  String? formula(CellKey k) {
    final v = _cell(k)?.value;
    return v is FormulaCellValue ? v.formula : null;
  }

  /// What the user edits.
  String content(CellKey k) {
    final f = formula(k), r = _record(k);
    if (f != null) return '=${german ? toGerman(f) : f}';
    return german && r?.$1 == 'n' ? germanNumber(r!.$2) : r?.$2 ?? '';
  }

  /// Value without format, numbers with a decimal point.
  String raw(CellKey k) => _record(k)?.$2 ?? '';

  /// What the cell shows.
  String text(CellKey k) {
    final s = _text(k);
    if (!german) return s;
    return isError(k) ? localError(s) : _record(k)?.$1 == 'n' ? germanNumber(s) : s;
  }

  String _text(CellKey k) {
    final c = _cell(k), v = c?.value;
    if (c == null || v == null) return '';
    if (v is! FormulaCellValue) return c.displayText;
    final r = v.cachedValue ?? '', n = num.tryParse(r);
    return n == null ? r : (c.cellStyle?.numberFormat ?? NumFormat.standard_0).format(n);
  }

  bool isError(CellKey k) {
    final v = _cell(k)?.value;
    return v is CellErrorValue || (v is FormulaCellValue && RegExp(r'^#[A-Z/0!?]+$').hasMatch(v.cachedValue ?? ''));
  }

  (String, String)? _record(CellKey k) {
    final v = _cell(k)?.value;
    return switch (v) {
      null => null,
      IntCellValue() => ('n', '${v.value}'),
      DoubleCellValue() => ('n', '${v.value}'),
      BoolCellValue() => ('b', v.value ? 'true' : 'false'),
      TextCellValue() => ('s', v.value.toString()),
      FormulaCellValue() => (num.tryParse(v.cachedValue ?? '') != null ? 'n' : 's', v.cachedValue ?? ''),
      _ => ('s', _cell(k)!.displayText),
    };
  }

  /// Sets values ("n", "s", "f", "e") and recalculates all formulas.
  void set(Map<CellKey, (String type, String value)> cells, {bool replaceFormulas = false}) {
    for (final k in cells.keys) {
      if (!replaceFormulas && formula(k) != null) throw XlsDataException(0, 'Die Zelle ${cellName(k)} enthält eine Formel und wird nicht überschrieben.');
    }
    cells.forEach((k, v) {
      final c = _excel[k.$1].cell(CellIndex.indexByColumnRow(columnIndex: k.$3 - 1, rowIndex: k.$2 - 1));
      final style = c.cellStyle;
      c.value = switch (v.$1) {
        'n' => DoubleCellValue(double.parse(v.$2)),
        'e' => null,
        'f' => FormulaCellValue(v.$2),
        _ => TextCellValue(v.$2),
      };
      c.cellStyle = style;
      _changes[k] = v;
      _stored.remove(k);
      if (v.$1 == 'f') _stored[k] = null;
    });
    _excel.recalculate();
  }

  /// Takes over what the user typed. Input with a leading "=" is a formula.
  void edit(CellKey k, String input) {
    final t = input.trim();
    if (t.startsWith('=') && t.length > 1) {
      Never unreadable() => throw XlsDataException(
          0,
          german
              ? 'Die Formel $t ist nicht lesbar. Bitte Klammern prüfen, Argumente mit Semikolon trennen und Dezimalkomma benutzen, zum Beispiel =SUMME(A1;1,5).'
              : 'Die Formel $t ist nicht lesbar. Bitte Klammern prüfen, Argumente mit Komma trennen und Dezimalpunkt benutzen, zum Beispiel =SUM(A1,1.5).');
      final String f;
      try {
        f = normalize(german ? fromGerman(t.substring(1)) : t.substring(1));
      } on FormatException {
        unreadable();
      }
      final old = _changes[k], stored = _stored.containsKey(k), result = _stored[k];
      final before = formula(k) != null ? ('f', formula(k)!) : _record(k) ?? ('e', '');
      set({k: ('f', f)}, replaceFormulas: true);
      if (_text(k) != '#ERROR!') return;
      set({k: before}, replaceFormulas: true);
      old == null ? _changes.remove(k) : _changes[k] = old;
      if (stored) _stored[k] = result;
      unreadable();
    }
    final n = parseNumber(t, german: german);
    set({k: t.isEmpty ? ('e', '') : n != null ? ('n', '$n') : ('s', t)}, replaceFormulas: true);
  }

  /// Deletes the contents of the cells and returns their number. Formats stay.
  int clear(Iterable<CellKey> cells) {
    final filled = {for (final k in cells) if (_cell(k)?.value != null) k: ('e', '')};
    if (filled.isNotEmpty) set(filled, replaceFormulas: true);
    return filled.length;
  }

  /// Cell records of the input ranges for the C++ library.
  String inputCells(XlsDataPlan plan) {
    final o = StringBuffer();
    for (final g in plan.ranges.where((g) => g.input)) {
      final sheet = sheetName(g.sheet);
      if (!sheets.contains(sheet)) throw XlsDataException(0, 'Das Blatt $sheet gibt es in der Mappe nicht.');
      for (var r = g.row1; r <= g.row2; r++) {
        for (var c = g.col1; c <= g.col2; c++) {
          final k = (sheet, r, c);
          if (isError(k)) {
            throw XlsDataException(0, '${g.name}: Die Zelle ${cellName(k)} liefert ${text(k)}. Bitte die Formel${formula(k) == null ? '' : ' ${content(k)}'} prüfen.');
          }
          final v = _record(k);
          if (v != null) o.write('${g.id}\t$r\t$c\t${v.$1}\t${escapeField(v.$2)}\n');
        }
      }
    }
    return o.toString();
  }

  /// Takes over the records returned by `xd_solution`.
  int applySolution(String records) {
    final cells = <CellKey, (String, String)>{};
    for (final l in records.split('\n').where((l) => l.isNotEmpty)) {
      final f = l.split('\t').map(unescapeField).toList();
      cells[(sheetName(f[0]), int.parse(f[1]), int.parse(f[2]))] = (f[3], f[4]);
    }
    set(cells);
    return cells.length;
  }

  /// The changed file. Everything that was not changed stays as it was.
  Uint8List save(XlsDataLib lib) {
    final o = StringBuffer();
    void put(CellKey k, String type, String v) => o.write('${escapeField(k.$1)}\t${k.$2}\t${k.$3}\t$type\t${escapeField(v)}\n');
    final replaced = _changes.keys.where(_original.containsKey).toSet(), split = {for (final k in replaced) k.$1};
    _original.forEach((k, f) {
      if (split.contains(k.$1)) put(k, 'x', toFile(f));
    });
    for (final k in replaced) {
      put(k, 'd', '');
    }
    _changes.forEach((k, v) => put(k, v.$1, v.$1 == 'f' ? toFile(v.$2) : v.$2));
    _stored.forEach((k, old) {
      final v = _cell(k)?.value;
      final now = v is FormulaCellValue ? v.cachedValue : null, a = num.tryParse(now ?? ''), b = num.tryParse(old ?? '');
      if (now == null || now == old) return;
      if (a == null) return put(k, 't', now);
      if (b == null || (a - b).abs() > 1e-12 * (1 + b.abs())) put(k, 'r', now);
    });
    final (status, data) = lib.write(bytes, o.toString());
    checked(status);
    return data;
  }

  void saved(Uint8List data) {
    bytes = data;
    _changes.clear();
    for (final k in {..._original.keys, ..._stored.keys}) {
      final v = _cell(k)?.value;
      if (v is FormulaCellValue) {
        _original[k] = v.formula;
        _stored[k] = v.cachedValue;
      } else {
        _original.remove(k);
      }
    }
  }
}

String columnName(int col) {
  var s = '';
  for (var c = col; c > 0; c = (c - 1) ~/ 26) {
    s = String.fromCharCode(65 + (c - 1) % 26) + s;
  }
  return s;
}

/// Reference to a cell or a range, with the sheet if it is not [from].
String reference(CellKey a, CellKey b, String from) {
  final r1 = min(a.$2, b.$2), r2 = max(a.$2, b.$2), c1 = min(a.$3, b.$3), c2 = max(a.$3, b.$3);
  final cell = '${columnName(c1)}$r1', end = '${columnName(c2)}$r2';
  final sheet = a.$1 == from ? '' : RegExp(r'^[A-Za-z_][A-Za-z_]*$').hasMatch(a.$1) ? '${a.$1}!' : "'${a.$1.replaceAll("'", "''")}'!";
  return '$sheet$cell${cell == end ? '' : ':$end'}';
}

String cellName(CellKey k) => '${k.$1}!${columnName(k.$3)}${k.$2}';
