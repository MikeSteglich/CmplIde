/// Table with fixed headers for large contents, with the keyboard and optionally with editing.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:two_dimensional_scrollables/two_dimensional_scrollables.dart';

import 'theme.dart';

class CellEdit {
  final int row;
  final int column;
  final String text;
  const CellEdit(this.row, this.column, this.text);
}

class DataGrid extends StatefulWidget {
  final int rowCount;
  final List<String> columns; // headers
  /// columns at the left that stay when scrolling, they are shown as headers of the rows
  final int headerColumns;
  final String Function(int row, int column) text;
  final bool Function(int row, int column) editable;
  final bool Function(int row, int column) numeric;

  /// changes from an input or a pasted range; false if they are refused
  final bool Function(List<CellEdit> edits)? onEdit;
  final void Function(int row, int column)? onSelect;

  const DataGrid({
    super.key,
    required this.rowCount,
    required this.columns,
    required this.text,
    this.headerColumns = 0,
    this.editable = _no,
    this.numeric = _no,
    this.onEdit,
    this.onSelect,
  });

  static bool _no(int row, int column) => false;

  @override
  State<DataGrid> createState() => DataGridState();
}

class DataGridState extends State<DataGrid> {
  static const _rowHeight = 28.0;
  final _focus = FocusNode();
  final _input = TextEditingController();
  final _inputFocus = FocusNode();
  final _vertical = ScrollController(), _horizontal = ScrollController();
  int row = -1, column = -1;
  bool _editing = false;
  late List<double> _widths;

  @override
  void initState() {
    super.initState();
    _widths = _measure();
    _inputFocus.addListener(_inputLeft);
  }

  @override
  void didUpdateWidget(DataGrid old) {
    super.didUpdateWidget(old);
    final w = _measure();
    // no jumping columns while values change
    if (w.length == _widths.length) {
      for (var i = 0; i < w.length; i++) {
        if (w[i] < _widths[i]) w[i] = _widths[i];
      }
    }
    _widths = w;
    if (row >= widget.rowCount || column >= widget.columns.length)
      row = column = -1;
  }

  List<double> _measure() {
    double width(String s) => 7.6 * s.length + 24;
    final n = widget.rowCount < 200 ? widget.rowCount : 200;
    return [
      for (var c = 0; c < widget.columns.length; c++)
        [
          for (var r = 0; r < n; r++) width(widget.text(r, c)),
          width(widget.columns[c]),
          64.0,
        ].reduce((a, b) => a > b ? a : b).clamp(64.0, 320.0),
    ];
  }

  @override
  void dispose() {
    _inputFocus.removeListener(_inputLeft);
    _focus.dispose();
    _input.dispose();
    _inputFocus.dispose();
    _vertical.dispose();
    _horizontal.dispose();
    super.dispose();
  }

  bool _canEdit(int r, int c) =>
      widget.onEdit != null && r >= 0 && widget.editable(r, c);

  void select(int r, int c, {bool focus = true}) {
    if (widget.rowCount == 0 || widget.columns.isEmpty) return;
    if (_editing) _commit();
    setState(() {
      row = r.clamp(0, widget.rowCount - 1);
      column = c.clamp(0, widget.columns.length - 1);
    });
    if (focus) _focus.requestFocus();
    widget.onSelect?.call(row, column);
    _show();
  }

  void _show() {
    void to(ScrollController s, double start, double end, double fixed) {
      if (!s.hasClients) return;
      final view = s.position.viewportDimension - fixed;
      final target = start < s.offset
          ? start
          : end > s.offset + view
          ? end - view
          : s.offset;
      if (target != s.offset)
        s.jumpTo(target.clamp(0, s.position.maxScrollExtent));
    }

    to(_vertical, row * _rowHeight, (row + 1) * _rowHeight, _rowHeight);
    if (column >= widget.headerColumns) {
      final h = widget.headerColumns;
      final start = _widths.sublist(h, column).fold(0.0, (a, b) => a + b);
      to(
        _horizontal,
        start,
        start + _widths[column],
        _widths.take(h).fold(0.0, (a, b) => a + b),
      );
    }
  }

  void _edit([String? text]) {
    if (!_canEdit(row, column)) return;
    _input.text = text ?? widget.text(row, column);
    _input.selection = text == null
        ? TextSelection(baseOffset: 0, extentOffset: _input.text.length)
        : TextSelection.collapsed(offset: text.length);
    setState(() => _editing = true);
    _inputFocus.requestFocus();
  }

  void _inputLeft() {
    if (_editing && !_inputFocus.hasFocus) _commit();
  }

  bool _commit() {
    if (!_editing) return true;
    final text = _input.text;
    final changed = text != widget.text(row, column);
    setState(() => _editing = false);
    return !changed || widget.onEdit!([CellEdit(row, column, text)]);
  }

  void _commitAndGo(int dr, int dc) {
    if (_commit()) {
      _move(dr, dc);
    } else {
      _focus.requestFocus();
    }
  }

  void _move(int dr, int dc) =>
      row < 0 ? select(0, widget.headerColumns) : select(row + dr, column + dc);

  KeyEventResult _key(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey, keys = HardwareKeyboard.instance;
    final command = keys.isMetaPressed || keys.isControlPressed;
    if (_editing) {
      if (k == LogicalKeyboardKey.escape) {
        setState(() => _editing = false);
        _focus.requestFocus();
      } else if (k == LogicalKeyboardKey.enter ||
          k == LogicalKeyboardKey.numpadEnter) {
        _commitAndGo(keys.isShiftPressed ? -1 : 1, 0);
      } else if (k == LogicalKeyboardKey.tab) {
        _commitAndGo(0, keys.isShiftPressed ? -1 : 1);
      } else {
        return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }
    if (command) {
      if (k == LogicalKeyboardKey.keyC && row >= 0) {
        Clipboard.setData(ClipboardData(text: widget.text(row, column)));
      } else if (k == LogicalKeyboardKey.keyV &&
          row >= 0 &&
          widget.onEdit != null) {
        _paste();
      } else if (k == LogicalKeyboardKey.home) {
        select(0, 0);
      } else if (k == LogicalKeyboardKey.end) {
        select(widget.rowCount - 1, widget.columns.length - 1);
      } else {
        return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }
    switch (k) {
      case LogicalKeyboardKey.arrowUp:
        _move(-1, 0);
      case LogicalKeyboardKey.arrowDown:
        _move(1, 0);
      case LogicalKeyboardKey.arrowLeft:
        _move(0, -1);
      case LogicalKeyboardKey.arrowRight:
        _move(0, 1);
      case LogicalKeyboardKey.pageUp:
        _move(-20, 0);
      case LogicalKeyboardKey.pageDown:
        _move(20, 0);
      case LogicalKeyboardKey.home:
        if (row >= 0) select(row, 0);
      case LogicalKeyboardKey.end:
        if (row >= 0) select(row, widget.columns.length - 1);
      case LogicalKeyboardKey.enter ||
          LogicalKeyboardKey.numpadEnter ||
          LogicalKeyboardKey.f2:
        _edit();
      case LogicalKeyboardKey.delete || LogicalKeyboardKey.backspace:
        if (_canEdit(row, column)) widget.onEdit!([CellEdit(row, column, '')]);
      default:
        final c = e.character;
        if (c == null ||
            c.isEmpty ||
            c.codeUnitAt(0) < 32 ||
            !_canEdit(row, column))
          return KeyEventResult.ignored;
        _edit(c);
    }
    return KeyEventResult.handled;
  }

  /// a range copied in Excel: columns separated by tabs, rows by line ends
  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (text == null || !mounted || row < 0) return;
    final lines = text
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n');
    if (lines.length > 1 && lines.last.isEmpty) lines.removeLast();
    final edits = <CellEdit>[];
    for (var r = 0; r < lines.length && row + r < widget.rowCount; r++) {
      final cells = lines[r].split('\t');
      for (
        var c = 0;
        c < cells.length && column + c < widget.columns.length;
        c++
      ) {
        if (_canEdit(row + r, column + c))
          edits.add(CellEdit(row + r, column + c, cells[c]));
      }
    }
    if (edits.isNotEmpty) widget.onEdit!(edits);
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _focus,
    onKeyEvent: _key,
    child: Scrollbar(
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
          pinnedRowCount: 1,
          pinnedColumnCount: widget.headerColumns,
          rowCount: widget.rowCount + 1,
          columnCount: widget.columns.length,
          rowBuilder: (_) =>
              const TableSpan(extent: FixedTableSpanExtent(_rowHeight)),
          columnBuilder: (c) =>
              TableSpan(extent: FixedTableSpanExtent(_widths[c])),
          cellBuilder: (context, v) =>
              TableViewCell(child: _cell(v.row - 1, v.column)),
        ),
      ),
    ),
  );

  Widget _cell(int r, int c) {
    final header = r < 0 || c < widget.headerColumns;
    final selected = r >= 0 && r == row && c == column;
    final numeric = widget.numeric(r < 0 ? 0 : r, c) && (widget.rowCount > 0);
    if (selected && _editing) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: Ui.surface,
          border: Border.all(color: Ui.accent, width: 2),
        ),
        child: TextField(
          controller: _input,
          focusNode: _inputFocus,
          style: const TextStyle(fontSize: 13, fontFeatures: Ui.tabular),
          textAlign: numeric ? TextAlign.right : TextAlign.left,
          decoration: const InputDecoration(
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          ),
        ),
      );
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: r < 0
          ? null
          : (_) {
              // the second click on the cell: editing (without waiting for a double click)
              final now = DateTime.now();
              final twice =
                  selected && now.difference(_lastTap).inMilliseconds < 400;
              _lastTap = now;
              twice ? _edit() : select(r, c);
            },
      child: Container(
        alignment: numeric && r >= 0 || numeric && c >= widget.headerColumns
            ? Alignment.centerRight
            : Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: header
              ? Ui.surfaceAlt
              : (_canEdit(r, c) || widget.onEdit == null
                    ? Ui.surface
                    : Ui.surfaceAlt),
          border: selected
              ? Border.all(color: Ui.accent, width: 2)
              : const Border(
                  right: BorderSide(color: Ui.border),
                  bottom: BorderSide(color: Ui.border),
                ),
        ),
        child: Text(
          r < 0 ? widget.columns[c] : widget.text(r, c),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13,
            fontWeight: header ? FontWeight.w600 : FontWeight.w400,
            color: header ? Ui.textMuted : Ui.text,
            fontFeatures: Ui.tabular,
          ),
        ),
      ),
    );
  }

  DateTime _lastTap = DateTime(0);
}
