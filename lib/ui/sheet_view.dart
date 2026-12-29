/// Excel file: formula field, cells and sheets.
library;

import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:two_dimensional_scrollables/two_dimensional_scrollables.dart';

import '../document.dart';
import '../i18n/strings.dart';
import '../xls/formula.dart';
import '../xls/layout.dart';
import '../xls/workbook.dart';
import '../xls/xlsdata.dart';
import 'cell_lines.dart';
import 'theme.dart';

/// Cells with a meaning in the XlsData file.
class SheetRange {
  final CellRange range;
  final Color color;
  final Color fill;
  const SheetRange(this.range, this.color, this.fill);
}

class SheetView extends StatefulWidget {
  final WorkbookFile file;
  final Strings strings;
  final List<SheetRange> ranges;
  const SheetView({
    super.key,
    required this.file,
    required this.strings,
    this.ranges = const [],
  });

  @override
  State<SheetView> createState() => SheetViewState();
}

class SheetViewState extends State<SheetView> {
  static const _headerHeight = 24.0, _headerWidth = 48.0;

  /// 1.2 times the size in Excel: pixels for a character of the column width, for a point of the row height and for a
  /// point of the font, which is wider than the one of Excel
  static const _character = 8.4, _point = 1.6, _fontPoint = 13 / 11;
  static Color get _reference => Color(Ui.dark ? 0xFFE89A5B : 0xFFC4611A);

  final _input = TextEditingController();
  final _focus = FocusNode();
  final _vertical = ScrollController(), _horizontal = ScrollController();
  bool _editing = false, _dragging = false;
  RangePick? _pick; // the one of the last build
  CellKey? _refFrom, _refTo; // reference the mouse inserts into the formula
  int _refStart = 0, _refStop = 0;
  (CellKey, DateTime)? _lastDown;
  String? _error;
  late int _reveal = _file.reveal;

  /// copied cells with their contents, to paste formulas with moved references
  static (String text, CellKey from, List<List<String>> cells)? _copied;

  WorkbookFile get _file => widget.file;
  Workbook get _book => _file.workbook;
  Strings get s => widget.strings;
  String get _sheet => _file.sheet ??= _book.sheets.first;
  SheetLayout get _layout => _book.layout(_sheet);
  CellKey? get _cell => _file.cell;
  bool get _mac => defaultTargetPlatform == TargetPlatform.macOS;

  @override
  void initState() {
    super.initState();
    _file.addListener(_changed);
    if (_cell != null) {
      _showContent();
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollTo());
    }
  }

  @override
  void didUpdateWidget(SheetView old) {
    super.didUpdateWidget(old);
    if (old.file != _file) {
      old.file.removeListener(_changed);
      _file.addListener(_changed);
      _editing = false;
      _showContent();
    } else if (old.strings != s && !_editing) {
      _showContent();
    }
  }

  @override
  void dispose() {
    _file.removeListener(_changed);
    _input.dispose();
    _focus.dispose();
    _vertical.dispose();
    _horizontal.dispose();
    super.dispose();
  }

  /// changed outside: solution, undo, choice of a range
  void _changed() {
    if (!mounted) return;
    if (_pick != _file.pick) {
      _pick = _file.pick;
      // the click that begins the choice ends an input as another cell does
      if (_pick != null && _editing) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) commit(move: false);
        });
      }
    }
    setState(() {
      if (_reveal != _file.reveal) {
        _reveal = _file.reveal;
        _editing = false;
        _refFrom = null;
        WidgetsBinding.instance.addPostFrameCallback((_) => _scrollTo());
      }
      if (!_editing) _showContent();
    });
  }

  // The field always has the focus, so that every keyboard layout and input method works. Its text is selected until
  // the user starts an input.
  void _showContent() {
    final t = _cell == null ? '' : _book.content(_cell!);
    _input.value = TextEditingValue(
      text: t,
      selection: TextSelection(baseOffset: 0, extentOffset: t.length),
    );
  }

  /// the cell that holds the content of merged cells
  CellKey _head(CellKey k) {
    final m = _book.layout(k.$1).merge(k.$2, k.$3);
    return m == null ? k : (k.$1, m.row1, m.col1);
  }

  /// the next cell in a direction, beyond merged cells and hidden rows and columns
  CellKey _next(CellKey k, int down, int right) {
    final l = _book.layout(k.$1), m = l.merge(k.$2, k.$3);
    var r = k.$2 + down, c = k.$3 + right;
    if (m != null) {
      if (down > 0) r = m.row2 + down;
      if (right > 0) c = m.col2 + right;
    }
    while (down != 0 && r > 1 && r < 1048576 && l.height(r) == 0) {
      r += down.sign;
    }
    while (right != 0 && c > 1 && c < 16384 && l.width(c) == 0) {
      c += right.sign;
    }
    return (k.$1, r.clamp(1, 1048576), c.clamp(1, 16384));
  }

  void _select(CellKey k, {bool extend = false}) {
    if (!extend) k = _head(k);
    setState(() {
      _editing = false;
      _refFrom = null;
      _error = null;
      if (!extend || _cell == null || _cell!.$1 != k.$1) _file.cell = k;
      _file.sheet = k.$1;
      _file.end = k;
      _showContent();
    });
    _file.selection.value++;
    // the field is still disabled before the first selection
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focus.requestFocus();
      _scrollTo();
    });
  }

  void _startEdit() {
    if (_cell == null || _editing) return;
    setState(() {
      _editing = true;
      _file.end = _cell;
      final t = _book.content(_cell!);
      _input.value = TextEditingValue(
        text: t,
        selection: TextSelection.collapsed(offset: t.length),
      );
    });
    _focus.requestFocus();
  }

  bool _change(void Function(Workbook w) f) {
    try {
      _error = null;
      _file.change(f);
      return true;
    } on XlsDataException catch (e) {
      setState(() => _error = s(e.key, e.args));
      return false;
    }
  }

  /// Ends the input and moves the selection. An unreadable formula stays in the field.
  bool commit({int down = 0, int right = 0, bool move = true}) {
    final k = _cell;
    if (!_editing || k == null) return true;
    final text = _input.text;
    if (text != _book.content(k)) {
      if (!_change((w) => w.edit({k: text}))) {
        _focus.requestFocus();
        return false;
      }
    }
    final unknown = _book.formula(k) != null && _book.raw(k) == '#NAME?';
    if (move) {
      _select(_next(k, down, right));
    } else {
      setState(() => _editing = false);
    }
    if (unknown) {
      setState(() => _error = s('xls.unknownName', {'cell': cellName(k)}));
    }
    return true;
  }

  Iterable<CellKey> _selection() sync* {
    final a = _cell, b = _file.end;
    if (a == null || b == null) return;
    // whole columns and rows end with the content
    final last = min(max(a.$2, b.$2), _book.rows(a.$1) + 1);
    for (var r = min(a.$2, b.$2); r <= last; r++) {
      for (var c = min(a.$3, b.$3); c <= max(a.$3, b.$3); c++) {
        yield (a.$1, r, c);
      }
    }
  }

  static bool _within(CellKey k, CellKey? a, CellKey? b) =>
      a != null &&
      b != null &&
      k.$1 == a.$1 &&
      k.$2 >= min(a.$2, b.$2) &&
      k.$2 <= max(a.$2, b.$2) &&
      k.$3 >= min(a.$3, b.$3) &&
      k.$3 <= max(a.$3, b.$3);

  void _copy({bool cut = false}) {
    final keys = _selection().toList();
    if (keys.isEmpty) return;
    final rows = <int, List<CellKey>>{};
    for (final k in keys) {
      (rows[k.$2] ??= []).add(k);
    }
    final text = rows.values
        .map((r) => r.map(_book.text).join('\t'))
        .join('\n');
    _copied = (
      text,
      keys.first,
      [
        for (final r in rows.values)
          [
            for (final k in r)
              _book.formula(k) == null
                  ? _book.content(k)
                  : '=${_book.formula(k)}',
          ],
      ],
    );
    Clipboard.setData(ClipboardData(text: text));
    if (cut) _change((w) => w.clear(keys));
  }

  /// cells of this app with moved references, else a range from Excel: columns separated by tabs, rows by line ends
  Future<void> _paste() async {
    var text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    final a = _cell, b = _file.end;
    if (text == null || a == null || b == null || !mounted) return;
    text = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final own = _copied != null && _copied!.$1 == text ? _copied : null;
    if (own == null && text.endsWith('\n')) {
      text = text.substring(0, text.length - 1);
    }
    final cells = own?.$3 ?? [for (final l in text.split('\n')) l.split('\t')];
    final row = min(a.$2, b.$2), col = min(a.$3, b.$3);
    // one cell fills the whole selection
    final fill = cells.length == 1 && cells.single.length == 1;
    final targets = fill
        ? _selection().toList()
        : [
            for (var r = 0; r < cells.length; r++)
              for (var c = 0; c < cells[r].length; c++)
                (a.$1, row + r, col + c),
          ];
    final input = <CellKey, String>{};
    for (final k in targets) {
      var v = fill ? cells[0][0] : cells[k.$2 - row][k.$3 - col];
      if (own != null && v.startsWith('=')) {
        final from = own.$2;
        final f = moved(
          v.substring(1),
          k.$2 - from.$2 - (fill ? 0 : k.$2 - row),
          k.$3 - from.$3 - (fill ? 0 : k.$3 - col),
        );
        v = '=${_book.language?.fromEnglish(f) ?? f}';
      }
      input[k] = v;
    }
    if (_change((w) => w.edit(input)) && !fill && targets.isNotEmpty) {
      setState(() {
        _file.cell = targets.first;
        _file.end = targets.last;
        _showContent();
      });
    }
  }

  //*********** mouse ************

  void _choose(CellKey from, CellKey to) {
    final p = _file.pick!;
    setState(() {
      p.from = from;
      p.to = to;
    });
    p.onPick(from, to);
    _scrollTo(to);
  }

  void _up() {
    if (_dragging && !_editing) _file.pick?.onDone();
    _dragging = false;
  }

  void _down(CellKey k) {
    if (_file.pick case final p? when !_editing) {
      _dragging = true;
      final extend = HardwareKeyboard.instance.isShiftPressed;
      return _choose(extend && p.from?.$1 == k.$1 ? p.from! : k, k);
    }
    final now = DateTime.now(), last = _lastDown;
    _lastDown = (k, now);
    if (_editing) {
      final caret = _input.selection.baseOffset;
      final again = _refFrom != null && caret == _refStop;
      if (again || expectsReference(_input.text, caret)) {
        if (!again) _refStart = _refStop = caret;
        _dragging = true;
        _refFrom = k;
        _insertReference(k);
        return;
      }
      if (k == _cell || !commit(move: false)) return;
    } else if (last != null &&
        last.$1 == k &&
        now.difference(last.$2) < const Duration(milliseconds: 400)) {
      _startEdit();
      return;
    }
    _dragging = true;
    _select(k, extend: HardwareKeyboard.instance.isShiftPressed);
  }

  void _over(CellKey k) {
    if (_file.pick case final p? when !_editing) {
      if (_dragging && p.from != null && k != p.to) _choose(p.from!, k);
      return;
    }
    if (!_dragging || k == (_editing ? _refTo : _file.end)) return;
    _editing ? _insertReference(k) : _select(k, extend: true);
  }

  void _insertReference(CellKey to) => setState(() {
    _refTo = to;
    final ref = reference(_refFrom!, to, _cell!.$1);
    final text = _input.text.replaceRange(_refStart, _refStop, ref);
    _refStop = _refStart + ref.length;
    _input.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: _refStop),
    );
    _focus.requestFocus();
  });

  //*********** keyboard ************

  KeyEventResult _key(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final key = e.logicalKey, h = HardwareKeyboard.instance;
    if (_editing) {
      if (key == LogicalKeyboardKey.escape) {
        _select(_cell!);
      } else if (key == LogicalKeyboardKey.tab) {
        commit(right: h.isShiftPressed ? -1 : 1);
      } else {
        return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }
    final k = _cell;
    if (k == null) return KeyEventResult.ignored;
    if (_mac ? h.isMetaPressed : h.isControlPressed && !h.isAltPressed) {
      switch (key) {
        case LogicalKeyboardKey.keyZ:
          h.isShiftPressed ? _file.redo() : _file.undo();
        case LogicalKeyboardKey.keyY:
          _file.redo();
        case LogicalKeyboardKey.keyC:
          _copy();
        case LogicalKeyboardKey.keyX:
          _copy(cut: true);
        case LogicalKeyboardKey.keyV:
          _paste();
        case LogicalKeyboardKey.home:
          _select((k.$1, 1, 1));
        case LogicalKeyboardKey.keyA:
          _select((k.$1, 1, 1));
          _select((
            k.$1,
            max(1, _book.rows(k.$1)),
            max(1, _book.cols(k.$1)),
          ), extend: true);
        default:
          return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }
    if (h.isMetaPressed || (h.isControlPressed && !h.isAltPressed)) {
      return KeyEventResult.ignored;
    }
    final enter =
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter;
    final step = switch (key) {
      LogicalKeyboardKey.arrowUp => (-1, 0),
      LogicalKeyboardKey.arrowDown => (1, 0),
      LogicalKeyboardKey.arrowLeft => (0, -1),
      LogicalKeyboardKey.arrowRight => (0, 1),
      LogicalKeyboardKey.pageUp => (-20, 0),
      LogicalKeyboardKey.pageDown => (20, 0),
      LogicalKeyboardKey.tab => (0, h.isShiftPressed ? -1 : 1),
      _ when enter => (h.isShiftPressed ? -1 : 1, 0),
      _ => null,
    };
    if (step != null) {
      final extend =
          h.isShiftPressed && !enter && key != LogicalKeyboardKey.tab;
      final from = extend ? _file.end! : k;
      _select(_next(from, step.$1, step.$2), extend: extend);
    } else if (key == LogicalKeyboardKey.home) {
      _select((k.$1, k.$2, 1));
    } else if (key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.backspace) {
      _change((w) => w.clear(_selection()));
    } else if (key == LogicalKeyboardKey.f2) {
      _startEdit();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  //*********** cells ************

  double _width(int c) => _layout.width(c) * _character;
  double _height(int r) => _layout.height(r) * _point;

  void _scrollTo([CellKey? to]) {
    final k = to ?? _file.end;
    if (mounted && k == null) {
      if (_vertical.hasClients) _vertical.jumpTo(0);
      if (_horizontal.hasClients) _horizontal.jumpTo(0);
    }
    if (!mounted || k == null || k.$1 != _sheet) return;
    void show(ScrollController c, double start, double size, double fixed) {
      if (!c.hasClients) return;
      final view = c.position.viewportDimension - fixed;
      final target = start < c.offset
          ? start
          : start + size > c.offset + view
          ? start + size - view
          : c.offset;
      if (target != c.offset) {
        c.jumpTo(target.clamp(0, max(0, c.position.maxScrollExtent)));
      }
    }

    final l = _layout;
    var y = (k.$2 - 1) * l.rowHeight;
    l.rows.forEach((r, h) => r < k.$2 ? y += h - l.rowHeight : null);
    show(_vertical, y * _point, _height(k.$2), _headerHeight);
    var x = 0.0;
    for (var c = 1; c < k.$3; c++) {
      x += _width(c);
    }
    show(_horizontal, x, _width(k.$3), _headerWidth);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _field(),
      if (_error != null)
        Container(
          color: Ui.errorLight,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Text(_error!, style: TextStyle(color: Ui.error)),
        ),
      const Divider(),
      Expanded(
        child: Listener(
          onPointerUp: (_) => _up(),
          onPointerCancel: (_) => _up(),
          child: _file.pick == null
              ? _table()
              : MouseRegion(
                  cursor: SystemMouseCursors.precise,
                  child: _table(),
                ),
        ),
      ),
      const Divider(),
      _sheets(),
    ],
  );

  Widget _field() => Padding(
    padding: const EdgeInsets.fromLTRB(12, 5, 8, 5),
    child: Row(
      children: [
        SizedBox(
          width: 62,
          child: Text(
            _cell == null ? '' : '${columnName(_cell!.$3)}${_cell!.$2}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        Expanded(
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _key,
            child: TextField(
              key: const ValueKey('formula'),
              controller: _input,
              focusNode: _focus,
              enabled: _cell != null,
              showCursor: _editing,
              onTap: () => setState(() => _editing = true),
              onChanged: (_) => setState(() {
                _editing = true;
                _refFrom = null;
              }),
              // the mouse inserts references while the field keeps the focus
              onTapOutside: (_) {},
              onEditingComplete: () => commit(
                down: HardwareKeyboard.instance.isShiftPressed ? -1 : 1,
              ),
              style: const TextStyle(fontSize: 13, fontFeatures: Ui.tabular),
              decoration: InputDecoration(
                hintText: _cell == null ? null : s('xls.cellHint'),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 6,
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _table() {
    final sheet = _sheet;
    final ranges = [
      for (final r in widget.ranges)
        if (_book.sheetName(r.range.sheet) == sheet) r,
    ];
    final end = _file.end?.$1 == sheet ? _file.end : null;
    final layout = _layout;
    final columns =
        max(
          max(max(_book.cols(sheet), layout.maxColumn) + 6, 14),
          (end?.$3 ?? 0) + 3,
        ) +
        1;
    final rows =
        max(
          max(max(_book.rows(sheet), layout.maxRow) + 20, 40),
          (end?.$2 ?? 0) + 10,
        ) +
        1;
    return Scrollbar(
      controller: _vertical,
      child: Scrollbar(
        controller: _horizontal,
        notificationPredicate: (n) => n.metrics.axis == Axis.horizontal,
        child: TableView.builder(
          verticalDetails: ScrollableDetails.vertical(
            controller: _vertical,
            physics: const ClampingScrollPhysics(),
          ),
          horizontalDetails: ScrollableDetails.horizontal(
            controller: _horizontal,
            physics: const ClampingScrollPhysics(),
          ),
          diagonalDragBehavior: DiagonalDragBehavior.free,
          pinnedColumnCount: 1,
          pinnedRowCount: 1,
          columnCount: columns,
          rowCount: rows,
          columnBuilder: (c) => TableSpan(
            extent: FixedTableSpanExtent(c == 0 ? _headerWidth : _width(c)),
          ),
          rowBuilder: (r) => TableSpan(
            extent: FixedTableSpanExtent(r == 0 ? _headerHeight : _height(r)),
          ),
          cellBuilder: (context, v) {
            if (v.row == 0 || v.column == 0) {
              return TableViewCell(child: _header(v.row, v.column));
            }
            final m = layout.merge(v.row, v.column);
            if (m == null && (_height(v.row) == 0 || _width(v.column) == 0)) {
              return const TableViewCell(child: SizedBox.shrink());
            }
            return TableViewCell(
              rowMergeStart: m?.row1,
              rowMergeSpan: m == null
                  ? null
                  : min(m.row2, rows - 1) - m.row1 + 1,
              columnMergeStart: m?.col1,
              columnMergeSpan: m == null
                  ? null
                  : min(m.col2, columns - 1) - m.col1 + 1,
              child: _cellBox(
                (sheet, m?.row1 ?? v.row, m?.col1 ?? v.column),
                m,
                ranges,
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _header(int r, int c) {
    final a = _cell, b = _file.end;
    final marked =
        a != null &&
        b != null &&
        a.$1 == _sheet &&
        (r == 0
            ? c >= min(a.$3, b.$3) && c <= max(a.$3, b.$3)
            : r >= min(a.$2, b.$2) && r <= max(a.$2, b.$2));
    return Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: marked && r + c > 0 ? Ui.accentLight : Ui.surfaceAlt,
        border: Border(
          right: BorderSide(color: Ui.border),
          bottom: BorderSide(color: Ui.border),
        ),
      ),
      child: Text(
        r == 0 ? (c == 0 ? '' : columnName(c)) : '$r',
        style: TextStyle(
          fontSize: 12,
          color: marked ? Ui.accent : Ui.textSecondary,
        ),
      ),
    );
  }

  static Color? _color(int? c) => c == null ? null : Color(c);

  /// Families the app does not have fall back to its own font.
  static String? _family(String? name) =>
      name != null &&
          RegExp(
            'courier|consolas|mono|menlo|monaco',
            caseSensitive: false,
          ).hasMatch(name)
      ? 'Roboto Mono'
      : null;

  TextStyle _textStyle(CellFormat? f, Color? color) => TextStyle(
    fontSize: (f?.size ?? 11) * _fontPoint,
    fontFamily: _family(f?.font),
    color: color,
    fontWeight: f?.bold ?? false ? FontWeight.w700 : null,
    fontStyle: f?.italic ?? false ? FontStyle.italic : null,
    decoration: TextDecoration.combine([
      if (f?.underline ?? false) TextDecoration.underline,
      if (f?.strike ?? false) TextDecoration.lineThrough,
    ]),
    decorationColor: color,
    fontFeatures: Ui.tabular,
  );

  static const _padding = 5.0, _indent = 10.0;

  /// Text longer than its cell continues over the empty cells to its right, as in Excel. Returns its last column.
  int _reach(CellKey k) {
    final state = (_book, _book.revision, _book.language, _sheet);
    if (state != _reachOf) {
      _reachOf = state;
      _reaches.clear();
    }
    return _reaches[k] ??= _measure(k);
  }

  final Map<CellKey, int> _reaches = {};
  Object? _reachOf;

  int _measure(CellKey k) {
    final f = _book.format(k), l = _layout;
    if (_book.text(k).isEmpty ||
        _book.isNumber(k) ||
        _book.isDate(k) ||
        _book.isError(k) ||
        (f?.wrap ?? false) ||
        (f?.rotation ?? 0) != 0 ||
        !const {null, 'general', 'left'}.contains(f?.horizontal) ||
        l.merge(k.$2, k.$3) != null) {
      return k.$3;
    }
    final painter = TextPainter(
      text: TextSpan(
        text: _book.text(k),
        style: DefaultTextStyle.of(context).style.merge(_textStyle(f, null)),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    var rest =
        painter.width +
        2 * _padding +
        (f?.indent ?? 0) * _indent -
        _width(k.$3);
    painter.dispose();
    var c = k.$3;
    while (rest > 0 &&
        c < k.$3 + 40 &&
        _book.text((k.$1, k.$2, c + 1)).isEmpty &&
        l.merge(k.$2, c + 1) == null) {
      rest -= _width(++c);
    }
    return c;
  }

  /// column whose text continues over [k], 0 without one
  int _origin(CellKey k) {
    if (_book.text(k).isNotEmpty) return 0;
    for (var c = k.$3 - 1; c > 0 && c > k.$3 - 40; c--) {
      if (_book.text((k.$1, k.$2, c)).isEmpty) continue;
      return _reach((k.$1, k.$2, c)) >= k.$3 ? c : 0;
    }
    return 0;
  }

  Widget _content(CellKey k, CellFormat? f, Color? fill) {
    final editing = _editing && k == _cell;
    final text = editing ? _input.text : _book.text(k);
    if (text.isEmpty) return const SizedBox.expand();
    final number = !editing && _book.isNumber(k), error = _book.isError(k);
    final x = editing
        ? -1.0
        : switch (f?.horizontal) {
            'left' || 'fill' || 'justify' || 'distributed' => -1.0,
            'right' => 1.0,
            'center' || 'centerContinuous' => 0.0,
            _ =>
              _book.isBool(k) || error
                  ? 0.0
                  : number || _book.isDate(k)
                  ? 1.0
                  : -1.0,
          };
    final y = switch (f?.vertical) {
      'top' || 'justify' => -1.0,
      'center' || 'distributed' => 0.0,
      _ => 1.0,
    };
    final wrap = !editing && (f?.wrap ?? false);
    final angle = editing ? 0 : f?.rotation ?? 0;
    Widget w = Text(
      angle == 255
          ? text.characters.join('\n')
          : wrap
          ? text
          : text.replaceAll('\n', ' '),
      maxLines: wrap || angle == 255 ? null : 1,
      softWrap: wrap,
      overflow: TextOverflow.visible,
      textAlign: x < 0
          ? TextAlign.left
          : x > 0
          ? TextAlign.right
          : TextAlign.center,
      style: _textStyle(
        f,
        error
            ? Ui.error
            : _book.isRed(k)
            ? Ui.cellText(const Color(0xFFFF0000), fill)
            : Ui.cellText(_color(f?.color), fill),
      ),
    );
    if (angle == 90 || angle == -90) {
      w = RotatedBox(quarterTurns: angle == 90 ? 3 : 1, child: w);
    } else if (angle != 0 && angle != 255) {
      w = Transform.rotate(angle: -angle * pi / 180, child: w);
    } else if (number && !wrap) {
      // all digits stay visible in a narrow column
      w = FittedBox(fit: BoxFit.scaleDown, child: w);
    }
    final indent = (f?.indent ?? 0) * _indent;
    final reach = _reach(k);
    var over = 0.0;
    for (var c = k.$3 + 1; c <= reach; c++) {
      over += _width(c);
    }
    final box = Padding(
      padding: EdgeInsets.fromLTRB(
        _padding + (x < 0 ? indent : 0),
        1,
        _padding + (x > 0 ? indent : 0),
        y > 0 ? 3 : 1,
      ),
      child: Align(alignment: Alignment(x, y), child: w),
    );
    return LayoutBuilder(
      builder: (context, size) => OverflowBox(
        alignment: Alignment.centerLeft,
        minWidth: size.maxWidth + over,
        maxWidth: size.maxWidth + over,
        child: ClipRect(
          child: number || wrap || angle != 0
              ? box
              : OverflowBox(
                  alignment: Alignment(x, 0),
                  maxWidth: double.infinity,
                  minWidth: size.maxWidth + over,
                  child: box,
                ),
        ),
      ),
    );
  }

  /// belongs to the cells chosen for a field outside
  bool _picked(CellKey k, int row2, int col2) {
    final a = _file.pick?.from, b = _file.pick?.to;
    return a != null &&
        b != null &&
        a.$1 == k.$1 &&
        k.$2 <= max(a.$2, b.$2) &&
        row2 >= min(a.$2, b.$2) &&
        k.$3 <= max(a.$3, b.$3) &&
        col2 >= min(a.$3, b.$3);
  }

  Widget _cellBox(CellKey k, Merge? merge, List<SheetRange> ranges) {
    final l = _layout, f = _book.format(k);
    final row2 = merge?.row2 ?? k.$2, col2 = merge?.col2 ?? k.$3;
    final r = ranges.where((r) => r.range.contains(k.$2, k.$3)).firstOrNull;
    final fill = _color(f?.fill);
    // the outline of a range stays visible in cells with their own colour
    BorderSide side(bool edge) =>
        edge ? BorderSide(color: r!.color, width: 1.5) : BorderSide.none;
    final a = _file.pick?.from, b = _file.pick?.to;
    BorderSide picked(bool edge) =>
        edge ? BorderSide(color: Ui.ok, width: 2) : BorderSide.none;
    final next = l.format(k.$2, col2 + 1), below = l.format(row2 + 1, k.$3);
    // text continuing over the edge hides the line there
    final from = merge != null ? 0 : _origin(k);
    final through =
        merge == null && _reach(from == 0 ? k : (k.$1, k.$2, from)) > k.$3;
    return MouseRegion(
      onEnter: (_) => _over(k),
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) {
          if (e.buttons == kPrimaryButton ||
              e.kind == PointerDeviceKind.touch) {
            _down(k);
          }
        },
        child: Container(
          decoration: BoxDecoration(
            color: _book.isError(k) ? Ui.errorLight : fill ?? r?.fill,
          ),
          foregroundDecoration: _picked(k, row2, col2)
              ? BoxDecoration(
                  color: Ui.ok.withValues(alpha: 0.18),
                  border: Border(
                    top: picked(k.$2 <= min(a!.$2, b!.$2)),
                    bottom: picked(row2 >= max(a.$2, b.$2)),
                    left: picked(k.$3 <= min(a.$3, b.$3)),
                    right: picked(col2 >= max(a.$3, b.$3)),
                  ),
                )
              : k == _cell
              ? BoxDecoration(border: Border.all(color: Ui.accent, width: 2))
              : _editing && _refFrom != null && _within(k, _refFrom, _refTo)
              ? BoxDecoration(border: Border.all(color: _reference, width: 2))
              : BoxDecoration(
                  color: !_editing && _within(k, _cell, _file.end)
                      ? Ui.cells
                      : null,
                  border: r == null
                      ? null
                      : Border(
                          top: side(k.$2 == r.range.row1),
                          bottom: side(row2 == r.range.row2),
                          left: side(k.$3 == r.range.col1),
                          right: side(col2 == r.range.col2),
                        ),
                ),
          child: CustomPaint(
            painter: CellLines(
              left: k.$3 == 1 ? f?.left : null,
              top: k.$2 == 1 ? f?.top : null,
              right: CellLines.stronger(
                l.format(k.$2, col2)?.right,
                next?.left,
              ),
              bottom: CellLines.stronger(
                l.format(row2, k.$3)?.bottom,
                below?.top,
              ),
              corner: CellLines.stronger(
                l.format(row2 + 1, k.$3 - 1)?.right,
                below?.left,
              ),
              grid: l.grid ? Ui.border : null,
              // as in Excel, a colour covers the grid
              gridRight: !through && fill == null && next?.fill == null,
              gridBottom: fill == null && below?.fill == null,
            ),
            child: _content(k, f, fill ?? r?.fill),
          ),
        ),
      ),
    );
  }

  void _showSheet(String name) {
    setState(() {
      _file.sheet = name;
      if (!_editing) {
        _file.cell = _file.end = null;
        _error = null;
        _showContent();
      }
    });
    if (_vertical.hasClients) _vertical.jumpTo(0);
    if (_horizontal.hasClients) _horizontal.jumpTo(0);
  }

  Widget _sheets() => Container(
    height: 34,
    color: Ui.surfaceAlt,
    child: ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      children: [
        for (final name in _book.sheets)
          InkWell(
            onTap: () => _showSheet(name),
            child: Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: name == _sheet
                  ? BoxDecoration(
                      color: Ui.surface,
                      border: Border.all(color: Ui.inputBorder),
                      borderRadius: BorderRadius.circular(4),
                    )
                  : null,
              child: Text(
                name,
                style: TextStyle(
                  fontWeight: name == _sheet ? FontWeight.w600 : null,
                  color: name == _sheet ? Ui.text : Ui.textSecondary,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
