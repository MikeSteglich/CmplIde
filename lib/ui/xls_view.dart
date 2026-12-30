/// XlsData file: the sets, parameters and outputs with their cells at the left, the Excel file at the right.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../document.dart';
import '../model/cmpl_data.dart';
import '../model/cmpl_model.dart';
import '../xls/workbook.dart';
import '../xls/xlsdata.dart';
import 'sheet_view.dart';
import 'theme.dart';

class XlsView extends StatefulWidget {
  final AppState state;
  final Document document;
  const XlsView({super.key, required this.state, required this.document});

  @override
  State<XlsView> createState() => _XlsViewState();
}

/// Element of the XlsData file that is being added or changed.
class _Draft {
  final bool input;
  final int? line; // null: a new one
  final String? before; // text of this line
  final String percent;
  final name = TextEditingController(), cells = TextEditingController();
  final nameFocus = FocusNode(), cellsFocus = FocusNode();
  WorkbookFile? book;
  String? error;
  _Draft(this.input, this.percent, [this.line, this.before]);

  bool get complete =>
      name.text.trim().isNotEmpty && cells.text.trim().isNotEmpty;

  void dispose() {
    name.dispose();
    cells.dispose();
    nameFocus.dispose();
    cellsFocus.dispose();
  }
}

class _XlsViewState extends State<XlsView> {
  static Color _c(int light, int dark) => Color(Ui.dark ? dark : light);
  static Color get _set => _c(0xFF7B5CC4, 0xFFB79CF0);
  static Color get _setFill => _c(0xFFEFEAFA, 0xFF352C4C);
  static Color get _data => _c(0xFF1D5FD1, 0xFF7AAAF8);
  static Color get _dataFill => _c(0xFFE6EEFC, 0xFF23344F);
  static Color get _out => _c(0xFFC25A0E, 0xFFEB9A5C);
  static Color get _outFill => _c(0xFFFCEFE3, 0xFF452F1E);

  XlsDataLib? _lib;
  int? _line; // of the chosen range in the text
  _Draft? _draft;
  String? _wanted; // Excel file that is being read
  Object? _bookError;

  AppState get state => widget.state;
  Document get d => widget.document;

  @override
  void initState() {
    super.initState();
    state.lib.then((l) {
      if (mounted) setState(() => _lib = l);
    });
  }

  @override
  void dispose() {
    _draft?.book?.pick = null; // its view goes, too
    _draft?.dispose();
    super.dispose();
  }

  WorkbookFile? _book() {
    final name = state.bookOf[d.name];
    if (name == null) return null;
    final open = state.workbooks[name];
    if (open == null && _wanted != name) {
      _wanted = name;
      _bookError = null;
      state
          .openBook(name)
          .then<void>(
            (_) {},
            onError: (Object e) {
              if (mounted) setState(() => _bookError = e);
            },
          );
    }
    return open;
  }

  String _text(Object e) =>
      e is XlsDataException ? state.strings(e.key, e.args) : '$e';

  //*********** changes of the text ************

  List<String> get _lines => d.text.split('\n');

  int _offset(int line) =>
      _lines.take(line).fold(0, (n, l) => n + l.length + 1);

  void _edit(TextEdit e, WorkbookFile? book) {
    d.apply([e]);
    book?.workbook.addStep(d.editor.undo, d.editor.redo);
  }

  TextEdit _replaced(int line, String text) {
    final start = _offset(line - 1);
    return TextEdit(start, start + _lines[line - 1].length, text);
  }

  void _replaceLine(int line, String text, WorkbookFile? book) =>
      _edit(_replaced(line, text), book);

  /// new entries and sections are written as those of the file, in a new one without % and @
  bool _has(String c) => _lines.any((l) => l.trimLeft().startsWith(c));
  String get _percent =>
      _has('%') ||
          _has('@') && !_lines.any((l) => RegExp(r'^\s*\w.*<').hasMatch(l))
      ? '%'
      : '';

  /// new line [text] at the end of the section [name]
  TextEdit _appended(String name, String text) {
    final lines = _lines;
    var at = lines.indexWhere((l) => startsSection(l, name));
    if (at < 0) {
      final end = d.text.length;
      return TextEdit(
        end,
        end,
        '${d.text.endsWith('\n') ? '' : '\n'}\n${_has('@') ? '@' : ''}$name\n$text\n',
      );
    }
    for (var i = at + 1; i < lines.length && !startsSection(lines[i]); i++) {
      if (lines[i].trim().isNotEmpty) at = i;
    }
    final end = _offset(at) + lines[at].length;
    return TextEdit(end, end, '\n$text');
  }

  /// marked cells as they are written in the XlsData file, null without a selection
  String? _marked(XlsDataPlan? plan, WorkbookFile? book) {
    final a = book?.cell, b = book?.end;
    if (a == null || b == null) return null;
    final sheet = plan?.sheet ?? '';
    return reference(a, b, book!.workbook.sheetName(sheet));
  }

  /// Opens the fields for a new element or for that of [line]. Meanwhile the mouse chooses the cells in the sheet.
  void _start(_Draft draft, XlsDataPlan? plan, WorkbookFile? book) {
    _finish();
    setState(() => _draft = draft);
    _connect(draft, plan, book);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _draft == draft) {
        (draft.line == null ? draft.nameFocus : draft.cellsFocus)
            .requestFocus();
      }
    });
  }

  String _sheetOf(XlsDataPlan? plan, WorkbookFile book) =>
      book.workbook.sheetName(plan?.sheet ?? '');

  void _connect(_Draft draft, XlsDataPlan? plan, WorkbookFile? book) {
    draft.book?.setPick(null);
    draft.book = book;
    if (book == null) return;
    final sheet = _sheetOf(plan, book);
    final now = parseReference(draft.cells.text, sheet);
    book.setPick(
      RangePick(
        from: now?.$1,
        to: now?.$2,
        onPick: (a, b) => setState(() {
          final text = reference(a, b, sheet);
          draft.cells.value = TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
          );
          draft.error = null;
        }),
        onDone: () =>
            (draft.name.text.trim().isEmpty
                    ? draft.nameFocus
                    : draft.cellsFocus)
                .requestFocus(),
      ),
    );
  }

  void _finish() {
    final draft = _draft;
    if (draft == null) return;
    setState(() => _draft = null);
    draft.book?.setPick(null);
    WidgetsBinding.instance.addPostFrameCallback((_) => draft.dispose());
  }

  void _add(bool input, XlsDataPlan? plan, WorkbookFile? book) {
    final draft = _Draft(input, _percent);
    // several marked cells are most likely meant
    if (book != null && book.cell != book.end) {
      draft.cells.text = _marked(plan, book) ?? '';
    }
    _start(draft, plan, book);
  }

  /// Takes over the fields. An element that cannot be read stays open with the reason.
  void _apply(_Draft draft, XlsDataPlan? plan, WorkbookFile? book) {
    if (!draft.complete) return;
    final name = draft.name.text.trim(), cells = draft.cells.text.trim();
    final sheet = book == null
        ? null
        : parseReference(cells, _sheetOf(plan, book))?.$1.$1;
    if (sheet != null && !book!.workbook.sheets.contains(sheet)) {
      setState(
        () => draft.error = state.strings('xls.noSheet', {'sheet': sheet}),
      );
      return;
    }
    final text =
        '${draft.percent}${name.startsWith('%') ? name.substring(1) : name} < $cells >';
    final edit = draft.line == null
        ? _appended(draft.input ? 'input' : 'output', text)
        : _replaced(draft.line!, text);
    final after = d.text.replaceRange(edit.start, edit.end, edit.text);
    final line =
        '\n'
            .allMatches(
              after.substring(0, edit.start + edit.text.trimRight().length),
            )
            .length +
        1;
    try {
      XlsDataPlan.read(_lib!, after);
    } on XlsDataException catch (e) {
      // other elements may have been wrong before
      if (plan != null || e.line == line) {
        setState(() => draft.error = _text(e));
        return;
      }
    }
    _finish();
    _edit(edit, book);
    setState(() => _line = line);
  }

  /// file or sheet in the section @source
  void _setSource(String key, String name, WorkbookFile? book) {
    final lines = _lines, old = RegExp('^\\s*(%?)$key\\s*<');
    final line = lines.lastIndexWhere(old.hasMatch);
    line < 0
        ? _edit(_appended('source', '$_percent$key < $name >'), book)
        : _replaceLine(
            line + 1,
            '${old.firstMatch(lines[line])![1]}$key < $name >',
            book,
          );
  }

  (WorkbookFile, String)? _shown;

  /// The Excel file shows the sheet of the XlsData file, when it is opened and when the sheet changes there.
  void _follow(WorkbookFile book, XlsDataPlan plan) {
    final sheet = book.workbook.sheetName(plan.sheet);
    final before = _shown;
    if (before == (book, sheet)) return;
    _shown = (book, sheet);
    if (!book.workbook.sheets.contains(sheet)) return;
    if (before?.$1 != book) {
      book.setSheet(sheet); // its view is not built yet
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) book.show(sheet);
      });
    }
  }

  void _choose(CellRange r, WorkbookFile? book) {
    setState(() => _line = r.line);
    if (book == null) return;
    final sheet = book.workbook.sheetName(r.sheet);
    if (!book.workbook.sheets.contains(sheet)) return;
    book.select((sheet, r.row2, r.col2)); // the end comes into view first
    book.select((sheet, r.row1, r.col1), (sheet, r.row2, r.col2));
  }

  @override
  Widget build(BuildContext context) {
    final lib = _lib;
    if (lib == null) return const SizedBox();
    XlsDataPlan? plan;
    Object? error;
    var errorLine = 0;
    try {
      plan = state.plan(lib, d.name, d.text);
    } on XlsDataException catch (e) {
      error = e;
      errorLine = e.line;
    }
    final book = _book();
    if (book != null && plan != null) _follow(book, plan);
    if (_draft case final draft?) {
      final stale =
          draft.line != null &&
          (plan == null ||
              _lines.elementAtOrNull(draft.line! - 1) != draft.before);
      if (stale || draft.book != book) {
        final p = plan;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _draft != draft) return;
          stale ? _finish() : _connect(draft, p, book);
        });
      }
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 290,
          child: ListenableBuilder(
            listenable: book?.selection ?? d,
            builder: (context, _) => _form(plan, book, error, errorLine),
          ),
        ),
        const VerticalDivider(width: 1),
        Expanded(
          child: book != null
              ? SheetView(
                  key: ObjectKey(book),
                  file: book,
                  strings: state.strings,
                  ranges: [
                    for (final r in plan?.ranges ?? const <CellRange>[])
                      SheetRange(r, _color(r), _fill(r)),
                  ],
                )
              : Center(
                  child: Text(
                    _bookError == null ? '' : _text(_bookError!),
                    style: Ui.small,
                  ),
                ),
        ),
      ],
    );
  }

  bool _isSet(CellRange r) => RegExp(
    r'\sset\b',
  ).hasMatch(_lines.elementAtOrNull(r.line - 1)?.split('<').first ?? '');
  Color _color(CellRange r) => !r.input
      ? _out
      : _isSet(r)
      ? _set
      : _data;
  Color _fill(CellRange r) => !r.input
      ? _outFill
      : _isSet(r)
      ? _setFill
      : _dataFill;

  Widget _form(
    XlsDataPlan? plan,
    WorkbookFile? book,
    Object? error,
    int errorLine,
  ) {
    final s = state.strings;
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    SingleActivator z({bool shift = false}) => SingleActivator(
      LogicalKeyboardKey.keyZ,
      meta: mac,
      control: !mac,
      shift: shift,
    );
    return CallbackShortcuts(
      bindings: {
        z(): book?.undo ?? d.editor.undo,
        z(shift: true): book?.redo ?? d.editor.redo,
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 10, 10, 12),
        children: [
          _picker(
            s('xls.file'),
            state.bookOf[d.name],
            s('xls.chooseFile'),
            state.excelFiles,
            (name) => _setSource('file', name, null),
          ),
          if (book != null && plan != null)
            _picker(
              s('xls.sheet'),
              book.workbook.sheetName(plan.sheet),
              s('xls.chooseSheet'),
              book.workbook.sheets,
              (name) => _setSource('sheet', name, book),
            ),
          if (error != null)
            InkWell(
              onTap: errorLine == 0
                  ? null
                  : () {
                      d.table = false;
                      d.goToLater(errorLine);
                    },
              child: Container(
                margin: const EdgeInsets.only(top: 8),
                color: Ui.errorLight,
                padding: const EdgeInsets.all(8),
                child: Text(
                  '${errorLine == 0 ? '' : '${s('line', {'n': errorLine})}: '}${_text(error)}',
                  style: TextStyle(color: Ui.error),
                ),
              ),
            ),
          for (final input in const [true, false]) ...[
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      s(input ? 'xls.input' : 'xls.output').toUpperCase(),
                      style: Ui.sectionLabel,
                    ),
                  ),
                  _small(
                    Icons.add,
                    s('xls.add'),
                    () => _add(input, plan, book),
                  ),
                ],
              ),
            ),
            if (_draft case final draft?
                when draft.line == null && draft.input == input)
              _fields(draft, plan, book),
            for (final r in plan?.ranges ?? const <CellRange>[])
              if (r.input == input)
                _draft != null && _draft!.line == r.line
                    ? _fields(_draft!, plan, book)
                    : _item(r, plan!, book),
          ],
        ],
      ),
    );
  }

  Widget _picker(
    String label,
    String? value,
    String hint,
    List<String> items,
    ValueChanged<String> onSelected,
  ) => Row(
    children: [
      SizedBox(width: 72, child: Text(label, style: Ui.small)),
      Expanded(
        child: Align(
          alignment: Alignment.centerLeft,
          child: PopupMenuButton<String>(
            tooltip: hint,
            onSelected: onSelected,
            itemBuilder: (_) => [
              for (final i in items)
                PopupMenuItem(value: i, height: Ui.menuItem, child: Text(i)),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      value ?? hint,
                      overflow: TextOverflow.ellipsis,
                      style: value == null || items.contains(value)
                          ? null
                          : TextStyle(color: Ui.error),
                    ),
                  ),
                  Icon(Icons.expand_more, size: 16, color: Ui.textSecondary),
                ],
              ),
            ),
          ),
        ),
      ),
    ],
  );

  Widget _small(IconData icon, String tip, VoidCallback? f) => IconButton(
    onPressed: f,
    tooltip: tip,
    icon: Icon(icon, size: 16),
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints.tightFor(width: 28, height: 28),
  );

  Widget _fields(_Draft draft, XlsDataPlan? plan, WorkbookFile? book) {
    final s = state.strings;
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    const key = LogicalKeyboardKey.keyZ;
    void apply() => _apply(draft, plan, book);
    Widget field(
      String label,
      TextEditingController c,
      FocusNode focus,
      ValueChanged<String> onChanged,
      VoidCallback onDone, {
      Key? key,
    }) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: TextField(
        key: key,
        controller: c,
        focusNode: focus,
        onChanged: onChanged,
        onEditingComplete: onDone,
        // the field keeps the focus while the mouse chooses the cells
        onTapOutside: (_) {},
        style: TextStyle(fontSize: 12, fontFamily: Ui.monospace),
        decoration: InputDecoration(
          labelText: label,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 10,
          ),
        ),
      ),
    );
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): _finish},
      // undo in the fields, not in the file
      child: Shortcuts(
        shortcuts: {
          SingleActivator(key, meta: mac, control: !mac): const UndoTextIntent(
            SelectionChangedCause.keyboard,
          ),
          SingleActivator(key, meta: mac, control: !mac, shift: true):
              const RedoTextIntent(SelectionChangedCause.keyboard),
        },
        child: Container(
          margin: const EdgeInsets.only(top: 4),
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
          decoration: BoxDecoration(
            color: Ui.surface,
            border: Border.all(color: Ui.accent, width: 1.5),
            borderRadius: BorderRadius.circular(Ui.radius),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              field(
                s('xls.name'),
                draft.name,
                draft.nameFocus,
                (_) => setState(() => draft.error = null),
                () =>
                    draft.complete ? apply() : draft.cellsFocus.requestFocus(),
                key: const ValueKey('xls.name'),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(s('xls.addHint'), style: Ui.small),
              ),
              field(
                s('xls.range'),
                draft.cells,
                draft.cellsFocus,
                (text) {
                  setState(() => draft.error = null);
                  final pick = book?.pick;
                  if (pick == null) return;
                  final now = parseReference(text, _sheetOf(plan, book!));
                  pick.from = now?.$1;
                  pick.to = now?.$2;
                  book.setPick(pick);
                },
                () => draft.complete ? apply() : draft.nameFocus.requestFocus(),
                key: const ValueKey('xls.cells'),
              ),
              if (book != null)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(s('xls.pick'), style: Ui.small),
                ),
              if (draft.error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(draft.error!, style: TextStyle(color: Ui.error)),
                ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(onPressed: _finish, child: Text(s('cancel'))),
                  const SizedBox(width: 6),
                  FilledButton(
                    onPressed: draft.complete ? apply : null,
                    child: Text(s('ok')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _item(CellRange r, XlsDataPlan plan, WorkbookFile? book) {
    final s = state.strings;
    final parts = RegExp(
      r'^\s*(%?)(.*?)\s*<\s*(.*?)\s*>',
    ).firstMatch(_lines.elementAtOrNull(r.line - 1) ?? '');
    final name = parts?[2] ?? r.name, cells = parts?[3] ?? '';
    final chosen = r.line == _line;
    final marked = chosen ? _marked(plan, book) : null;
    final mono = TextStyle(fontSize: 12, fontFamily: Ui.monospace);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Material(
        color: chosen ? _fill(r) : Ui.surface,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: chosen ? _color(r) : Ui.border),
          borderRadius: BorderRadius.circular(Ui.radius),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _choose(r, book),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Column(
              children: [
                SizedBox(
                  height: 30,
                  child: Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        margin: const EdgeInsets.only(right: 8),
                        decoration: BoxDecoration(
                          color: _color(r),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      Expanded(
                        child: Tooltip(
                          message: name,
                          child: Text(
                            name,
                            style: mono,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 120),
                        child: Text(
                          cells,
                          style: mono.copyWith(color: Ui.textSecondary),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                if (chosen)
                  Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: marked == null || marked == cells
                              ? null
                              : TextButton(
                                  style: TextButton.styleFrom(
                                    foregroundColor: Ui.accent,
                                    padding: EdgeInsets.zero,
                                    minimumSize: const Size(0, 28),
                                  ),
                                  onPressed: () => _replaceLine(
                                    r.line,
                                    '${parts?[1] ?? ''}$name < $marked >',
                                    book,
                                  ),
                                  child: Tooltip(
                                    message: s('xls.take'),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      spacing: 4,
                                      children: [
                                        // the web font has no →
                                        const Icon(
                                          Icons.arrow_forward,
                                          size: 14,
                                        ),
                                        Flexible(
                                          child: Text(
                                            marked,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                        ),
                      ),
                      _small(
                        Icons.edit_outlined,
                        s('xls.edit'),
                        () => _start(
                          _Draft(
                              r.input,
                              parts?[1] ?? '',
                              r.line,
                              _lines[r.line - 1],
                            )
                            ..name.text = name
                            ..cells.text = cells,
                          plan,
                          book,
                        ),
                      ),
                      _small(Icons.delete_outline, s('xls.remove'), () {
                        final start = _offset(r.line - 1);
                        final end = start + _lines[r.line - 1].length;
                        _edit(
                          TextEdit(
                            start,
                            end < d.text.length ? end + 1 : end,
                            '',
                          ),
                          book,
                        );
                        setState(() => _line = null);
                      }),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
