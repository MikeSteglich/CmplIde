/// Workbook in the app: excel_plus reads the file and calculates the formulas, the C++ library writes it.
library;

import 'dart:math';
import 'dart:typed_data';

import 'package:excel_plus/excel_plus.dart';

import 'formula.dart';
import 'layout.dart';
import 'xlsdata.dart';

typedef CellKey = (String sheet, int row, int col); // 1-based

/// Change of a cell for the file: n number, s text, b boolean, f formula, e empty.
typedef CellRecord = (String type, String value);

/// State of a cell before a change.
class _Before {
  final CellValue? value;
  CellRecord? change;
  final bool stored;
  final String? result;
  _Before(this.value, this.change, this.stored, this.result);
}

/// One step of undo: cells, or a change outside of the workbook with its way back.
class _Step {
  final Map<CellKey, _Before> cells;
  final (void Function() undo, void Function() redo)? other;
  _Step(this.cells, [this.other]);
}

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
          if (f != v.formula)
            c.value = FormulaCellValue(f, cachedValue: v.cachedValue);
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

  /// Changes concern only contents, so the look stays as it was opened.
  late final Map<String, SheetLayout> _layouts = readLayout(bytes);
  SheetLayout layout(String sheet) => _layouts[sheet] ??= SheetLayout();
  final Map<CellKey, String> _original = {}; // formulas in the file
  final Map<CellKey, String?> _stored =
      {}; // formulas in the window with their result in the file
  final Map<CellKey, CellRecord> _changes = {};
  final List<_Step> _undo = [], _redo = [];

  /// grows with every change of a value
  int revision = 0;

  List<String> get sheets => _excel.tables.keys.toList();
  bool get modified => _changes.isNotEmpty;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  int rows(String sheet) => _excel[sheet].maxRows;
  int cols(String sheet) => _excel[sheet].maxColumns;
  String sheetName(String s) => s.isEmpty ? sheets.first : s;

  static CellIndex _index(CellKey k) =>
      CellIndex.indexByColumnRow(columnIndex: k.$3 - 1, rowIndex: k.$2 - 1);

  Data? _cell(CellKey k) {
    final s = _excel[k.$1];
    return k.$2 > s.maxRows || k.$3 > s.maxColumns ? null : s.cell(_index(k));
  }

  CellFormat? format(CellKey k) => layout(k.$1).format(k.$2, k.$3);

  /// kept, because excel_plus copies the whole style with every access
  final Map<CellKey, NumFormat> _numberFormats = {};
  NumFormat _numberFormat(CellKey k) => _numberFormats[k] ??=
      _cell(k)?.cellStyle?.numberFormat ?? NumFormat.standard_0;

  /// Negative numbers in a format such as `0;[Red]-0`.
  bool isRed(CellKey k) {
    final code = _numberFormat(k).formatCode;
    return code.contains('[Red]') &&
        (num.tryParse(raw(k)) ?? 0) < 0 &&
        code.split(';').elementAtOrNull(1)?.contains('[Red]') == true;
  }

  String? formula(CellKey k) {
    final v = _cell(k)?.value;
    return v is FormulaCellValue ? v.formula : null;
  }

  /// What the user edits.
  String content(CellKey k) {
    final f = formula(k), r = _record(k);
    if (f != null) return '=${german ? toGerman(f) : f}';
    if (r?.$1 == 'b')
      return german
          ? (r!.$2 == 'true' ? 'WAHR' : 'FALSCH')
          : r!.$2.toUpperCase();
    return german && r?.$1 == 'n' ? germanNumber(r!.$2) : r?.$2 ?? '';
  }

  /// Value without format, numbers with a decimal point.
  String raw(CellKey k) => _record(k)?.$2 ?? '';

  bool isNumber(CellKey k) => _record(k)?.$1 == 'n';
  bool isBool(CellKey k) => _cell(k)?.value is BoolCellValue;
  bool isDate(CellKey k) => switch (_cell(k)?.value) {
    DateCellValue() || DateTimeCellValue() || TimeCellValue() => true,
    _ => false,
  };

  /// What the cell shows.
  String text(CellKey k) {
    final s = _text(k);
    if (!german) return s;
    return isError(k)
        ? localError(s)
        : isNumber(k)
        ? germanNumber(s)
        : s;
  }

  String _text(CellKey k) {
    final c = _cell(k), v = c?.value;
    if (c == null || v == null) return '';
    final format = _numberFormat(k);
    final r = v is FormulaCellValue ? v.cachedValue ?? '' : '';
    final n = switch (v) {
      DoubleCellValue() => v.value,
      FormulaCellValue() => num.tryParse(r),
      _ => null,
    };
    if (n == null) return v is FormulaCellValue ? r : c.displayText;
    // without a format Excel shows about ten digits
    return format.formatCode == 'General' && n is double && n.isFinite
        ? _number(double.parse(n.toStringAsPrecision(10)))
        : format.format(n);
  }

  bool isError(CellKey k) {
    final v = _cell(k)?.value;
    return v is CellErrorValue ||
        (v is FormulaCellValue &&
            RegExp(r'^#[A-Z/0!?]+$').hasMatch(v.cachedValue ?? ''));
  }

  CellRecord? _record(CellKey k) {
    final v = _cell(k)?.value;
    return switch (v) {
      null => null,
      IntCellValue() => ('n', '${v.value}'),
      DoubleCellValue() => ('n', _number(v.value)),
      BoolCellValue() => ('b', v.value ? 'true' : 'false'),
      TextCellValue() => ('s', v.value.toString()),
      FormulaCellValue() => (
        num.tryParse(v.cachedValue ?? '') != null ? 'n' : 's',
        v.cachedValue ?? '',
      ),
      _ => ('s', _cell(k)!.displayText),
    };
  }

  static String _number(double v) =>
      v == v.roundToDouble() && v.abs() < 1e15 ? v.toStringAsFixed(0) : '$v';

  /// Sets cells as one step of undo and recalculates all formulas.
  void set(Map<CellKey, CellRecord> cells, {bool replaceFormulas = false}) {
    if (!replaceFormulas) {
      for (final k in cells.keys) {
        if (formula(k) != null)
          throw XlsDataException('xls.formulaCell', {'cell': cellName(k)});
      }
    }
    if (cells.isEmpty) return;
    _undo.add(_snapshot(cells.keys));
    _redo.clear();
    cells.forEach((k, v) {
      _put(k, switch (v.$1) {
        'n' => DoubleCellValue(double.parse(v.$2)),
        'b' => BoolCellValue(v.$2 == 'true' || v.$2 == '1'),
        'e' => null,
        'f' => FormulaCellValue(v.$2),
        _ => TextCellValue(v.$2),
      });
      _changes[k] = v.$1 == 'b'
          ? ('b', v.$2 == 'true' || v.$2 == '1' ? '1' : '0')
          : v;
      _stored.remove(k);
      if (v.$1 == 'f') _stored[k] = null;
    });
    _recalculate();
  }

  void _recalculate() {
    _excel.recalculate();
    revision++;
  }

  void _put(CellKey k, CellValue? v) {
    final c = _excel[k.$1].cell(_index(k)), style = c.cellStyle;
    c.value = v;
    c.cellStyle = style;
  }

  _Step _snapshot(Iterable<CellKey> keys) => _Step({
    for (final k in keys)
      k: _Before(
        _cell(k)?.value,
        _changes[k],
        _stored.containsKey(k),
        _stored[k],
      ),
  });

  /// a change of the XlsData file, undone in turn with those of the cells
  void addStep(void Function() undo, void Function() redo) {
    _undo.add(_Step(const {}, (undo, redo)));
    _redo.clear();
  }

  /// Returns a changed cell, null if there is nothing to undo.
  CellKey? undo() => _back(_undo, _redo);
  CellKey? redo() => _back(_redo, _undo);

  CellKey? _back(List<_Step> from, List<_Step>? to) {
    if (from.isEmpty) return null;
    final step = from.removeLast();
    if (step.other case final other?) {
      other.$1();
      to?.add(_Step(const {}, (other.$2, other.$1)));
      return null;
    }
    to?.add(_snapshot(step.cells.keys));
    step.cells.forEach((k, b) {
      _put(k, b.value);
      b.change == null ? _changes.remove(k) : _changes[k] = b.change!;
      b.stored ? _stored[k] = b.result : _stored.remove(k);
    });
    _recalculate();
    return step.cells.keys.first;
  }

  /// Takes over what the user typed or pasted. Input with a leading "=" is a formula.
  void edit(Map<CellKey, String> input) {
    final cells = <CellKey, CellRecord>{};
    input.forEach((k, s) {
      final t = s.trim();
      if (t.startsWith('=') && t.length > 1) {
        try {
          cells[k] = (
            'f',
            normalize(german ? fromGerman(t.substring(1)) : t.substring(1)),
          );
        } on FormatException {
          throw XlsDataException('xls.formula', {'text': t});
        }
        return;
      }
      final n = parseNumber(t, german: german), upper = t.toUpperCase();
      cells[k] = t.isEmpty
          ? ('e', '')
          : n != null
          ? ('n', '$n')
          : upper == 'TRUE' || (german && upper == 'WAHR')
          ? ('b', '1')
          : upper == 'FALSE' || (german && upper == 'FALSCH')
          ? ('b', '0')
          : ('s', t);
    });
    set(cells, replaceFormulas: true);
    for (final k in cells.keys) {
      if (cells[k]!.$1 != 'f' || _text(k) != '#ERROR!') continue;
      _back(_undo, null);
      throw XlsDataException('xls.formula', {'text': input[k]!.trim()});
    }
  }

  /// Deletes the contents of the cells and returns their number. Formats stay.
  int clear(Iterable<CellKey> cells) {
    final filled = {
      for (final k in cells)
        if (_cell(k)?.value != null) k: ('e', ''),
    };
    set(filled, replaceFormulas: true);
    return filled.length;
  }

  /// Cell records of the input ranges for the C++ library.
  String inputCells(XlsDataPlan plan) {
    final o = StringBuffer();
    for (final g in plan.ranges) {
      final sheet = sheetName(g.sheet);
      if (!sheets.contains(sheet))
        throw XlsDataException('xls.noSheet', {'sheet': sheet}, g.line);
      if (!g.input) continue;
      for (var r = g.row1; r <= g.row2; r++) {
        for (var c = g.col1; c <= g.col2; c++) {
          final k = (sheet, r, c);
          if (isError(k)) {
            throw XlsDataException('xls.cellError', {
              'name': g.name,
              'cell': cellName(k),
              'value': text(k),
            }, g.line);
          }
          final v = _record(k);
          if (v != null)
            o.write('${g.id}\t$r\t$c\t${v.$1}\t${escapeField(v.$2)}\n');
        }
      }
    }
    return o.toString();
  }

  /// Takes over the records returned by `xd_solution`.
  int applySolution(String records) {
    final cells = <CellKey, CellRecord>{};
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
    void put(CellKey k, String type, String v) => o.write(
      '${escapeField(k.$1)}\t${k.$2}\t${k.$3}\t$type\t${escapeField(v)}\n',
    );
    final replaced = _changes.keys.where(_original.containsKey).toSet(),
        split = {for (final k in replaced) k.$1};
    _original.forEach((k, f) {
      if (split.contains(k.$1)) put(k, 'x', toFile(f));
    });
    for (final k in replaced) {
      put(k, 'd', '');
    }
    _changes.forEach((k, v) => put(k, v.$1, v.$1 == 'f' ? toFile(v.$2) : v.$2));
    _stored.forEach((k, old) {
      final v = _cell(k)?.value;
      final now = v is FormulaCellValue ? v.cachedValue : null;
      final a = num.tryParse(now ?? ''), b = num.tryParse(old ?? '');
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
    // undoing beyond this point changes the file again
    for (final step in [..._undo, ..._redo]) {
      step.cells.forEach((k, b) => b.change ??= _recordOf(b.value));
    }
    if ([
      ..._undo,
      ..._redo,
    ].any((s) => s.cells.values.any((b) => b.change == null))) {
      _undo.clear();
      _redo.clear();
    }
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

  /// null: a kind of value that can only be kept, e.g. a date
  static CellRecord? _recordOf(CellValue? v) => switch (v) {
    null => ('e', ''),
    IntCellValue() => ('n', '${v.value}'),
    DoubleCellValue() => ('n', '${v.value}'),
    BoolCellValue() => ('b', v.value ? '1' : '0'),
    TextCellValue() => ('s', v.value.toString()),
    FormulaCellValue() => ('f', v.formula),
    _ => null,
  };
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
  final r1 = min(a.$2, b.$2),
      r2 = max(a.$2, b.$2),
      c1 = min(a.$3, b.$3),
      c2 = max(a.$3, b.$3);
  final cell = '${columnName(c1)}$r1', end = '${columnName(c2)}$r2';
  final sheet = a.$1 == from
      ? ''
      : RegExp(r'^[A-Za-z_][A-Za-z_]*$').hasMatch(a.$1)
      ? '${a.$1}!'
      : "'${a.$1.replaceAll("'", "''")}'!";
  return '$sheet$cell${cell == end ? '' : ':$end'}';
}

/// Cells of a reference as [reference] writes it, null for other texts. [from] is the sheet without a name.
(CellKey, CellKey)? parseReference(String text, String from) {
  final m = RegExp(
    r"^(?:(?:'((?:[^']|'')+)'|([^'!]+))!)?\$?([A-Za-z]{1,3})\$?(\d{1,7})(?::\$?([A-Za-z]{1,3})\$?(\d{1,7}))?$",
  ).firstMatch(text.trim());
  if (m == null) return null;
  final sheet = m[1]?.replaceAll("''", "'") ?? m[2]?.trim() ?? from;
  CellKey? key(String col, String row) {
    final c = col.toUpperCase().codeUnits.fold(0, (n, u) => n * 26 + u - 64);
    final r = int.parse(row);
    return r < 1 || r > 1048576 || c > 16384 ? null : (sheet, r, c);
  }

  final a = key(m[3]!, m[4]!), b = m[5] == null ? a : key(m[5]!, m[6]!);
  return a == null || b == null ? null : (a, b);
}

String cellName(CellKey k) => '${k.$1}!${columnName(k.$3)}${k.$2}';
