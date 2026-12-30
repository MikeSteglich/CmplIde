/// Table view of a CmplData file: the elements at the left, values of the chosen one as table.
library;

import 'package:flutter/material.dart';

import '../document.dart';
import '../i18n/strings.dart';
import '../model/cmpl_data.dart';
import '../model/element_entry.dart';
import 'dialogs.dart';
import 'element_fields.dart';
import 'grid.dart';
import 'theme.dart';

class DataView extends StatefulWidget {
  final Document document;
  final Strings strings;
  const DataView({super.key, required this.document, required this.strings});

  @override
  State<DataView> createState() => _DataViewState();
}

/// Set or parameter that is being added. Its values are changed in the table at the right before it is taken over.
class _Draft {
  final name = TextEditingController(), pasted = TextEditingController();
  final other = TextEditingController(text: '0'); // value of all the others
  final nameFocus = FocusNode();
  final buttons = GlobalKey();
  bool isSet;
  int rank = 1;
  bool single = false; // the cells of a single row are one entry of a set
  List<String>? sets; // null: those that fit the pasted values
  bool sparse = false;

  String values = ''; // between < and >
  String? _made; // what they have been made for
  (String, CmplData)? _read;
  _Draft(this.isSet);

  static const _noName = '_';

  bool get named => RegExp(r'^[A-Za-z_]\w*$').hasMatch(name.text.trim());
  List<List<String>> get cells => pastedCells(pasted.text);

  bool get isSparse =>
      !isSet && sparse && cells.isEmpty && (sets ?? const []).isNotEmpty;

  /// a set or the sets of a parameter written with the name, see [ElementEntry]
  void typed(String text) {
    final e = ElementEntry.parse(text);
    if (e == null || !e.isSet && e.sets.isEmpty) return;
    name.value = TextEditingValue(
      text: e.name,
      selection: TextSelection.collapsed(offset: e.name.length),
    );
    // [2] typed after "S set", which has been taken over already
    final n = int.tryParse(e.sets.join());
    if (e.isSet || isSet && n != null) {
      isSet = true;
      rank = e.isSet ? e.rank : n!.clamp(1, 99);
      single = rank > 1;
    } else {
      isSet = false;
      sets = e.sets;
    }
  }

  List<String> setsFor(List<KnownSet> known) {
    if (sets case final sets?) return sets;
    final c = cells;
    return c.isEmpty
        ? const []
        : fittingSets(known, c.length, c.first.length).firstOrNull ?? const [];
  }

  int get rankNow {
    final c = cells;
    return c.isEmpty ? rank : rankOf(c.length, c.first.length, single: single);
  }

  String head(CmplData file, List<KnownSet> known) {
    final n = named && file[name.text.trim()] == null
        ? name.text.trim()
        : _noName;
    if (isSet) return ElementEntry(n, rank: rankNow).toString();
    final h = ElementEntry(n, sets: setsFor(known)).toString();
    return isSparse
        ? '$h = ${CmplData.encode(_DataViewState._normalValue(other.text)) ?? '0'} indices'
        : h;
  }

  /// The file with the new element at its end. Values stay as long as they fit.
  CmplData data(CmplData file, List<KnownSet> known) {
    CmplData read() {
      final text = '${file.text}${entry(file, known)}';
      if (_read?.$1 != text) _read = (text, CmplData.parse(text));
      return _read!.$2;
    }

    final over = isSet ? const <String>[] : setsFor(known);
    final made = '$isSet|$rankNow|${over.join(',')}|$isSparse|${pasted.text}';
    if (made != _made) {
      final before = _made?.split('|');
      final now = made.split('|');
      _made = made;
      final same =
          before != null &&
          before[0] == now[0] &&
          before[3] == now[3] &&
          before.skip(4).join('|') == pasted.text;
      if (!same || read().elements.lastOrNull?.error != null) {
        values = _start(known, over);
      }
    }
    return read();
  }

  String _start(List<KnownSet> known, List<String> over) {
    final c = cells;
    if (c.isNotEmpty) {
      final rows = [
        for (final r in c)
          [
            for (final v in r)
              CmplData.encode(isSet ? v : _DataViewState._normalValue(v)) ??
                  CmplData.encode(v.replaceAll('"', ''))!,
          ].join(' '),
      ];
      return rows.length == 1 || c.first.length == 1
          ? ' ${rows.join(' ')} '
          : '\n${rows.map((r) => '  $r\n').join()}';
    }
    if (isSet) return ' ';
    if (isSparse) return '\n';
    final sizes = [
      for (final n in over)
        known.where((s) => s.name == n).firstOrNull?.size ?? 0,
    ];
    final n = sizes.fold(1, (n, s) => n * s);
    if (sizes.length < 2) return ' ${'0 ' * n}';
    final width = sizes.last;
    final line = '  ${List.filled(width, '0').join(' ')}\n';
    return '\n${width == 0 ? '' : line * (n ~/ width)}';
  }

  /// text to append to the file
  String entry(CmplData file, List<KnownSet> known) {
    final t = file.text;
    final end = t.isEmpty || t.endsWith('\n') ? '' : '\n';
    return '$end${file.prefix}${head(file, known)} <$values>\n';
  }

  void dispose() {
    name.dispose();
    pasted.dispose();
    other.dispose();
    nameFocus.dispose();
  }
}

class _DataViewState extends State<DataView> {
  _Draft? _draft;

  @override
  void dispose() {
    _draft?.dispose();
    super.dispose();
  }

  /// sets of the file that a parameter can be defined over
  static List<KnownSet> _known(CmplData file) => [
    for (final e in file.elements)
      if (e.kind == DataKind.set && e.error == null)
        (name: e.name, size: e.tuples.length),
  ];

  /// the file with the element that is being added
  CmplData get _data => _draft?.data(d.data, _known(d.data)) ?? d.data;

  final _grid = GlobalKey<DataGridState>();
  int _row = -1;

  Document get d => widget.document;
  Strings get s => widget.strings;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: d,
    builder: (context, _) {
      final file = d.data, data = _data;
      final e = _draft != null
          ? _added(data, file)
          : data[d.element ?? ''] ?? data.elements.firstOrNull;
      return LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            SizedBox(
              width: box.maxWidth < 700 ? 240 : 290,
              child: _list(file, e),
            ),
            const VerticalDivider(),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (file.errors.isNotEmpty) _error(file.errors.first),
                  Expanded(
                    child: e == null
                        ? Center(child: Text(s('data.empty'), style: Ui.small))
                        : _element(data, e),
                  ),
                ],
              ),
            ),
          ],
        ),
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
            style: TextStyle(color: Ui.error),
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

  Widget _list(CmplData file, DataElement? current) => ListView(
    padding: const EdgeInsets.fromLTRB(12, 10, 10, 12),
    children: [
      Row(
        children: [
          Expanded(
            child: Text(s('data.list').toUpperCase(), style: Ui.sectionLabel),
          ),
          IconButton(
            onPressed: _draft == null ? () => _start(file) : null,
            tooltip: s('data.new'),
            icon: const Icon(Icons.add, size: 16),
            padding: EdgeInsets.zero,
            constraints: BoxConstraints.tightFor(
              width: Ui.touch ? 40 : 28,
              height: Ui.touch ? 40 : 28,
            ),
          ),
        ],
      ),
      if (_draft case final draft?) _fields(draft, file),
      for (final e in file.elements) _item(e, _draft == null && e == current),
    ],
  );

  Widget _item(DataElement e, bool chosen) {
    final set = e.kind == DataKind.set;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Material(
        color: chosen
            ? (set ? ElementFields.setFill : ElementFields.dataFill)
            : Ui.surface,
        shape: RoundedRectangleBorder(
          side: BorderSide(
            color: !chosen
                ? Ui.border
                : set
                ? ElementFields.setColor
                : ElementFields.dataColor,
          ),
          borderRadius: BorderRadius.circular(Ui.radius),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _draft != null
              ? null
              : () => setState(() {
                  d.element = e.name;
                  _row = -1;
                }),
          child: Container(
            height: Ui.touch ? 40 : 30,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                ElementFields.square(
                  set ? ElementFields.setColor : ElementFields.dataColor,
                ),
                Expanded(
                  child: Tooltip(
                    message: e.label,
                    child: Text(
                      e.kind == DataKind.set
                          ? ElementEntry(e.name, rank: e.rank).toString()
                          : e.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ElementFields.mono,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                if (e.error != null)
                  Icon(Icons.error_outline, size: 15, color: Ui.error)
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 120),
                    child: Text(
                      e.kind == DataKind.indices
                          ? s('data.rows', {'n': e.rowCount})
                          : _description(e),
                      style: Ui.small,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  //*********** new element ************

  void _start(CmplData file) {
    final draft = _Draft(_known(file).isEmpty); // the sets come first
    setState(() {
      _draft = draft;
      _row = -1;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _draft == draft) draft.nameFocus.requestFocus();
    });
  }

  void _finish() {
    final draft = _draft;
    if (draft == null) return;
    setState(() {
      _draft = null;
      _row = -1;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => draft.dispose());
  }

  bool _complete(_Draft draft, CmplData file) =>
      draft.named &&
      file[draft.name.text.trim()] == null &&
      _added(_data, file)?.error == null &&
      _added(_data, file) != null;

  /// The new element. A missing > in the file before it would take it for values.
  static DataElement? _added(CmplData data, CmplData file) {
    final e = data.elements.lastOrNull;
    return e == null || e.start < file.text.length ? null : e;
  }

  void _take(_Draft draft) {
    final file = d.data;
    if (!_complete(draft, file)) return;
    final end = file.text.length;
    final edit = TextEdit(end, end, draft.entry(file, _known(file)));
    if (!_good(file, CmplData.parse(applyEdits(file.text, [edit])))) return;
    final name = draft.name.text.trim();
    _finish();
    d.apply([edit]);
    setState(() => d.element = name);
  }

  Widget _fields(_Draft draft, CmplData file) {
    final known = _known(file), cells = draft.cells;
    final rows = cells.isEmpty ? null : cells.length;
    final columns = cells.isEmpty ? null : cells.first.length;
    final name = draft.name.text.trim();
    final sets = draft.setsFor(known);
    final size = [
      for (final n in sets)
        known.where((k) => k.name == n).firstOrNull?.size ?? 0,
    ].fold(1, (n, k) => n * k);
    final ok = _complete(draft, file);
    void done() => _take(draft);
    void choose(VoidCallback f) {
      setState(f);
      if (draft.named) ElementFields.show(draft.buttons);
    }

    TextField field(
      TextEditingController c, {
      Key? key,
      FocusNode? focus,
      int? lines = 1,
      String? size,
    }) => TextField(
      key: key,
      controller: c,
      focusNode: focus,
      minLines: lines == 1 ? null : 1,
      maxLines: lines,
      autocorrect: false,
      enableSuggestions: false,
      style: ElementFields.mono,
      onChanged: (text) => setState(() {
        if (c == draft.name) draft.typed(text);
        // other values may belong to other sets
        if (c == draft.pasted) draft.sets = null;
      }),
      onSubmitted: lines == 1 ? (_) => ok ? done() : null : null,
      decoration: InputDecoration(
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        suffixIcon: size == null
            ? null
            : Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(size, style: Ui.small),
              ),
        suffixIconConstraints: const BoxConstraints(),
      ),
    );
    return ElementFields.frame([
      Halves(
        first: s('element.set'),
        second: s('element.parameter'),
        value: draft.isSet,
        onChanged: (v) => choose(() => draft.isSet = v),
      ),
      ElementFields.label(s('data.name')),
      SizedBox(
        height: ElementFields.height,
        child: field(
          draft.name,
          key: const ValueKey('data.name'),
          focus: draft.nameFocus,
        ),
      ),
      if (name.isNotEmpty && !draft.named)
        ElementFields.warning(s('data.badName'))
      else if (name.isNotEmpty && file[name] != null)
        ElementFields.warning(s('data.exists', {'name': name})),
      ElementFields.label(s('data.paste')),
      field(
        draft.pasted,
        key: const ValueKey('data.paste'),
        lines: 3,
        size: rows == null ? null : '$rows × $columns',
      ),
      if (draft.isSet)
        rows == null
            ? RankField(
                strings: s,
                value: draft.rank,
                onChanged: (n) => choose(() => draft.rank = n),
              )
            : SetSize(
                strings: s,
                rows: rows,
                columns: columns!,
                rank: draft.rankNow,
                onSingle: (v) => choose(() => draft.single = v),
              )
      else ...[
        SetsField(
          strings: s,
          known: known,
          rows: rows,
          columns: columns,
          value: sets,
          onChanged: (v) => choose(() => draft.sets = v),
        ),
        if (rows == null && known.isNotEmpty)
          ElementFields.note(
            sets.isEmpty ? s('data.noSet') : s('data.values', {'n': size}),
          ),
        if (rows == null && sets.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () => choose(() => draft.sparse = !draft.sparse),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 28,
                          height: ElementFields.height,
                          child: IgnorePointer(
                            child: Checkbox(
                              value: draft.sparse,
                              onChanged: (_) {},
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(s('data.sparse'), style: Ui.small),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: 56,
                  height: ElementFields.height,
                  child: field(draft.other, key: const ValueKey('data.other')),
                ),
              ],
            ),
          ),
      ],
      ElementFields.line(
        '${name.isEmpty ? '…' : draft.head(file, known)} < … >',
      ),
      ElementFields.buttons(
        s,
        cancel: _finish,
        ok: ok ? done : null,
        key: draft.buttons,
      ),
    ], cancel: _finish);
  }

  Widget _element(CmplData data, DataElement e) {
    final draft = _draft;
    if (e.error != null) {
      return draft != null
          ? const SizedBox()
          : Center(child: Text(s('data.broken'), style: Ui.small));
    }
    final label = '${_title(e)}${e.label.substring(e.name.length)}';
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
                      '$label  ·  ${_description(e)}${draft == null ? '' : '  ·  ${s('data.draft')}'}',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Ui.textSecondary),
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
        if (draft != null &&
            (e.kind == DataKind.array || e.kind == DataKind.scalar))
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(s('data.fill'), style: Ui.small),
          ),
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

  /// name in the headers, a new element may not have one yet
  String _title(DataElement e) =>
      _draft != null && _draft!.name.text.trim().isEmpty ? '…' : e.name;

  Widget _table(CmplData data, DataElement e) {
    final key = ValueKey('${d.name}/${_draft == null ? e.name : ' new'}');
    final name = _title(e);
    void select(int r, int c) => setState(() => _row = r);
    switch (e.kind) {
      case DataKind.scalar:
        return _wrap(
          key,
          DataGrid(
            key: _grid,
            rowCount: 1,
            columns: [name],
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
                ? [name]
                : [for (var i = 1; i <= e.rank; i++) '$name $i'],
            text: (r, c) {
              final it = e.items[r];
              return it.isRange
                  ? data.text.substring(it.start, it.end)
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
              columns: [last.name, name],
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
            columns: [...names, name],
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

  static String _normalValue(String t) =>
      t.trim().isEmpty || RegExp(r'^\s*[+-]?[\d.,]*\d\s*$').hasMatch(t)
      ? _normal(t, true)
      : t;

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
    if (now.text != data.text) {
      _draft == null ? d.replaceAll(now.text) : _keep(now);
    }
    return true;
  }

  bool _apply(CmplData data, List<TextEdit>? edits) {
    if (edits == null) return _refuse('data.notWritable');
    final next = CmplData.parse(applyEdits(data.text, edits));
    if (!_good(data, next)) return false;
    _draft == null ? d.apply(edits) : _keep(next);
    return true;
  }

  /// values of the new element after a change in its table
  void _keep(CmplData next) {
    final e = next.elements.last;
    setState(
      () => _draft!.values = next.text.substring(e.valuesStart, e.valuesEnd),
    );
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
    final now = _data; // the text may have changed meanwhile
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
        final after = _data[e.name];
        if (after != null) _grid.currentState?.select(_rows(after) - 1, 0);
      });
    }
  }
}
