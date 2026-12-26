/// Dart side of the C++ library for XlsData: FFI on the desktop, WebAssembly in the browser.
library;

import 'dart:typed_data';

import 'xlsdata_ffi.dart' if (dart.library.js_interop) 'xlsdata_web.dart';

abstract class XlsDataLib {
  static Future<XlsDataLib> load() => loadXlsDataLib();

  /// Calls `xd_plan`, `xd_cmpldata` or `xd_solution`.
  String call(String function, List<String> args);

  /// Calls `xd_write`; returns the status text and the new file.
  (String, Uint8List) write(Uint8List file, String cells);
}

/// Error in the XlsData file or the workbook. [key] is the text in assets/i18n; without one [args] has the message of
/// the library.
class XlsDataException implements Exception {
  XlsDataException(this.key, [this.args = const {}, this.line = 0]);
  final String key;
  final Map<String, Object> args;
  final int line; // in the XlsData file, 0: none
  @override
  String toString() => '$key $args line $line';
}

String escapeField(String s) =>
    s.replaceAll(r'\', r'\\').replaceAll('\t', r'\t').replaceAll('\n', r'\n');

String unescapeField(String s) => s.replaceAllMapped(
  RegExp(r'\\(.)'),
  (m) => m[1] == 't'
      ? '\t'
      : m[1] == 'n'
      ? '\n'
      : m[1]!,
);

/// Checks the status line and returns the rest.
String checked(String result) {
  if (result.startsWith('OK\n')) return result.substring(3);
  final f = result.trim().split('\t');
  throw XlsDataException('xls.error', {
    'message': f.length > 2 ? unescapeField(f[2]) : result,
  }, int.tryParse(f.length > 1 ? f[1] : '') ?? 0);
}

/// Set, parameter or output of an XlsData file with its cells.
class CellRange {
  CellRange(
    this.input,
    this.id,
    this.name,
    this.sheet,
    this.row1,
    this.col1,
    this.row2,
    this.col2,
    this.line,
  );
  final bool input;
  final int id;
  final String name, sheet; // empty sheet = first sheet
  final int row1, col1, row2, col2; // 1-based
  final int line; // in the XlsData file, from 1
  bool contains(int row, int col) =>
      row >= row1 && row <= row2 && col >= col1 && col <= col2;
}

class XlsDataPlan {
  XlsDataPlan(this.file, this.sheet, this.ranges);
  final String file, sheet;
  final List<CellRange> ranges;

  factory XlsDataPlan.read(XlsDataLib lib, String xdat) {
    var file = '', sheet = '';
    final ranges = <CellRange>[];
    for (final l in checked(lib.call('xd_plan', [xdat])).split('\n')) {
      final f = l.split('\t').map(unescapeField).toList();
      if (f[0] == 'FILE') file = f[1];
      if (f[0] == 'SHEET') sheet = f[1];
      if (f[0] == 'IN' || f[0] == 'OUT') {
        final n = f.sublist(4).map(int.parse).toList();
        ranges.add(
          CellRange(
            f[0] == 'IN',
            int.parse(f[1]),
            f[2],
            f[3],
            n[0],
            n[1],
            n[2],
            n[3],
            n[4],
          ),
        );
      }
    }
    return XlsDataPlan(file, sheet, ranges);
  }
}
