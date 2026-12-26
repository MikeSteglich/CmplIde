import 'package:excel_plus/excel_plus.dart' show HorizontalAlign;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:two_dimensional_scrollables/two_dimensional_scrollables.dart';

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

const _inputColor = Color(0xFFDCE9F8), _outputColor = Color(0xFFDDF1DE), _errorColor = Color(0xFFF9D6D5);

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
  CellKey? _selected;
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
        _project = p;
        _sheet = first;
        _selected = null;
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

  void _select(CellKey k) => setState(() {
        _selected = k;
        final f = _project!.workbook.formula(k);
        _edit.text = f != null ? '=$f' : _project!.workbook.raw(k);
        _edit.selection = TextSelection(baseOffset: 0, extentOffset: _edit.text.length);
        // the field is still disabled before the first selection
        WidgetsBinding.instance.addPostFrameCallback((_) => _editFocus.requestFocus());
      });

  void _commit(String s) {
    final k = _selected;
    if (k == null || _project!.workbook.formula(k) != null) return;
    _guard(() async {
      _project!.workbook.edit(k, s);
      _status = '${cellName(k)} geändert, Formeln neu berechnet.';
    }).then((_) => _select((k.$1, k.$2 + 1, k.$3)));
  }

  @override
  Widget build(BuildContext context) {
    final p = _project, t = Theme.of(context);
    return Scaffold(
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            OutlinedButton(onPressed: _busy ? null : () => _open(_example), child: const Text('Beispiel laden')),
            OutlinedButton(onPressed: _busy ? null : () => _open(platform.openFiles_), child: const Text('XlsData öffnen')),
            FilledButton(onPressed: p == null || _busy ? null : _solve, child: const Text('Lösen')),
            OutlinedButton(onPressed: p == null || _busy ? null : _save, child: const Text('Speichern unter')),
            if (p != null) ...[_legend('Eingabe', _inputColor), _legend('Ausgabe', _outputColor), _legend('Fehler', _errorColor)],
          ]),
        ),
        if (p != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(children: [
              SizedBox(width: 90, child: Text(_selected == null ? '' : '${columnName(_selected!.$3)}${_selected!.$2}', style: t.textTheme.titleSmall)),
              Expanded(
                child: TextField(
                  controller: _edit,
                  focusNode: _editFocus,
                  enabled: _selected != null,
                  readOnly: _selected != null && p.workbook.formula(_selected!) != null,
                  onSubmitted: _commit,
                  decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), hintText: 'Zelle anklicken, Wert eingeben, mit Enter übernehmen'),
                ),
              ),
            ]),
          ),
        const SizedBox(height: 8),
        Expanded(child: p == null ? const SizedBox() : _grid(p)),
        if (p != null)
          SizedBox(
            height: 40,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.all(4), children: [
              for (final s in p.workbook.sheets)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: ChoiceChip(label: Text(s), selected: s == _sheet, showCheckmark: false, onSelected: (_) => setState(() => _sheet = s)),
                ),
            ]),
          ),
        if (_bottom.isNotEmpty)
          Container(
            height: 110,
            color: t.colorScheme.surfaceContainerHighest,
            padding: const EdgeInsets.all(8),
            child: SingleChildScrollView(reverse: true, child: SelectableText(_bottom, style: const TextStyle(fontFamily: 'Menlo', fontFamilyFallback: ['monospace'], fontSize: 11))),
          ),
        Container(
          color: _error ? _errorColor : t.colorScheme.surfaceContainer,
          padding: const EdgeInsets.all(8),
          child: Row(children: [
            Expanded(child: SelectableText(_status)),
            if (_busy) const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)),
          ]),
        ),
      ]),
    );
  }

  Widget _legend(String s, Color c) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 14, height: 14, decoration: BoxDecoration(color: c, border: Border.all(color: Colors.black26))),
        const SizedBox(width: 4),
        Text(s),
      ]);

  Widget _grid(Project p) {
    final w = p.workbook, ranges = p.plan.ranges.where((g) => w.sheetName(g.sheet) == _sheet).toList();
    const line = TableSpanDecoration(border: TableSpanBorder(trailing: BorderSide(color: Colors.black12)));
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
            child: Container(color: const Color(0xFFF0F0F0), alignment: Alignment.center, child: Text(r == 0 ? (c == 0 ? '' : columnName(c)) : '$r', style: const TextStyle(fontSize: 12))),
          );
        }
        final k = (_sheet, r, c), text = w.text(k), style = w.style(k);
        final g = ranges.where((g) => g.contains(r, c)).firstOrNull;
        final right = switch (style?.horizontalAlignment) {
          HorizontalAlign.Right => true,
          HorizontalAlign.Center => false,
          _ => num.tryParse(w.raw(k)) != null,
        };
        return TableViewCell(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _select(k),
            child: Container(
              decoration: BoxDecoration(
                color: w.isError(k) ? _errorColor : g == null ? null : g.input ? _inputColor : _outputColor,
                border: _selected == k ? Border.all(color: Theme.of(context).colorScheme.primary, width: 2) : null,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              alignment: right ? Alignment.centerRight : Alignment.centerLeft,
              child: Text(text, maxLines: 1, overflow: TextOverflow.clip, style: TextStyle(fontSize: 13, fontWeight: style?.isBold ?? false ? FontWeight.bold : null)),
            ),
          ),
        );
      },
    );
  }
}
