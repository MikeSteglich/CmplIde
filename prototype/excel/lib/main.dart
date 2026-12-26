import 'dart:math';

import 'package:excel_plus/excel_plus.dart' show HorizontalAlign;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:two_dimensional_scrollables/two_dimensional_scrollables.dart';

import 'formula.dart';
import 'platform_io.dart' if (dart.library.js_interop) 'platform_web.dart' as platform;
import 'project.dart';
import 'workbook.dart';
import 'xlsdata.dart';

void main() => runApp(const PrototypeApp());

class PrototypeApp extends StatelessWidget {
  const PrototypeApp({super.key, this.solve});
  final Future<(String, String)> Function(String model, String cmplData)? solve;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Cmpl Studio, Excel-Prototyp',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: const Color(0xFF1F5FA8), visualDensity: VisualDensity.compact),
    home: MainWindow(solve: solve ?? platform.solve),
  );
}

const _inputColor = Color(0xFFDCE9F8), _outputColor = Color(0xFFDDF1DE), _errorColor = Color(0xFFF9D6D5), _refColor = Color(0xFFC4611A);

class MainWindow extends StatefulWidget {
  const MainWindow({super.key, required this.solve});
  final Future<(String, String)> Function(String model, String cmplData) solve;
  @override
  State<MainWindow> createState() => _MainWindowState();
}

class _MainWindowState extends State<MainWindow> {
  Project? _project;
  String _sheet = '', _status = 'Beispiel laden oder eine XlsData-Datei öffnen.', _bottom = '';
  bool _error = false, _busy = false;
  CellKey? _selected, _end; // active cell and opposite corner of the selection
  bool _german = WidgetsBinding.instance.platformDispatcher.locale.languageCode == 'de';
  bool _editing = false, _dragging = false;
  CellKey? _refFrom, _refTo; // reference that the mouse inserts into the formula
  int _refStart = 0, _refStop = 0;
  (CellKey, DateTime)? _lastDown;
  final _edit = TextEditingController();
  final _editFocus = FocusNode();

  @override
  void dispose() {
    _edit.dispose();
    _editFocus.dispose();
    super.dispose();
  }

  Future<void> _guard(Future<void> Function() f) async {
    setState(() => _busy = true);
    try {
      await f();
      _error = false;
    } catch (e) {
      _status = '$e'.replaceFirst('Exception: ', '');
      _error = true;
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _open(Future<Map<String, Uint8List>?> Function() read) => _guard(() async {
    final files = await read();
    if (files == null) return;
    final p = Project.open(await XlsDataLib.load(), files);
    final first = p.workbook.sheetName(p.plan.ranges.isEmpty ? p.plan.sheet : p.plan.ranges.first.sheet);
    p.workbook.german = _german;
    _project = p;
    _sheet = first;
    _selected = _end = null;
    _editing = false;
    _refFrom = null;
    _bottom = '';
    _edit.clear();
    _status = '${p.name}.xdat mit ${p.fileName} geöffnet, Blätter: ${p.workbook.sheets.length}.';
  });

  Future<Map<String, Uint8List>> _example() async => {
    for (final n in ['Beispiel.xdat', 'Beispiel.cmpl', 'Beispiel.xlsx']) n: (await rootBundle.load('example/$n')).buffer.asUint8List(),
  };

  Future<void> _solve() => _guard(() async {
    final p = _project!, w = Stopwatch()..start();
    final data = p.cmplData();
    final (csol, out) = await widget.solve(p.model, data);
    final n = p.applySolution(csol);
    final head = RegExp(r'<solution [^>]*').firstMatch(csol)?[0] ?? '';
    String attr(String a) => RegExp('$a="([^"]*)"').firstMatch(head)?[1] ?? '';
    _status = '${attr('status')}, Zielwert ${attr('value')}. $n Zellen aktualisiert (${w.elapsedMilliseconds} ms). Noch nicht gespeichert.';
    _bottom = out;
  });

  Future<void> _save() => _guard(() async {
    final p = _project!, data = p.workbook.save(p.lib);
    final base = p.fileName.replaceFirst(RegExp(r'\.xlsx$', caseSensitive: false), '');
    final path = await platform.saveBytes('$base-neu.xlsx', data);
    if (path == null) return;
    p.workbook.saved(data);
    _status = 'Gespeichert: $path';
  });

  String _content(CellKey k) => _project!.workbook.content(k);

  // The field always has the focus, so that every keyboard layout and input
  // method works. Its text is selected until the user starts an input.
  void _showContent() {
    final t = _content(_selected!);
    _edit.value = TextEditingValue(
      text: t,
      selection: TextSelection(baseOffset: 0, extentOffset: t.length),
    );
  }

  void _select(CellKey k, {bool extend = false}) {
    setState(() {
      _editing = false;
      _refFrom = null;
      if (!extend || _selected == null || _selected!.$1 != k.$1) _selected = k;
      _end = k;
      _showContent();
    });
    // the field is still disabled before the first selection
    WidgetsBinding.instance.addPostFrameCallback((_) => _editFocus.requestFocus());
  }

  void _startEdit() {
    if (_selected == null || _editing) return;
    setState(() {
      _editing = true;
      _end = _selected;
      final t = _content(_selected!);
      _edit.value = TextEditingValue(
        text: t,
        selection: TextSelection.collapsed(offset: t.length),
      );
    });
    _editFocus.requestFocus();
  }

  /// Ends the input and moves the selection. An unreadable formula stays in the field.
  bool _commit({int down = 0, int right = 0, bool move = true}) {
    final k = _selected!, w = _project!.workbook;
    if (_edit.text == _content(k)) {
      if (move) _select((k.$1, k.$2 + down, k.$3 + right));
      _editing = false;
      return true;
    }
    try {
      w.edit(k, _edit.text);
      _error = w.text(k) == '#NAME?';
      _status = _error
          ? '${cellName(k)}: unbekannter Name oder unbekannte Funktion. Funktionen bitte ${w.german ? 'deutsch eingeben, zum Beispiel SUMME' : 'englisch eingeben, zum Beispiel SUM'}.'
          : '${cellName(k)} geändert, Formeln neu berechnet.';
    } catch (e) {
      setState(() {
        _status = '$e'.replaceFirst('Exception: ', '');
        _error = true;
      });
      _editFocus.requestFocus();
      return false;
    }
    setState(() => _editing = false);
    if (move) {
      _sheet = k.$1;
      _select((k.$1, k.$2 + down, k.$3 + right));
    }
    return true;
  }

  Iterable<CellKey> _selection() sync* {
    final a = _selected, b = _end;
    if (a == null || b == null) return;
    for (var r = min(a.$2, b.$2); r <= max(a.$2, b.$2); r++) {
      for (var c = min(a.$3, b.$3); c <= max(a.$3, b.$3); c++) {
        yield (a.$1, r, c);
      }
    }
  }

  static bool _within(CellKey k, CellKey? a, CellKey? b) =>
      a != null && b != null && k.$1 == a.$1 && k.$2 >= min(a.$2, b.$2) && k.$2 <= max(a.$2, b.$2) && k.$3 >= min(a.$3, b.$3) && k.$3 <= max(a.$3, b.$3);

  void _clear() {
    try {
      final n = _project!.workbook.clear(_selection());
      _status = n == 1 ? 'Inhalt gelöscht, Formeln neu berechnet.' : '$n Zellen gelöscht, Formeln neu berechnet.';
      _error = false;
    } catch (e) {
      _status = '$e'.replaceFirst('Exception: ', '');
      _error = true;
    }
    setState(_showContent);
  }

  void _setLanguage(bool german) => setState(() {
    _german = german;
    _project?.workbook.german = german;
    if (_selected != null) _showContent();
  });

  /// Takes over a pending input before [f].
  void _finish(Future<void> Function() f) {
    if (!_editing || _commit()) f();
  }

  // Mouse in the grid

  void _down(CellKey k) {
    if (_busy) return;
    final now = DateTime.now(), last = _lastDown;
    _lastDown = (k, now);
    if (_editing) {
      final caret = _edit.selection.baseOffset, again = _refFrom != null && caret == _refStop;
      if (again || expectsReference(_edit.text, caret)) {
        if (!again) _refStart = _refStop = caret;
        _dragging = true;
        _refFrom = k;
        _insertReference(k);
        return;
      }
      if (!_commit(move: false)) return;
    } else if (last != null && last.$1 == k && now.difference(last.$2) < const Duration(milliseconds: 400)) {
      _startEdit();
      return;
    }
    _dragging = true;
    _select(k, extend: HardwareKeyboard.instance.isShiftPressed);
  }

  void _over(CellKey k) {
    if (!_dragging) return;
    _editing ? _insertReference(k) : _select(k, extend: true);
  }

  void _insertReference(CellKey to) => setState(() {
    _refTo = to;
    final ref = reference(_refFrom!, to, _selected!.$1);
    final text = _edit.text.replaceRange(_refStart, _refStop, ref);
    _refStop = _refStart + ref.length;
    _edit.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: _refStop),
    );
    _editFocus.requestFocus();
  });

  // Keyboard

  KeyEventResult _gridKey(KeyEvent e) {
    final k = _selected, key = e.logicalKey, h = HardwareKeyboard.instance;
    if (e is KeyUpEvent || k == null || _busy || h.isMetaPressed || (h.isControlPressed && !h.isAltPressed)) return KeyEventResult.ignored;
    final step = switch (key) {
      LogicalKeyboardKey.arrowUp => (-1, 0),
      LogicalKeyboardKey.arrowDown => (1, 0),
      LogicalKeyboardKey.arrowLeft => (0, -1),
      LogicalKeyboardKey.arrowRight => (0, 1),
      LogicalKeyboardKey.tab => (0, h.isShiftPressed ? -1 : 1),
      LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter => (h.isShiftPressed ? -1 : 1, 0),
      _ => null,
    };
    if (step != null) {
      final extend = h.isShiftPressed && key != LogicalKeyboardKey.tab && key != LogicalKeyboardKey.enter && key != LogicalKeyboardKey.numpadEnter;
      final from = extend ? _end! : k;
      _select((k.$1, max(1, from.$2 + step.$1), max(1, from.$3 + step.$2)), extend: extend);
    } else if (key == LogicalKeyboardKey.delete || key == LogicalKeyboardKey.backspace) {
      _clear();
    } else if (key == LogicalKeyboardKey.f2) {
      _startEdit();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  KeyEventResult _editKey(FocusNode node, KeyEvent e) {
    if (!_editing) return _gridKey(e);
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.escape) {
      _sheet = _selected!.$1;
      _select(_selected!);
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.tab) {
      _commit(right: 1);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final p = _project, t = Theme.of(context);
    return Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton(onPressed: _busy ? null : () => _open(_example), child: const Text('Beispiel laden')),
                OutlinedButton(onPressed: _busy ? null : () => _open(platform.openFiles_), child: const Text('XlsData öffnen')),
                FilledButton(onPressed: p == null || _busy ? null : () => _finish(_solve), child: const Text('Lösen')),
                OutlinedButton(onPressed: p == null || _busy ? null : () => _finish(_save), child: const Text('Speichern unter')),
                DropdownButton<bool>(
                  value: _german,
                  isDense: true,
                  onChanged: _busy ? null : (v) => _finish(() async => _setLanguage(v!)),
                  items: const [
                    DropdownMenuItem(value: true, child: Text('Formeln: Deutsch')),
                    DropdownMenuItem(value: false, child: Text('Formeln: Englisch')),
                  ],
                ),
                if (p != null) ...[_legend('Eingabe', _inputColor), _legend('Ausgabe', _outputColor), _legend('Fehler', _errorColor)],
              ],
            ),
          ),
          if (p != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  SizedBox(width: 90, child: Text(_selected == null ? '' : '${columnName(_selected!.$3)}${_selected!.$2}', style: t.textTheme.titleSmall)),
                  Expanded(
                    child: Focus(
                      canRequestFocus: false,
                      skipTraversal: true,
                      onKeyEvent: _editKey,
                      child: TextField(
                        controller: _edit,
                        focusNode: _editFocus,
                        enabled: _selected != null,
                        onTap: () => setState(() => _editing = true),
                        onChanged: (_) => setState(() {
                          _editing = true;
                          _refFrom = null;
                        }),
                        showCursor: _editing,
                        onTapOutside: (_) {}, // the mouse inserts references while the field keeps the focus
                        onEditingComplete: () => _commit(down: 1),
                        decoration: InputDecoration(
                          isDense: true,
                          border: const OutlineInputBorder(),
                          hintText: 'Wert oder Formel wie ${_german ? '=SUMME(A1;B1)' : '=SUM(A1,B1)'} eingeben, mit Enter übernehmen',
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Expanded(
            child: p == null ? const SizedBox() : Listener(onPointerUp: (_) => _dragging = false, onPointerCancel: (_) => _dragging = false, child: _grid(p)),
          ),
          if (p != null)
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.all(4),
                children: [
                  for (final s in p.workbook.sheets)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: ChoiceChip(label: Text(s), selected: s == _sheet, showCheckmark: false, onSelected: (_) => setState(() => _sheet = s)),
                    ),
                ],
              ),
            ),
          if (_bottom.isNotEmpty)
            Container(
              height: 110,
              color: t.colorScheme.surfaceContainerHighest,
              padding: const EdgeInsets.all(8),
              child: SingleChildScrollView(
                reverse: true,
                child: SelectableText(
                  _bottom,
                  style: const TextStyle(fontFamily: 'Menlo', fontFamilyFallback: ['monospace'], fontSize: 11),
                ),
              ),
            ),
          Container(
            color: _error ? _errorColor : t.colorScheme.surfaceContainer,
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                Expanded(child: SelectableText(_status)),
                if (_busy) const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _legend(String s, Color c) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 14,
        height: 14,
        decoration: BoxDecoration(
          color: c,
          border: Border.all(color: Colors.black26),
        ),
      ),
      const SizedBox(width: 4),
      Text(s),
    ],
  );

  Widget _grid(Project p) {
    final w = p.workbook, ranges = p.plan.ranges.where((g) => w.sheetName(g.sheet) == _sheet).toList();
    const line = TableSpanDecoration(
      border: TableSpanBorder(trailing: BorderSide(color: Colors.black12)),
    );
    return TableView.builder(
      key: ValueKey(_sheet),
      columnCount: w.cols(_sheet) + 4,
      rowCount: w.rows(_sheet) + 11,
      pinnedColumnCount: 1,
      pinnedRowCount: 1,
      columnBuilder: (c) => TableSpan(extent: FixedTableSpanExtent(c == 0 ? 52 : ((w.columnWidth(_sheet, c) ?? 10) * 7.5).clamp(40, 400)), backgroundDecoration: line),
      rowBuilder: (r) => const TableSpan(extent: FixedTableSpanExtent(24), backgroundDecoration: line),
      cellBuilder: (context, v) {
        final r = v.row, c = v.column;
        if (r == 0 || c == 0) {
          return TableViewCell(
            child: Container(
              color: const Color(0xFFF0F0F0),
              alignment: Alignment.center,
              child: Text(r == 0 ? (c == 0 ? '' : columnName(c)) : '$r', style: const TextStyle(fontSize: 12)),
            ),
          );
        }
        final k = (_sheet, r, c), text = _editing && k == _selected ? _edit.text : w.text(k), style = w.style(k);
        final g = ranges.where((g) => g.contains(r, c)).firstOrNull;
        final right = switch (style?.horizontalAlignment) {
          HorizontalAlign.Right => true,
          HorizontalAlign.Center => false,
          _ => !(_editing && k == _selected) && num.tryParse(w.raw(k)) != null,
        };
        return TableViewCell(
          child: MouseRegion(
            onEnter: (_) => _over(k),
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) => _down(k),
              child: Container(
                decoration: BoxDecoration(
                  color: w.isError(k)
                      ? _errorColor
                      : g == null
                      ? null
                      : g.input
                      ? _inputColor
                      : _outputColor,
                  border: _selected == k
                      ? Border.all(color: Theme.of(context).colorScheme.primary, width: 2)
                      : _refFrom != null && _within(k, _refFrom, _refTo)
                      ? Border.all(color: _refColor, width: 2)
                      : null,
                ),
                foregroundDecoration: !_editing && _selected != _end && _within(k, _selected, _end)
                    ? BoxDecoration(color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.15))
                    : null,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                alignment: right ? Alignment.centerRight : Alignment.centerLeft,
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  style: TextStyle(fontSize: 13, fontWeight: style?.isBold ?? false ? FontWeight.bold : null),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
