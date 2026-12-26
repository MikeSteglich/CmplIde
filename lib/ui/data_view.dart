/// Table view of a CmplData file: the elements at the left, values of the chosen one as table.
library;

import 'package:flutter/material.dart';

import '../document.dart';
import '../i18n/strings.dart';
import '../model/cmpl_data.dart';
import 'dialogs.dart';
import 'grid.dart';
import 'theme.dart';

class DataView extends StatefulWidget {
  final Document document;
  final Strings strings;
  const DataView({super.key, required this.document, required this.strings});

  @override
  State<DataView> createState() => _DataViewState();
}

class _DataViewState extends State<DataView> {
  final _grid = GlobalKey<DataGridState>();
  int _row = -1;

  Document get d => widget.document;
  Strings get s => widget.strings;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: d,
    builder: (context, _) {
      final data = d.data;
      final e = data[d.element ?? ''] ?? data.elements.firstOrNull;
      return Row(
        children: [
          SizedBox(width: 210, child: _list(data, e)),
          const VerticalDivider(),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (data.errors.isNotEmpty) _error(data.errors.first),
                Expanded(
                  child: e == null
                      ? Center(child: Text(s('data.empty'), style: Ui.small))
                      : _element(data, e),
                ),
              ],
            ),
          ),
        ],
      );
    },
  );

  Widget _error(DataError x) => Container(
    color: Ui.errorLight,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            '${s('line', {'n': x.line})}: ${s('err.${x.key}', x.args)}',
            style: const TextStyle(color: Ui.error),
          ),
        ),
        TextButton(
          onPressed: () => _toText(x.line),
          child: Text(s('data.showText')),
        ),
      ],
    ),
  );

  void _toText(int line) {
    d.table = false;
    d.goToLater(line);
  }

  Widget _list(CmplData data, DataElement? current) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 6),
          children: [
            for (final e in data.elements)
              InkWell(
                onTap: () => setState(() {
                  d.element = e.name;
                  _row = -1;
                }),
                child: Container(
                  color: e == current ? Ui.accentLight : null,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          e.label,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                      if (e.error != null)
                        const Icon(
                          Icons.error_outline,
                          size: 15,
                          color: Ui.error,
                        )
                      else
                        Text(s('kind.${e.kind.name}'), style: Ui.small),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.all(8),
        child: OutlinedButton(
          onPressed: () => _newElement(data),
          child: Text(s('data.new')),
        ),
      ),
    ],
  );

  Widget _element(CmplData data, DataElement e) {
    if (e.error != null)
      return Center(child: Text(s('data.broken'), style: Ui.small));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final narrow = box.maxWidth < 460;
            return Container(
              height: 42,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${e.label}  ·  ${_description(e)}',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Ui.textSecondary),
                    ),
                  ),
                  if (e.kind == DataKind.set || e.kind == DataKind.indices) ...[
                    _button(
                      Icons.add,
                      s(
                        e.kind == DataKind.set
                            ? 'data.addElement'
                            : 'data.addRow',
                      ),
                      () => _add(data, e),
                      short: narrow,
                    ),
                    _button(
                      Icons.remove,
                      s('data.remove'),
                      _row >= 0 && _row < _rows(e)
                          ? () => _remove(data, e)
                          : null,
                      short: narrow,
                    ),
                  ],
                ],
              ),
            );
          },
        ),
        const Divider(),
        Expanded(child: _table(data, e)),
      ],
    );
  }

  static Widget _button(
    IconData icon,
    String label,
    VoidCallback? f, {
    required bool short,
  }) => short
      ? IconButton(onPressed: f, tooltip: label, icon: Icon(icon, size: 17))
      : TextButton.icon(
          onPressed: f,
          icon: Icon(icon, size: 17),
          label: Text(label),
        );

  int _rows(DataElement e) =>
      e.kind == DataKind.set ? e.items.length : e.rowCount;

  String _description(DataElement e) => switch (e.kind) {
    DataKind.scalar => s('data.scalar'),
    DataKind.set => s('data.elements', {'n': e.tuples.length}),
    DataKind.array => s('data.values', {'n': e.tokens.length}),
    DataKind.indices =>
      e.defaultValue == null
          ? s('data.rows', {'n': e.rowCount})
          : s('data.rowsDefault', {
              'n': e.rowCount,
              'value': e.defaultValue!.display,
            }),
  };

  Widget _table(CmplData data, DataElement e) {
    final key = ValueKey('${d.name}/${e.name}');
    void select(int r, int c) => setState(() => _row = r);
    switch (e.kind) {
      case DataKind.scalar:
        return _wrap(
          key,
          DataGrid(
            key: _grid,
            rowCount: 1,
            columns: [e.name],
            text: (_, _) => e.tokens.single.display,
            numeric: (_, _) => e.isNumeric,
            editable: (_, _) => true,
            onEdit: (x) =>
                _values(data, [(e.tokens.single, x.last.text, e.isNumeric)]),
          ),
        );
      case DataKind.set:
        return _wrap(
          key,
          DataGrid(
            key: _grid,
            rowCount: e.items.length,
            columns: e.rank == 1
                ? [e.name]
                : [for (var i = 1; i <= e.rank; i++) '${e.name} $i'],
            text: (r, c) {
              final it = e.items[r];
              return it.isRange
                  ? d.text.substring(it.start, it.end)
                  : it.tokens[c].display;
            },
            editable: (_, _) => true,
            onSelect: select,
            onEdit: (x) => _setEdits(data, e, x),
          ),
        );
      case DataKind.array:
        final last = e.sets.last, width = last.tuples.length;
        final lead = e.sets.sublist(0, e.sets.length - 1);
        if (lead.isEmpty) {
          return _wrap(
            key,
            DataGrid(
              key: _grid,
              rowCount: width,
              headerColumns: 1,
              columns: [last.name, e.name],
              text: (r, c) =>
                  c == 0 ? _tuple(last.tuples[r]) : e.tokens[r].display,
              numeric: (_, c) => c == 1 && e.isNumeric,
              editable: (_, c) => c == 1,
              onEdit: (x) => _values(data, [
                for (final i in x) (e.tokens[i.row], i.text, e.isNumeric),
              ]),
            ),
          );
        }
        List<Object> part(int r, int k) {
          for (var i = lead.length - 1; i > k; i--) {
            r ~/= lead[i].tuples.length;
          }
          return lead[k].tuples[r % lead[k].tuples.length];
        }
        final h = lead.length;
        return _wrap(
          key,
          DataGrid(
            key: _grid,
            rowCount: width == 0 ? 0 : e.tokens.length ~/ width,
            headerColumns: h,
            columns: [
              for (final s in lead) s.name,
              for (final t in last.tuples) _tuple(t),
            ],
            text: (r, c) => c < h
                ? _tuple(part(r, c))
                : e.tokens[r * width + c - h].display,
            numeric: (_, c) => c >= h && e.isNumeric,
            editable: (_, c) => c >= h,
            onEdit: (x) => _values(data, [
              for (final i in x)
                (e.tokens[i.row * width + i.column - h], i.text, e.isNumeric),
            ]),
          ),
        );
      case DataKind.indices:
        final names = [
          for (final s in e.sets)
            if (s.rank == 1)
              s.name
            else
              for (var i = 1; i <= s.rank; i++) '${s.name} $i',
        ];
        return _wrap(
          key,
          DataGrid(
            key: _grid,
            rowCount: e.rowCount,
            columns: [...names, e.name],
            text: (r, c) => e.tokens[r * (e.indexRank + 1) + c].display,
            numeric: (r, c) =>
                c == e.indexRank &&
                e.tokens[r * (e.indexRank + 1) + c].value is num,
            editable: (_, _) => true,
            onSelect: select,
            onEdit: (x) => _values(data, [
              for (final i in x)
                (
                  e.tokens[i.row * (e.indexRank + 1) + i.column],
                  i.text,
                  i.column == e.indexRank,
                ),
            ]),
          ),
        );
    }
  }

  Widget _wrap(Key key, Widget grid) => KeyedSubtree(key: key, child: grid);

  static String _tuple(List<Object> t) => t.map(showValue).join(', ');

  //*********** changes ************

  /// a number may be typed with a decimal comma; an empty field becomes 0 or an empty text
  static String _normal(String text, bool numeric) {
    final t = text.trim();
    if (!numeric) return text;
    if (t.isEmpty) return '0';
    if (RegExp(r'^[+-]?\d*,\d+$').hasMatch(t)) return t.replaceFirst(',', '.');
    if (RegExp(r'^[+-]?\d{1,3}(\.\d{3})+,\d+$').hasMatch(t))
      return t.replaceAll('.', '').replaceFirst(',', '.');
    return t;
  }

  bool _values(CmplData data, List<(DataToken, String, bool)> values) {
    final edits = <TextEdit>[];
    for (final (token, text, numeric) in values) {
      final e = data.setValue(token, _normal(text, numeric));
      if (e == null) return _refuse('data.notWritable');
      edits.addAll(e);
    }
    return _apply(data, edits);
  }

  bool _setEdits(CmplData data, DataElement e, List<CellEdit> x) {
    if (x.any((c) => c.text.trim().isEmpty))
      return _refuse('data.emptyElement');
    // one after the other: every change may touch the parameters over the set
    var now = data;
    for (final c in x) {
      final set = now[e.name]!;
      final item = set.items[c.row];
      final edits =
          item.isRange ||
              (e.rank == 1 && RegExp(r'^\s*\d+\s*(\.\.|\()').hasMatch(c.text))
          ? now.setItemText(set, c.row, c.text)
          : now.renameSetToken(set, c.row, item.tokens[c.column], c.text);
      if (edits == null) return _refuse('data.notWritable');
      final next = CmplData.parse(applyEdits(now.text, edits));
      if (!_good(data, next)) return false;
      now = next;
    }
    if (now.text != data.text) d.replaceAll(now.text);
    return true;
  }

  bool _apply(CmplData data, List<TextEdit>? edits) {
    if (edits == null) return _refuse('data.notWritable');
    if (!_good(data, CmplData.parse(applyEdits(data.text, edits))))
      return false;
    d.apply(edits);
    return true;
  }

  /// a change must not bring new errors into the file
  bool _good(CmplData before, CmplData after) {
    if (after.errors.length <= before.errors.length) return true;
    final x = after.errors.firstWhere(
      (e) => !before.errors.any(
        (b) => b.key == e.key && '${b.args}' == '${e.args}',
      ),
      orElse: () => after.errors.last,
    );
    showNote(context, s('err.${x.key}', x.args));
    return false;
  }

  bool _refuse(String key) {
    showNote(context, s(key));
    return false;
  }

  void _remove(CmplData data, DataElement e) {
    final r = _row;
    if (_apply(
      data,
      e.kind == DataKind.set ? data.removeSetItem(e, r) : data.removeRow(e, r),
    )) {
      setState(() => _row = -1);
    }
  }

  Future<void> _add(CmplData data, DataElement e) async {
    final names = e.kind == DataKind.set
        ? (e.rank == 1
              ? [e.name]
              : [for (var i = 1; i <= e.rank; i++) '${e.name} $i'])
        : [
            for (final s in e.sets)
              if (s.rank == 1)
                s.name
              else
                for (var i = 1; i <= s.rank; i++) '${s.name} $i',
            e.name,
          ];
    final values = await askValues(
      context,
      s,
      s(e.kind == DataKind.set ? 'data.addElement' : 'data.addRow'),
      names,
    );
    if (values == null || !mounted) return;
    if (e.kind == DataKind.indices) values.last = _normal(values.last, true);
    final now = d.data; // the text may have changed meanwhile
    final x = now[e.name];
    if (x == null) return;
    final ok = _apply(
      now,
      x.kind == DataKind.set
          ? now.addSetItem(x, values)
          : now.addRow(x, values),
    );
    if (ok) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final after = d.data[e.name];
        if (after != null) _grid.currentState?.select(_rows(after) - 1, 0);
      });
    }
  }

  Future<void> _newElement(CmplData data) async {
    final x = await showDialog<(String, String, List<String>)>(
      context: context,
      builder: (_) => _NewElementDialog(data, s),
    );
    if (x == null || !mounted) return;
    final (name, kind, sets) = x;
    final now = d.data;
    final n = sets.fold(1, (n, k) => n * (now[k]?.tuples.length ?? 0));
    final width = sets.isEmpty ? 1 : now[sets.last]?.tuples.length ?? 1;
    final values = [
      for (var i = 0; i < n; i++)
        '${sets.length > 1 && i % width == 0 ? '\n  ' : ''} 0',
    ].join();
    final text = switch (kind) {
      'set' => '%$name set < >',
      'indices' => '%$name[${sets.join(',')}] = 0 indices <\n>',
      'array' =>
        '%$name[${sets.join(',')}] <$values${sets.length > 1 ? '\n' : ' '}>',
      _ => '%$name < 0 >',
    };
    final old = now.text;
    if (_apply(now, [
      TextEdit(
        old.length,
        old.length,
        '${old.isEmpty || old.endsWith('\n') ? '' : '\n'}$text\n',
      ),
    ])) {
      setState(() => d.element = name);
    }
  }
}

class _NewElementDialog extends StatefulWidget {
  final CmplData data;
  final Strings strings;
  const _NewElementDialog(this.data, this.strings);

  @override
  State<_NewElementDialog> createState() => _NewElementDialogState();
}

class _NewElementDialogState extends State<_NewElementDialog> {
  final _name = TextEditingController();
  String _kind = 'scalar';
  final _sets = <String>[];

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final name = _name.text.trim();
    final sets = widget.data.elements
        .where((e) => e.kind == DataKind.set && e.error == null)
        .toList();
    final needsSets = _kind == 'array' || _kind == 'indices';
    final valid =
        RegExp(r'^[A-Za-z_]\w*$').hasMatch(name) && widget.data[name] == null;
    final ok = valid && (!needsSets || _sets.isNotEmpty);
    void done() => Navigator.pop(context, (
      name,
      _kind,
      needsSets ? _sets : const <String>[],
    ));
    return AlertDialog(
      title: Text(s('data.new')),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              decoration: InputDecoration(labelText: s('data.name')),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => ok ? done() : null,
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final k in [
                  'scalar',
                  'set',
                  if (sets.isNotEmpty) ...['array', 'indices'],
                ])
                  ChoiceChip(
                    label: Text(s('new.$k')),
                    selected: _kind == k,
                    onSelected: (_) => setState(() => _kind = k),
                  ),
              ],
            ),
            if (needsSets) ...[
              Text(
                s('data.over', {
                  'sets': _sets.isEmpty ? '…' : _sets.join(', '),
                }),
                style: Ui.small,
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final e in sets)
                    ActionChip(
                      label: Text(e.name),
                      onPressed: () => setState(() => _sets.add(e.name)),
                    ),
                  if (_sets.isNotEmpty)
                    ActionChip(
                      avatar: const Icon(Icons.backspace_outlined, size: 15),
                      label: Text(s('data.remove')),
                      onPressed: () => setState(_sets.removeLast),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(s('cancel')),
        ),
        FilledButton(onPressed: ok ? done : null, child: Text(s('create'))),
      ],
    );
  }
}
