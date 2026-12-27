/// Look of the cells as in the Excel file: fonts, colours, borders, sizes and merged cells.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';
import 'package:xml/xml_events.dart';

/// A border line with its name in Excel (thin, medium, double, …), [color] null: automatic.
typedef CellLine = ({String style, int? color});

class CellFormat {
  /// colours as ARGB, null: automatic or none
  int? color, fill;
  bool bold = false, italic = false, underline = false, strike = false;
  double size = 11;
  String? font;
  String? horizontal, vertical; // as in the file, null: standard
  bool wrap = false;
  int indent = 0;

  /// degrees counterclockwise, 255: letters below each other
  int rotation = 0;
  CellLine? left, right, top, bottom;
}

/// Merged cells, 1-based and with both ends.
typedef Merge = ({int row1, int col1, int row2, int col2});

class SheetLayout {
  bool grid = true;
  double columnWidth = 8.43, rowHeight = 15; // characters and points

  /// only what differs from the standard; hidden is 0
  final Map<int, double> columns = {}, rows = {};
  final List<Merge> merges = [];
  final Map<int, int> _columnStyles = {}, _rowStyles = {};
  final Map<(int, int), int> _cells = {};
  final Map<(int, int), Merge> _merged = {};
  List<CellFormat> _formats = const [];
  int maxRow = 0, maxColumn = 0;

  double width(int col) => columns[col] ?? columnWidth;
  double height(int row) => rows[row] ?? rowHeight;

  CellFormat? format(int row, int col) {
    final i = _cells[(row, col)] ?? _rowStyles[row] ?? _columnStyles[col];
    return i == null || i >= _formats.length ? null : _formats[i];
  }

  Merge? merge(int row, int col) =>
      _merged[(row, col)] ??
      // wide ranges are not listed cell by cell
      (_wide.isEmpty ? null : _wide.where((m) => _in(m, row, col)).firstOrNull);
  final List<Merge> _wide = [];

  static bool _in(Merge m, int row, int col) =>
      row >= m.row1 && row <= m.row2 && col >= m.col1 && col <= m.col2;

  void _add(Merge m) {
    merges.add(m);
    maxRow = max(maxRow, m.row1);
    maxColumn = max(maxColumn, m.col1);
    if ((m.row2 - m.row1 + 1) * (m.col2 - m.col1 + 1) > 1000) {
      _wide.add(m);
      return;
    }
    for (var r = m.row1; r <= m.row2; r++) {
      for (var c = m.col1; c <= m.col2; c++) {
        _merged[(r, c)] = m;
      }
    }
  }
}

/// Layout of all sheets by name. A file with an unexpected structure is shown without its look, never refused.
Map<String, SheetLayout> readLayout(Uint8List bytes) {
  try {
    return _Reader(ZipDecoder().decodeBytes(bytes)).sheets();
  } catch (_) {
    return {};
  }
}

class _Reader {
  _Reader(this.zip);
  final Archive zip;
  List<int> theme = _office;
  List<int> palette = _indexed;

  String? _text(String name) {
    final f = zip.findFile(name);
    return f == null ? null : utf8.decode(f.content, allowMalformed: true);
  }

  Map<String, SheetLayout> sheets() {
    final targets = <String, String>{};
    for (final r in _parse('xl/_rels/workbook.xml.rels')) {
      if (r.localName != 'Relationship') continue;
      final t = r.getAttribute('Target') ?? '';
      targets[r.getAttribute('Id') ?? ''] = t.startsWith('/')
          ? t.substring(1)
          : 'xl/$t';
    }
    _readTheme();
    final formats = _styles(), result = <String, SheetLayout>{};
    for (final s in _parse('xl/workbook.xml')) {
      if (s.localName != 'sheet') continue;
      final id = s.attributes.where((a) => a.localName == 'id').firstOrNull;
      final xml = _text(targets[id?.value] ?? '');
      final name = s.getAttribute('name');
      if (xml == null || name == null) continue;
      result[name] = _sheet(xml, formats);
    }
    return result;
  }

  Iterable<XmlElement> _parse(String name) {
    final xml = _text(name);
    return xml == null
        ? const []
        : XmlDocument.parse(xml).descendants.whereType<XmlElement>();
  }

  static XmlElement? _child(XmlElement? e, String name) =>
      e?.childElements.where((c) => c.localName == name).firstOrNull;
  static bool _flag(XmlElement? e, String name, [String attribute = 'val']) {
    final c = _child(e, name);
    return c != null && _true(c.getAttribute(attribute) ?? '1');
  }

  static bool _true(String? v) => v == '1' || v == 'true';

  //*********** sheet ************

  SheetLayout _sheet(String xml, List<CellFormat> formats) {
    final s = SheetLayout().._formats = formats;
    var row = 0, col = 0, size = 0.0;
    var own = false; // height given in the file
    void endOfRow() {
      // rows with a large font get their height only when Excel saves them
      if (!own && size * 1.36 > s.rowHeight) s.rows[row] = size * 1.36;
    }

    for (final e in parseEvents(xml)) {
      if (e is! XmlStartElementEvent) continue;
      String? at(String name) {
        for (final a in e.attributes) {
          if (a.localName == name) return a.value;
        }
        return null;
      }

      final style = int.tryParse(at('s') ?? '');
      switch (e.localName) {
        case 'sheetView':
          if (at('showGridLines') case final v?) s.grid = _true(v);
        case 'sheetFormatPr':
          s.columnWidth =
              double.tryParse(at('defaultColWidth') ?? '') ??
              (int.tryParse(at('baseColWidth') ?? '') ?? 8) + 0.83;
          s.rowHeight =
              double.tryParse(at('defaultRowHeight') ?? '') ?? s.rowHeight;
        case 'col':
          final from = int.parse(at('min')!), to = int.parse(at('max')!);
          final width = _true(at('hidden'))
              ? 0.0
              : double.tryParse(at('width') ?? '');
          final i = int.tryParse(at('style') ?? '') ?? 0;
          for (var c = from; c <= min(to, 16384); c++) {
            if (width != null) s.columns[c] = width;
            if (i > 0) s._columnStyles[c] = i;
          }
          // formatted up to the last column of Excel: not a reason to show them all
          if (to - from < 100) s.maxColumn = max(s.maxColumn, to);
        case 'row':
          endOfRow();
          row = int.tryParse(at('r') ?? '') ?? row + 1;
          col = 0;
          size = 0;
          final height = _true(at('hidden'))
              ? 0.0
              : double.tryParse(at('ht') ?? '');
          own = height != null;
          if (own) s.rows[row] = height;
          if (style != null && _true(at('customFormat'))) {
            s._rowStyles[row] = style;
          }
        case 'c':
          final digits = RegExp(r'^[A-Z]+').stringMatch(at('r') ?? '');
          col = digits == null ? col + 1 : _column(digits);
          s._cells[(row, col)] = style ?? 0;
          if (style != null && style < formats.length && style > 0) {
            size = max(size, formats[style].size);
          }
        case 'mergeCell':
          final m = RegExp(
            r'^([A-Z]+)(\d+):([A-Z]+)(\d+)$',
          ).firstMatch(at('ref') ?? '');
          if (m == null) break;
          s._add((
            row1: int.parse(m[2]!),
            col1: _column(m[1]!),
            row2: int.parse(m[4]!),
            col2: _column(m[3]!),
          ));
      }
    }
    endOfRow();
    return s;
  }

  static int _column(String letters) =>
      letters.codeUnits.fold(0, (n, c) => n * 26 + c - 64);

  //*********** styles ************

  List<CellFormat> _styles() {
    final xml = _text('xl/styles.xml');
    if (xml == null) return const [];
    final root = XmlDocument.parse(xml).rootElement;
    List<XmlElement> list(String name) =>
        _child(root, name)?.childElements.toList() ?? const [];
    final own = _child(_child(root, 'colors'), 'indexedColors');
    if (own != null) {
      palette = [
        for (final c in own.childElements)
          _hex(c.getAttribute('rgb')) ?? 0xFF000000,
      ];
    }
    final fonts = list('fonts'), fills = list('fills');
    final borders = list('borders');
    XmlElement? part(List<XmlElement> l, XmlElement xf, String id) {
      final i = int.tryParse(xf.getAttribute(id) ?? '') ?? 0;
      return i < l.length ? l[i] : null;
    }

    return [
      for (final xf in list('cellXfs'))
        _format(
          part(fonts, xf, 'fontId'),
          part(fills, xf, 'fillId'),
          part(borders, xf, 'borderId'),
          _child(xf, 'alignment'),
        ),
    ];
  }

  CellFormat _format(
    XmlElement? font,
    XmlElement? fill,
    XmlElement? border,
    XmlElement? align,
  ) {
    int number(String name) =>
        double.tryParse(align?.getAttribute(name) ?? '')?.round() ?? 0;
    CellLine? line(String side, [String? other]) {
      final e = _child(border, side) ?? _child(border, other ?? side);
      final style = e?.getAttribute('style');
      return style == null || style == 'none'
          ? null
          : (style: style, color: _color(_child(e, 'color')));
    }

    final underline = _child(font, 'u');
    final angle = number('textRotation');
    return CellFormat()
      ..color = _color(_child(font, 'color'))
      ..bold = _flag(font, 'b')
      ..italic = _flag(font, 'i')
      ..strike = _flag(font, 'strike')
      ..underline = underline != null && underline.getAttribute('val') != 'none'
      ..size =
          double.tryParse(_child(font, 'sz')?.getAttribute('val') ?? '') ?? 11
      ..font = _child(font, 'name')?.getAttribute('val')
      ..fill = _fill(fill)
      ..horizontal = align?.getAttribute('horizontal')
      ..vertical = align?.getAttribute('vertical')
      ..wrap = _true(align?.getAttribute('wrapText'))
      ..indent = number('indent')
      ..rotation = angle > 90 && angle <= 180 ? 90 - angle : angle
      ..left = line('left', 'start')
      ..right = line('right', 'end')
      ..top = line('top')
      ..bottom = line('bottom');
  }

  int? _fill(XmlElement? e) {
    // of a gradient only its first colour
    final stop = _child(_child(e, 'gradientFill'), 'stop');
    if (stop != null) return _color(_child(stop, 'color'));
    final p = _child(e, 'patternFill'), type = p?.getAttribute('patternType');
    if (type == null || type == 'none') return null;
    final front = _color(_child(p, 'fgColor'));
    if (type == 'solid') return front;
    // patterns appear as the mixture of their two colours
    final share = switch (type) {
      'gray0625' => 0.0625,
      'gray125' => 0.125,
      'darkGray' => 0.75,
      'mediumGray' => 0.5,
      _ when type.startsWith('dark') => 0.5,
      _ => 0.25,
    };
    return _mix(
      _color(_child(p, 'bgColor')) ?? 0xFFFFFFFF,
      front ?? 0xFF000000,
      share,
    );
  }

  static int _mix(int a, int b, double share) {
    int part(int shift) {
      final x = a >> shift & 255, y = b >> shift & 255;
      return (x + (y - x) * share).round() << shift;
    }

    return 0xFF000000 | part(16) | part(8) | part(0);
  }

  //*********** colours ************

  static int? _hex(String? s) {
    final n = s == null || s.length < 6
        ? null
        : int.tryParse(s.substring(s.length - 6), radix: 16);
    return n == null ? null : 0xFF000000 | n;
  }

  int? _color(XmlElement? e) {
    if (e == null || _true(e.getAttribute('auto'))) return null;
    final index = int.tryParse(e.getAttribute('indexed') ?? '');
    final themed = int.tryParse(e.getAttribute('theme') ?? '');
    final c =
        _hex(e.getAttribute('rgb')) ??
        // the standard text colour of the theme is automatic: legible in the dark look, too
        (themed == 1 && e.getAttribute('tint') == null
            ? null
            : themed != null && themed < theme.length
            ? theme[themed]
            : index != null && index < palette.length
            ? palette[index]
            : null);
    final tint = double.tryParse(e.getAttribute('tint') ?? '') ?? 0;
    return c == null || tint == 0 ? c : _tinted(c, tint);
  }

  /// Excel changes the lightness of the colour (HLS) and keeps hue and saturation.
  static int _tinted(int c, double tint) {
    final r = (c >> 16 & 255) / 255, g = (c >> 8 & 255) / 255;
    final b = (c & 255) / 255;
    final hi = max(r, max(g, b)), lo = min(r, min(g, b)), d = hi - lo;
    final l = (hi + lo) / 2;
    final s = d == 0 ? 0.0 : d / (1 - (2 * l - 1).abs());
    final h = d == 0
        ? 0.0
        : hi == r
        ? (g - b) / d % 6
        : hi == g
        ? (b - r) / d + 2
        : (r - g) / d + 4;
    final light = tint < 0 ? l * (1 + tint) : l + (1 - l) * tint;
    final chroma = (1 - (2 * light - 1).abs()) * s;
    final x = chroma * (1 - (h % 2 - 1).abs()), m = light - chroma / 2;
    final (p, q, t) = switch (h.floor()) {
      0 => (chroma, x, 0.0),
      1 => (x, chroma, 0.0),
      2 => (0.0, chroma, x),
      3 => (0.0, x, chroma),
      4 => (x, 0.0, chroma),
      _ => (chroma, 0.0, x),
    };
    int part(double v) => ((v + m) * 255).round().clamp(0, 255);
    return 0xFF000000 | part(p) << 16 | part(q) << 8 | part(t);
  }

  void _readTheme() {
    final name = zip.files
        .map((f) => f.name)
        .where((n) => RegExp(r'^xl/theme/[^/]+\.xml$').hasMatch(n))
        .firstOrNull;
    if (name == null) return;
    final scheme = _parse(
      name,
    ).where((e) => e.localName == 'clrScheme').firstOrNull;
    final colors = {
      for (final e in scheme?.childElements ?? const <XmlElement>[])
        e.localName: _hex(
          e.childElements.firstOrNull?.getAttribute('lastClr') ??
              e.childElements.firstOrNull?.getAttribute('val'),
        ),
    };
    // in the order the file counts them: light and dark are swapped
    const order = [
      ...['lt1', 'dk1', 'lt2', 'dk2', 'accent1', 'accent2', 'accent3'],
      ...['accent4', 'accent5', 'accent6', 'hlink', 'folHlink'],
    ];
    theme = [for (final (i, n) in order.indexed) colors[n] ?? _office[i]];
  }

  static const _office = [
    ...[0xFFFFFFFF, 0xFF000000, 0xFFE7E6E6, 0xFF44546A, 0xFF4472C4, 0xFFED7D31],
    ...[0xFFA5A5A5, 0xFFFFC000, 0xFF5B9BD5, 0xFF70AD47, 0xFF0563C1, 0xFF954F72],
  ];

  static const _basic = [
    ...[0xFF000000, 0xFFFFFFFF, 0xFFFF0000, 0xFF00FF00],
    ...[0xFF0000FF, 0xFFFFFF00, 0xFFFF00FF, 0xFF00FFFF],
  ];

  /// colours of older files by number, 64 and above are automatic
  static const _indexed = [
    ..._basic,
    ..._basic,
    ...[0xFF800000, 0xFF008000, 0xFF000080, 0xFF808000, 0xFF800080, 0xFF008080],
    ...[0xFFC0C0C0, 0xFF808080, 0xFF9999FF, 0xFF993366, 0xFFFFFFCC, 0xFFCCFFFF],
    ...[0xFF660066, 0xFFFF8080, 0xFF0066CC, 0xFFCCCCFF, 0xFF000080, 0xFFFF00FF],
    ...[0xFFFFFF00, 0xFF00FFFF, 0xFF800080, 0xFF800000, 0xFF008080, 0xFF0000FF],
    ...[0xFF00CCFF, 0xFFCCFFFF, 0xFFCCFFCC, 0xFFFFFF99, 0xFF99CCFF, 0xFFFF99CC],
    ...[0xFFCC99FF, 0xFFFFCC99, 0xFF3366FF, 0xFF33CCCC, 0xFF99CC00, 0xFFFFCC00],
    ...[0xFFFF9900, 0xFFFF6600, 0xFF666699, 0xFF969696, 0xFF003366, 0xFF339966],
    ...[0xFF003300, 0xFF333300, 0xFF993300, 0xFF993366, 0xFF333399, 0xFF333333],
  ];
}
