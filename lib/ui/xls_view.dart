/// XlsData file: the sets, parameters and outputs with their cells at the left, the Excel file at the right.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../document.dart';
import '../model/cmpl_data.dart';
import '../model/cmpl_model.dart';
import '../model/element_entry.dart';
import '../xls/workbook.dart';
import '../xls/xlsdata.dart';
import 'element_fields.dart';
import 'sheet_view.dart';
import 'theme.dart';

class XlsView extends StatefulWidget {
  final AppState state;
  final Document document;

  /// creates an Excel file with these sheets for the XlsData file; its name, null: cancelled
  final Future<String?> Function(
    String xdat,
    List<String> sheets, [
    String? name,
  ])
  onNewBook;
  final Future<String?> Function() onLoadBook;
  const XlsView({
    super.key,
    required this.state,
    required this.document,
    required this.onNewBook,
    required this.onLoadBook,
  });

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
  final buttons = GlobalKey();
  WorkbookFile? book;
  String? error;

  bool first = true; // input: a set, output: values of variables or constraints
  int rank = 1; // of a set whose cells cannot be read
  bool single = false; // the cells of a single row are one entry of a set
  List<String>? sets; // null: those that fit the cells
  String attribute = xlsAttributes.first, info = xlsInfos.first;
  bool raw = false; // an entry in another form, only its text can be changed

  _Draft(this.input, this.percent, [this.line, this.before]);

  bool get isInfo => !input && !first && !raw;

  bool get complete =>
      (isInfo || name.text.trim().isNotEmpty) && cells.text.trim().isNotEmpty;

  /// Takes the parts of an entry from [text]. While a name is typed only a text with more than a name counts.
  void read(String text, {bool typed = false}) {
    if (!input && xlsInfos.contains(text.trim())) {
      if (typed) return; // may also be the name of a variable
      first = false;
      info = text.trim();
      return;
    }
    final e = ElementEntry.parse(text, output: !input);
    if (e == null) {
      if (typed) return;
      raw = true;
      name.text = text;
      return;
    }
    if (typed && !e.isSet && e.sets.isEmpty && e.attribute == null) return;
    // [2] typed after "S set", which has been taken over already
    if (typed && input && first && int.tryParse(e.sets.join()) != null) {
      rank = int.parse(e.sets.join()).clamp(1, 99);
      single = rank > 1;
      name.text = e.name;
      return;
    }
    name.value = TextEditingValue(
      text: e.name,
      selection: TextSelection.collapsed(offset: e.name.length),
    );
    if (input && (!typed || e.isSet || e.sets.isNotEmpty)) first = e.isSet;
    if (e.isSet) {
      rank = e.rank;
      single = e.rank > 1;
    }
    if (e.sets.isNotEmpty) sets = e.sets;
    attribute = e.attribute ?? attribute;
  }

  void dispose() {
    name.dispose();
    cells.dispose();
    nameFocus.dispose();
    cellsFocus.dispose();
  }
}

class _XlsViewState extends State<XlsView> {
  static Color _c(int light, int dark) => Color(Ui.dark ? dark : light);
  static Color get _out => _c(0xFFC25A0E, 0xFFEB9A5C);
  static Color get _outFill => _c(0xFFFCEFE3, 0xFF452F1E);

  XlsDataLib? _lib;
  int? _line; // of the chosen range in the text
  _Draft? _draft;
  String? _wanted; // Excel file that is being read
  Object? _bookError;
  bool _gone = false; // the Excel file was missing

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
    // it may have been created since
    if (_bookError != null && _gone && !state.missing.contains(name)) {
      _wanted = null;
    }
    if (open == null && _wanted != name) {
      _wanted = name;
      _bookError = null;
      _gone = state.missing.contains(name);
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
        (draft.line == null && !draft.isInfo
                ? draft.nameFocus
                : draft.cellsFocus)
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
        onDone: () {
          (draft.name.text.trim().isEmpty && !draft.isInfo
                  ? draft.nameFocus
                  : draft.cellsFocus)
              .requestFocus();
          if (draft.complete) ElementFields.show(draft.buttons);
        },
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
    // the sets come first
    draft.first = !input || plan == null || !plan.ranges.any(_isInputSet);
    // several marked cells are most likely meant
    if (book != null && book.cell != book.end) {
      draft.cells.text = _marked(plan, book) ?? '';
    }
    _start(draft, plan, book);
  }

  bool _isInputSet(CellRange r) => r.input && _isSet(r);

  /// sets of the file with the number of their entries, for an input only those before it
  List<KnownSet> _known(_Draft draft, XlsDataPlan? plan) {
    final sets = <KnownSet>[];
    for (final r in plan?.ranges ?? const <CellRange>[]) {
      if (!_isInputSet(r)) continue;
      if (draft.input && draft.line != null && r.line >= draft.line!) continue;
      final head = _lines[r.line - 1].split('<').first.trim();
      final e = ElementEntry.parse(
        head.startsWith('%') ? head.substring(1) : head,
      );
      if (e == null || !e.isSet) continue;
      sets.removeWhere((s) => s.name == e.name);
      final cells = (r.row2 - r.row1 + 1) * (r.col2 - r.col1 + 1);
      sets.add((name: e.name, size: cells ~/ e.rank));
    }
    return sets;
  }

  /// rows and columns of the cells in the field, null if they cannot be read
  (int, int)? _size(_Draft draft) {
    final r = parseReference(draft.cells.text, '');
    if (r == null) return null;
    final (a, b) = r;
    return ((a.$2 - b.$2).abs() + 1, (a.$3 - b.$3).abs() + 1);
  }

  List<String> _setsOf(_Draft draft, XlsDataPlan? plan) {
    if (draft.sets case final sets?) return sets;
    final size = _size(draft);
    if (size == null) return const [];
    return fittingSets(_known(draft, plan), size.$1, size.$2).firstOrNull ??
        const [];
  }

  int _rankOf(_Draft draft) => switch (_size(draft)) {
    (final rows, final columns) => rankOf(rows, columns, single: draft.single),
    null => draft.rank,
  };

  /// text of the entry before the <
  String _head(_Draft draft, XlsDataPlan? plan) {
    final n = draft.name.text.trim();
    final name = n.startsWith('%') ? n.substring(1) : n;
    if (draft.raw) return name;
    if (draft.isInfo) return draft.info;
    if (draft.input && draft.first) {
      return ElementEntry(name, rank: _rankOf(draft)).toString();
    }
    return ElementEntry(
      name,
      sets: _setsOf(draft, plan),
      attribute: draft.input ? null : draft.attribute,
    ).toString();
  }

  /// Takes over the fields. An element that cannot be read stays open with the reason.
  void _apply(_Draft draft, XlsDataPlan? plan, WorkbookFile? book) {
    if (!draft.complete) return;
    final cells = draft.cells.text.trim();
    final sheet = book == null
        ? null
        : parseReference(cells, _sheetOf(plan, book))?.$1.$1;
    if (sheet != null && !book!.workbook.sheets.contains(sheet)) {
      setState(
        () => draft.error = state.strings('xls.noSheet', {'sheet': sheet}),
      );
      return;
    }
    final text = '${draft.percent}${_head(draft, plan)} < $cells >';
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

  /// a new Excel file, or one from another place
  Future<void> _otherBook(
    XlsDataPlan? plan, {
    bool load = false,
    String? name,
  }) async {
    final sheets = {
      if (plan != null) ...[plan.sheet, for (final r in plan.ranges) r.sheet],
    }.where((n) => n.isNotEmpty).toList();
    final book = load
        ? await widget.onLoadBook()
        : await widget.onNewBook(d.name, sheets, name);
    if (book == null || !mounted) return;
    setState(() => _wanted = null);
    if (state.bookOf[d.name] != book) _setSource('file', book, null);
  }

  Widget _noBook(XlsDataPlan? plan) {
    final s = state.strings, name = state.bookOf[d.name];
    if (name != null && !state.missing.contains(name)) {
      return Center(
        child: Text(
          _bookError == null ? '' : _text(_bookError!),
          style: Ui.small,
        ),
      );
    }
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            spacing: 12,
            children: [
              Text(
                name == null
                    ? s('xls.noBook')
                    : s('xls.notThere', {'name': name}),
                textAlign: TextAlign.center,
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton(
                    // an old Excel file cannot be created
                    onPressed: () => _otherBook(
                      plan,
                      name:
                          name != null &&
                              kindOfFile(name) == FileKind.excel &&
                              !isOutside(name)
                          ? name
                          : null,
                    ),
                    child: Text(s('file.create')),
                  ),
                  OutlinedButton(
                    onPressed: () => _otherBook(plan, load: true),
                    child: Text(s('file.load')),
                  ),
                ],
              ),
              if (state.excelFiles.isNotEmpty) ...[
                Text(s('xls.fromFolder'), style: Ui.small),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final f in state.excelFiles.take(12))
                      OutlinedButton(
                        onPressed: () => _setSource('file', f, null),
                        child: Text(f),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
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
    return LayoutBuilder(
      builder: (context, box) {
        final width = ElementFields.width(state, box.maxWidth);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: width,
              child: ListenableBuilder(
                listenable: book?.selection ?? d,
                builder: (context, _) => _form(plan, book, error, errorLine),
              ),
            ),
            ElementFields.splitter(state, width),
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
                  : _noBook(plan),
            ),
          ],
        );
      },
    );
  }

  bool _isSet(CellRange r) => RegExp(
    r'\sset\b',
  ).hasMatch(_lines.elementAtOrNull(r.line - 1)?.split('<').first ?? '');
  Color _color(CellRange r) => !r.input
      ? _out
      : _isSet(r)
      ? ElementFields.setColor
      : ElementFields.dataColor;
  Color _fill(CellRange r) => !r.input
      ? _outFill
      : _isSet(r)
      ? ElementFields.setFill
      : ElementFields.dataFill;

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
            more: {
              s('xls.newBook'): () => _otherBook(plan),
              s('xls.loadBook'): () => _otherBook(plan, load: true),
            },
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
    ValueChanged<String> onSelected, {
    Map<String, VoidCallback> more = const {},
  }) => Row(
    children: [
      SizedBox(width: 72, child: Text(label, style: Ui.small)),
      Expanded(
        child: Align(
          alignment: Alignment.centerLeft,
          child: PopupMenuButton<VoidCallback>(
            tooltip: hint,
            onSelected: (f) => f(),
            itemBuilder: (_) => [
              for (final i in items)
                PopupMenuItem(
                  value: () => onSelected(i),
                  height: Ui.menuItem,
                  child: Text(i),
                ),
              if (more.isNotEmpty && items.isNotEmpty)
                const PopupMenuDivider(height: 9),
              for (final e in more.entries)
                PopupMenuItem(
                  value: e.value,
                  height: Ui.menuItem,
                  child: Text(e.key),
                ),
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
    void apply() => _apply(draft, plan, book);
    void change(VoidCallback f) => setState(() {
      f();
      draft.error = null;
    });
    void choose(VoidCallback f) {
      change(f);
      if (draft.complete) ElementFields.show(draft.buttons);
    }

    Widget field(
      String label,
      TextEditingController c,
      FocusNode focus,
      ValueChanged<String> onChanged,
      VoidCallback onDone, {
      required Key key,
      String? size,
      String? hint,
    }) => ElementFields.row(
      label,
      SizedBox(
        height: ElementFields.height,
        child: TextField(
          key: key,
          controller: c,
          focusNode: focus,
          onChanged: onChanged,
          onEditingComplete: onDone,
          // the field keeps the focus while the mouse chooses the cells
          onTapOutside: (_) {},
          autocorrect: false,
          enableSuggestions: false,
          style: ElementFields.mono,
          decoration: ElementFields.input(hint: hint, size: size),
        ),
      ),
    );
    final size = _size(draft);
    final isSet = draft.input && draft.first && !draft.raw;
    final overSets = !draft.raw && !draft.isInfo && !isSet;
    return ElementFields.frame([
      if (!draft.raw)
        Halves(
          first: s(draft.input ? 'element.set' : 'xls.values'),
          second: s(draft.input ? 'element.parameter' : 'xls.info'),
          value: draft.first,
          onChanged: (v) => choose(() => draft.first = v),
        ),
      if (!draft.isInfo)
        field(
          s('xls.name'),
          draft.name,
          draft.nameFocus,
          (text) => change(() => draft.read(text, typed: true)),
          () => draft.complete ? apply() : draft.cellsFocus.requestFocus(),
          key: const ValueKey('xls.name'),
          hint: draft.input ? null : s('xls.outName'),
        ),
      field(
        s(draft.isInfo ? 'xls.cell' : 'xls.range'),
        draft.cells,
        draft.cellsFocus,
        (text) {
          change(() {});
          final pick = book?.pick;
          if (pick == null) return;
          final now = parseReference(text, _sheetOf(plan, book!));
          pick.from = now?.$1;
          pick.to = now?.$2;
          book.setPick(pick);
        },
        () => draft.complete || draft.isInfo
            ? apply()
            : draft.nameFocus.requestFocus(),
        key: const ValueKey('xls.cells'),
        size: size == null ? null : '${size.$1} × ${size.$2}',
        hint: book == null ? null : s('xls.pick'),
      ),
      if (isSet && size != null)
        SetSize(
          strings: s,
          rows: size.$1,
          columns: size.$2,
          rank: _rankOf(draft),
          onSingle: (v) => choose(() => draft.single = v),
        ),
      if (overSets && plan != null)
        SetsField(
          strings: s,
          known: _known(draft, plan),
          rows: size?.$1,
          columns: size?.$2,
          value: _setsOf(draft, plan),
          onChanged: (v) => choose(() => draft.sets = v),
        ),
      if (!draft.input && !draft.raw)
        ElementFields.row(
          s('xls.what'),
          draft.isInfo
              ? KeyField(
                  key: const ValueKey('xls.info'),
                  value: draft.info,
                  tooltip: s('xls.what'),
                  keys: {for (final k in xlsInfos) k: s('xls.info.$k')},
                  onChanged: (v) => choose(() => draft.info = v),
                )
              : KeyField(
                  key: const ValueKey('xls.attribute'),
                  value: draft.attribute,
                  tooltip: s('xls.what'),
                  keys: {for (final k in xlsAttributes) k: s('xls.attr.$k')},
                  onChanged: (v) => choose(() => draft.attribute = v),
                ),
        ),
      if (draft.error != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(draft.error!, style: TextStyle(color: Ui.error)),
        ),
      ElementFields.buttons(
        s,
        cancel: _finish,
        ok: draft.complete ? apply : null,
        key: draft.buttons,
      ),
    ], cancel: _finish);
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
                            ..read(name)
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
