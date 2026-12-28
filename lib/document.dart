/// An open file: text in the editor, state of the file on the disk, table of the data.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:re_editor/re_editor.dart';

import 'backend/files.dart';
import 'model/cmpl_data.dart';
import 'model/cmpl_model.dart';
import 'ui/model_colours.dart';
import 'xls/workbook.dart';

/// File of the project shown in the window.
abstract class OpenFile extends ChangeNotifier {
  String get name;
  bool get dirty;
  DateTime? modified;
}

/// An open Excel file.
/// Cells chosen with the mouse for a field outside of the sheet, which stays usable meanwhile.
class RangePick {
  CellKey? from, to;
  final void Function(CellKey from, CellKey to) onPick;

  /// the mouse button is released
  final VoidCallback onDone;
  RangePick({this.from, this.to, required this.onPick, required this.onDone});
}

class WorkbookFile extends OpenFile {
  @override
  final String name;
  Workbook _workbook;
  WorkbookFile(this.name, this._workbook, DateTime? time) {
    modified = time;
  }

  Workbook get workbook => _workbook;

  @override
  bool get dirty => _workbook.modified;

  /// sheet and selection in the window, kept when another file is shown
  String? sheet;
  CellKey? cell, end;

  /// changes with every selection in the sheet
  final selection = ValueNotifier(0);

  /// set while a field waits for cells of the sheet
  RangePick? pick;
  void setPick(RangePick? p) {
    pick = p;
    notifyListeners();
  }

  /// grows when the selection has to be scrolled into view
  int reveal = 0;

  /// without a message to the view
  void setSheet(String name) {
    if (sheet == name) return;
    sheet = name;
    if (cell?.$1 != name) cell = end = null;
  }

  void show(String name) {
    if (sheet == name) return;
    setSheet(name);
    reveal++;
    selection.value++;
    notifyListeners();
  }

  void select(CellKey from, [CellKey? to]) {
    sheet = from.$1;
    cell = from;
    end = to ?? from;
    reveal++;
    selection.value++;
    notifyListeners();
  }

  void undo() => _step((w) => w.undo());
  void redo() => _step((w) => w.redo());
  void _step(CellKey? Function(Workbook) f) {
    final k = f(_workbook);
    k == null ? notifyListeners() : select(k);
  }

  /// runs a change and shows the result
  T change<T>(T Function(Workbook w) f) {
    try {
      return f(_workbook);
    } finally {
      notifyListeners();
    }
  }

  void saved(Uint8List data, DateTime? time) {
    _workbook.saved(data);
    modified = time;
    notifyListeners();
  }

  void reload(Workbook w, DateTime? time) {
    _workbook = w;
    modified = time;
    if (!w.sheets.contains(sheet)) {
      sheet = null;
      cell = end = null;
    }
    notifyListeners();
  }
}

class Document extends OpenFile {
  @override
  final String name;
  final FileKind kind;
  late final CodeLineEditingController editor;

  /// of a model; data files are coloured by the editor itself
  final ModelColours? colours;
  final CodeScrollController scroll = CodeScrollController();
  late final CodeFindController find = CodeFindController(editor);
  FileText _file;
  late CodeLines _savedLines;
  CodeLines? _parsedLines;
  CmplData? _data;

  /// table or text view of a data file
  bool table;

  /// element shown in the table view
  String? element;

  Document(this.name, this._file, DateTime? time)
    : kind = kindOfFile(name),
      table = const {FileKind.data, FileKind.xls}.contains(kindOfFile(name)),
      colours = kindOfFile(name) == FileKind.model ? ModelColours() : null {
    editor = CodeLineEditingController(
      codeLines: _file.text.codeLines,
      options: const CodeLineOptions(indentSize: 4),
      spanBuilder: colours?.span,
    );
    colours?.editor = editor;
    modified = time;
    _savedLines = editor.codeLines;
    _lines = _savedLines;
    editor.addListener(_changed);
  }

  late CodeLines _lines;

  void _changed() {
    if (identical(_lines, editor.codeLines)) return; // only the selection
    _lines = editor.codeLines;
    _dirty = null;
    notifyListeners();
  }

  String get text => editor.text;

  bool? _dirty;
  @override
  bool get dirty => _dirty ??=
      !identical(_savedLines, editor.codeLines) && editor.text != _file.text;

  /// the text of the file: from another program or after saving
  List<int> bytesFor(String text) => _file.encode(text);

  void saved(String text, DateTime? time) {
    _file = FileText(
      text,
      latin1: _file.latin1,
      crlf: _file.crlf,
      bom: _file.bom,
    );
    modified = time;
    _savedLines = editor.codeLines;
    _dirty = null;
    notifyListeners();
  }

  void reload(FileText file, DateTime? time) {
    _file = file;
    modified = time;
    if (editor.text != file.text) replace(0, editor.text.length, file.text);
    _savedLines = editor.codeLines;
    _dirty = null;
    notifyListeners();
  }

  CmplData get data {
    if (_data == null || !identical(_parsedLines, editor.codeLines)) {
      _parsedLines = editor.codeLines;
      _data = CmplData.parse(editor.text);
    }
    return _data!;
  }

  /// Changes from the table view as one step of undo.
  void apply(List<TextEdit> edits) {
    if (edits.isEmpty) return;
    final old = editor.text;
    var start = edits.map((e) => e.start).reduce((a, b) => a < b ? a : b);
    final end = edits.map((e) => e.end).reduce((a, b) => a > b ? a : b);
    final now = applyEdits(old, edits);
    replace(start, end, now.substring(start, now.length - (old.length - end)));
  }

  /// replaces the text between two offsets
  void replace(int start, int end, String text) {
    final old = editor.text;
    final a = _position(old, start), b = _position(old, end);
    editor.runRevocableOp(
      () => editor.replaceSelection(
        text,
        CodeLineSelection(
          baseIndex: a.$1,
          baseOffset: a.$2,
          extentIndex: b.$1,
          extentOffset: b.$2,
        ),
      ),
    );
  }

  static (int, int) _position(String text, int offset) {
    final before = text.substring(0, offset);
    return (
      '\n'.allMatches(before).length,
      offset - (before.lastIndexOf('\n') + 1),
    );
  }

  /// cursor to [line] and [column], both from 1
  void goTo(int line, [int column = 1]) {
    final i = (line - 1).clamp(0, editor.codeLines.length - 1);
    final p = CodeLinePosition(
      index: i,
      offset: (column - 1).clamp(0, editor.codeLines[i].length),
    );
    editor.selection = CodeLineSelection.fromPosition(position: p);
    editor.makePositionCenterIfInvisible(p);
  }

  /// after switching to the text: the editor has to be there before it can scroll
  void goToLater(int line, [int column = 1]) {
    notifyListeners();
    Timer(const Duration(milliseconds: 80), () => goTo(line, column));
  }

  void replaceAll(String text) => replace(0, editor.text.length, text);

  void setTable(bool v) {
    table = v;
    notifyListeners();
  }

  @override
  void dispose() {
    editor.removeListener(_changed);
    find.dispose();
    editor.dispose();
    super.dispose();
  }
}
