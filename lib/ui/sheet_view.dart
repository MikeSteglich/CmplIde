/// Excel file: formula field, cells and sheets.
library;

import 'dart:math';

import 'package:excel_plus/excel_plus.dart' show CellStyle, HorizontalAlign;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:two_dimensional_scrollables/two_dimensional_scrollables.dart';

import '../document.dart';
import '../i18n/strings.dart';
import '../xls/formula.dart';
import '../xls/workbook.dart';
import '../xls/xlsdata.dart';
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
  static const _rowHeight = 24.0, _headerWidth = 48.0;
  static Color get _reference => Color(Ui.dark ? 0xFFE89A5B : 0xFFC4611A);

  final _input = TextEditingController();
  final _focus = FocusNode();
  final _vertical = ScrollController(), _horizontal = ScrollController();
  bool _editing = false, _dragging = false;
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

  void _select(CellKey k, {bool extend = false}) {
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
      _select((k.$1, max(1, k.$2 + down), max(1, k.$3 + right)));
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
        v = '=${_book.german ? toGerman(f) : f}';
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

  void _down(CellKey k) {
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
      _select((
        k.$1,
        (from.$2 + step.$1).clamp(1, 1048576),
        (from.$3 + step.$2).clamp(1, 16384),
      ), extend: extend);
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

  double _width(int c) =>
      ((_book.columnWidth(_sheet, c) ?? 10) * 7.5).clamp(36.0, 420.0);

  void _scrollTo() {
    final k = _file.end;
    if (mounted && k == null) {
      if (_vertical.hasClients) _vertical.jumpTo(0);
      if (_horizontal.hasClients) _horizontal.jumpTo(0);
    }
    if (!mounted || k == null || k.$1 != _sheet) return;
    void to(ScrollController c, double start, double size, double fixed) {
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

    to(_vertical, (k.$2 - 1) * _rowHeight, _rowHeight, _rowHeight);
    var x = 0.0;
    for (var c = 1; c < k.$3; c++) {
      x += _width(c);
    }
    to(_horizontal, x, _width(k.$3), _headerWidth);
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
          onPointerUp: (_) => _dragging = false,
          onPointerCancel: (_) => _dragging = false,
          child: _table(),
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
          columnCount:
              max(max(_book.cols(sheet) + 6, 14), (end?.$3 ?? 0) + 3) + 1,
          rowCount:
              max(max(_book.rows(sheet) + 20, 40), (end?.$2 ?? 0) + 10) + 1,
          columnBuilder: (c) => TableSpan(
            extent: FixedTableSpanExtent(c == 0 ? _headerWidth : _width(c)),
          ),
          rowBuilder: (_) =>
              const TableSpan(extent: FixedTableSpanExtent(_rowHeight)),
          cellBuilder: (context, v) => TableViewCell(
            child: v.row == 0 || v.column == 0
                ? _header(v.row, v.column)
                : _cellBox((sheet, v.row, v.column), ranges),
          ),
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

  static Color? _color(String hex) {
    final n = int.tryParse(hex, radix: 16);
    return n == null || hex.length < 6
        ? null
        : Color(hex.length == 6 ? 0xFF000000 | n : n);
  }

  Widget _cellBox(CellKey k, List<SheetRange> ranges) {
    final editing = _editing && k == _cell;
    final CellStyle? style = _book.style(k);
    final text = editing ? _input.text : _book.text(k);
    final r = ranges.where((r) => r.range.contains(k.$2, k.$3)).firstOrNull;
    final fill = style?.fillPattern == null
        ? null
        : _color(style!.backgroundColor.colorHex);
    final align = editing
        ? Alignment.centerLeft
        : switch (style?.horizontalAlignment) {
            HorizontalAlign.Right => Alignment.centerRight,
            HorizontalAlign.Center => Alignment.center,
            _ =>
              _book.isNumber(k) ? Alignment.centerRight : Alignment.centerLeft,
          };
    final line = BorderSide(color: Ui.border);
    // the outline of a range stays visible in cells with their own colour
    BorderSide side(bool edge) =>
        edge ? BorderSide(color: r!.color, width: 1.5) : BorderSide.none;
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
          padding: const EdgeInsets.symmetric(horizontal: 5),
          alignment: align,
          decoration: BoxDecoration(
            color: _book.isError(k) ? Ui.errorLight : fill ?? r?.fill,
            border: Border(right: line, bottom: line),
          ),
          foregroundDecoration: k == _cell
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
                          bottom: side(k.$2 == r.range.row2),
                          left: side(k.$3 == r.range.col1),
                          right: side(k.$3 == r.range.col2),
                        ),
                ),
          child: Text(
            text,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.clip,
            style: TextStyle(
              fontSize: 13,
              color: _book.isError(k)
                  ? Ui.error
                  : Ui.cellText(
                      _color(style?.fontColor.colorHex ?? ''),
                      fill ?? r?.fill,
                    ),
              fontWeight: style?.isBold ?? false ? FontWeight.w600 : null,
              fontStyle: style?.isItalic ?? false ? FontStyle.italic : null,
              fontFeatures: Ui.tabular,
            ),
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
