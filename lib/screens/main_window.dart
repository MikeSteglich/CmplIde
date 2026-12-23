import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:window_manager/window_manager.dart';

import '../models/clp_problem.dart';
import '../models/cmpl_message.dart';
import '../services/cmpl_paths.dart';
import '../services/cmpl_runner.dart';
import '../services/cmpl_settings.dart';
import '../widgets/cmpl_highlighting_controller.dart';

/// Dart/Flutter port of Coliop's ColiopUi main window.
class MainWindow extends StatefulWidget {
  const MainWindow({super.key, this.initialFile});

  final String? initialFile;

  @override
  State<MainWindow> createState() => _MainWindowState();
}

SingleActivator _accel(LogicalKeyboardKey key, {bool shift = false}) {
  return SingleActivator(
    key,
    control: !Platform.isMacOS,
    meta: Platform.isMacOS,
    shift: shift,
  );
}

class _MainWindowState extends State<MainWindow>
    with TickerProviderStateMixin, WindowListener {
  final ClpProblem problem = ClpProblem();
  final CmplSettings settings = CmplSettings();
  final CmplPaths paths = CmplPaths();

  late final TabController problemTabController =
      TabController(length: 3, vsync: this)
        ..addListener(_onProblemTabChanged);

  final CmplEditingController editorController = CmplEditingController();
  final TextEditingController outputController = TextEditingController();
  final TextEditingController solutionController = TextEditingController();
  final UndoHistoryController editorUndoController = UndoHistoryController();

  final FocusNode editorFocusNode = FocusNode();
  final FocusNode outputFocusNode = FocusNode();
  final FocusNode solutionFocusNode = FocusNode();

  final ScrollController outputScrollController = ScrollController();
  final ScrollController solutionScrollController = ScrollController();
  final ScrollController editorHorizontalScrollController = ScrollController();

  final List<Object> messageItems = [];
  bool messageTabVisible = false;
  bool showFileList = false;
  int activeFileListIndex = 0;

  double fontSize = 13;
  String cmplCwd = '';

  bool isSolving = false;
  CmplRunner? runner;
  StreamSubscription<String>? _outputSub;

  int currentTabIndex = 0;
  String _lastEditorText = '';

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    windowManager.setPreventClose(true);
    editorController.addListener(_onEditorChanged);
    _init();
  }

  Future<void> _init() async {
    final loaded = await settings.load();
    if (loaded) {
      cmplCwd = settings.cwd;
      if (settings.editorFontSize > 0) fontSize = settings.editorFontSize;
      if (mounted) setState(() {});
    }

    if (widget.initialFile != null) {
      await _openFirstProblem(widget.initialFile!);
    }
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    problemTabController.dispose();
    editorController.dispose();
    outputController.dispose();
    solutionController.dispose();
    editorUndoController.dispose();
    editorFocusNode.dispose();
    outputFocusNode.dispose();
    solutionFocusNode.dispose();
    outputScrollController.dispose();
    solutionScrollController.dispose();
    editorHorizontalScrollController.dispose();
    _outputSub?.cancel();
    runner?.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------
  // window lifecycle (mirrors ColiopUi::on_actionQuit / the ~ColiopUi dtor)
  // ---------------------------------------------------------------------

  @override
  void onWindowClose() async {
    await _confirmSaveIfNeeded();
    await _saveSettings();
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
  }

  Future<void> _confirmSaveIfNeeded() async {
    if (problem.isProblemChanged && editorController.text.trim().isNotEmpty) {
      if (problem.problemName.isEmpty) {
        if (await _askYesNo('Save file',
            'New Problem is changed. \n\nDo you want to save it?')) {
          final loc = await getSaveLocation(acceptedTypeGroups: [
            const XTypeGroup(
                label: 'CMPL or CMPLData Files', extensions: ['cmpl', 'cdat']),
          ]);
          if (loc != null && loc.path.isNotEmpty) {
            await _saveProblem(loc.path);
          }
        }
      } else {
        final sName = p.join(
            problem.problemPath, problem.cmplListElement(problem.activeCmplIndex));
        if (await _askYesNo(
            'Save file', 'File <$sName> is changed. \n\nDo you want to save it?')) {
          await _saveProblem(sName);
        }
      }
    }
  }

  Future<void> _saveSettings() async {
    settings.cwd = cmplCwd;
    settings.editorFontSize = fontSize;
    await settings.save();
  }

  // ---------------------------------------------------------------------
  // editor state (mirrors on_cmplEditorChanged / cmplList / checkAsyncMode)
  // ---------------------------------------------------------------------

  void _onEditorChanged() {
    if (editorController.text == _lastEditorText) {
      return; // a selection-only change, not an actual edit
    }
    _lastEditorText = editorController.text;
    setState(() => problem.isProblemChanged = true);
    if (problem.problemName.isNotEmpty && problem.activeCmplIndex == 0) {
      _rebuildCmplList();
    }
  }

  void _onProblemTabChanged() {
    if (problemTabController.indexIsChanging) return;
    setState(() => currentTabIndex = problemTabController.index);
  }

  /// Dart port of ColiopUi::cmplList(): scans the editor for %data / %xlsdata
  /// / %include directives to build the list of files belonging to the
  /// problem, and shows/hides the file list pane accordingly.
  void _rebuildCmplList() {
    if (problem.problemName.isEmpty || problem.activeCmplIndex != 0) return;

    problem.clearCmplList();
    problem.addCmplList(problem.problemName);

    final lines = editorController.text.split('\n');
    var commentSec = false;

    for (final line in lines) {
      final trimmed = line.trim();

      if (trimmed.startsWith('#') || trimmed.startsWith('//')) continue;
      if (trimmed.startsWith('/*')) commentSec = true;

      if (commentSec) {
        if (trimmed.contains('*/')) {
          commentSec = false;
        } else {
          continue;
        }
      }

      if (RegExp(r'%data(\s*)[\:\n\r]{1}').hasMatch(line)) {
        problem.addCmplList('${problem.problemBaseName}.cdat');
        continue;
      }
      final dataMatch =
          RegExp(r'%data\s*([a-zA-Z0-9\-_\\./]*)').firstMatch(line);
      if (dataMatch != null) {
        final cap = dataMatch.group(1)?.trim() ?? '';
        problem.addCmplList(
            cap.isNotEmpty ? cap : '${problem.problemBaseName}.cdat');
        continue;
      }

      if (RegExp(r'%xlsdata(\s*)[\:\n\r]{1}').hasMatch(line)) {
        problem.addCmplList('${problem.problemBaseName}.xdat');
        continue;
      }
      final xlsMatch =
          RegExp(r'%xlsdata\s*([a-zA-Z0-9\-_\\./]*)').firstMatch(line);
      if (xlsMatch != null) {
        final cap = xlsMatch.group(1)?.trim() ?? '';
        problem.addCmplList(
            cap.isNotEmpty ? cap : '${problem.problemBaseName}.xdat');
        continue;
      }

      final includeMatch =
          RegExp(r'%include([ a-zA-Z0-9\-_\\./]*)').firstMatch(line);
      if (includeMatch != null) {
        final cap = includeMatch.group(1)?.trim() ?? '';
        if (cap.isNotEmpty) problem.addCmplList(cap);
      }
    }

    _setShowFileList(problem.cmplListLength > 1);
  }

  void _checkAsyncMode() {
    final probText = editorController.text
        .split(RegExp(r'[\r\n]'))
        .where((l) => l.isNotEmpty);
    var isComment = false;

    for (final line in probText) {
      final trimmed = line.trim();
      if (!isComment && !trimmed.startsWith('#') && line.contains('/*')) {
        isComment = true;
      }
      if (isComment && line.contains('*/')) isComment = false;

      if (!isComment && !trimmed.startsWith('#')) {
        if (line.contains('-url')) problem.asyncMode = AsyncMode.solve;
        if (line.contains('-send')) problem.asyncMode = AsyncMode.send;
        if (line.contains('-knock')) problem.asyncMode = AsyncMode.knock;
        if (line.contains('-retrieve')) problem.asyncMode = AsyncMode.retrieve;
      }
    }
  }

  void _setMessageTabVisible(bool visible) {
    messageTabVisible = visible;
    setState(() {});
  }

  void _setShowFileList(bool show) {
    showFileList = show;
    setState(() {});
  }

  int _currentLineNumber() {
    final offset = editorController.selection.baseOffset;
    if (offset < 0) return 1;
    final textBefore = editorController.text.substring(
        0, offset.clamp(0, editorController.text.length));
    return '\n'.allMatches(textBefore).length + 1;
  }

  void _gotoLine(int lineNumber) {
    final lines = editorController.text.split('\n');
    final clamped = lineNumber.clamp(1, lines.length);
    var offset = 0;
    for (var i = 0; i < clamped - 1; i++) {
      offset += lines[i].length + 1;
    }
    final lineLength = lines[clamped - 1].length;
    setState(() {
      editorController.selection =
          TextSelection(baseOffset: offset, extentOffset: offset + lineLength);
    });
    editorFocusNode.requestFocus();
  }

  // ---------------------------------------------------------------------
  // file operations (mirrors on_actionNew/Open/Save/SaveAs_Problem)
  // ---------------------------------------------------------------------

  void _newProblem() {
    setState(() {
      editorController.text = 'par:\n\nvar:\n\nobj:\n\ncon:\n\n';
      _lastEditorText = editorController.text;
      problem.setDefaults();
      problem.isProblemChanged = true;
      outputController.text = '';
      solutionController.text = '';
      messageItems.clear();
      currentTabIndex = 0;
      problemTabController.index = 0;
      _setMessageTabVisible(false);
      _setShowFileList(false);
    });
    windowManager.setTitle('Cmpl Studio - New problem');
  }

  Future<void> _openProblemDialog() async {
    try {
      final file = await openFile(
        acceptedTypeGroups: [
          const XTypeGroup(label: 'CMPL Files', extensions: ['cmpl']),
        ],
        initialDirectory: cmplCwd.isNotEmpty ? cmplCwd : null,
      );
      if (file == null) return;

      setState(() {
        problem.activeCmplIndex = 0;
        problemTabController.index = 0;
      });

      problem.setProblem(file.path);
      final ok = await _loadFileIntoEditor(file.path);
      if (!ok) return;

      setState(() {
        problem.isProblemChanged = false;
        messageItems.clear();
        outputController.text = '';
        solutionController.text = '';
        _setMessageTabVisible(false);
        cmplCwd = p.dirname(file.path);
      });

      await windowManager.setTitle('Cmpl Studio - ${problem.problemName}');
      _rebuildCmplList();
    } catch (e) {
      await _showWarning('ERROR', 'Cannot open file dialog: $e');
    }
  }

  Future<void> _openFirstProblem(String fileName) async {
    problem.setProblem(fileName);
    final ok = await _loadFileIntoEditor(fileName);
    if (!ok) return;

    setState(() {
      problem.isProblemChanged = false;
      messageItems.clear();
      outputController.text = '';
      solutionController.text = '';
      _setMessageTabVisible(false);
      problem.activeCmplIndex = 0;
      problemTabController.index = 0;
    });

    await windowManager.setTitle('Cmpl Studio - ${problem.problemName}');
    _rebuildCmplList();
  }

  Future<bool> _loadFileIntoEditor(String path) async {
    final file = File(path);
    if (!await file.exists()) {
      await _showWarning('ERROR', 'Cannot find file <$path>');
      return false;
    }
    
    try {
      final content = await file.readAsString();
      setState(() {
        editorController.text = content;
        _lastEditorText = content;
      });
      return true;
    } catch (e) {
      // Handle macOS sandbox restrictions
      if (e.toString().contains('Operation not permitted') || 
          e.toString().contains('Permission denied')) {
        if (await _askYesNo('Access Denied',
            'Cannot access file due to sandbox restrictions.\n\n'
            'Please select the project folder to grant access to its files.')) {
          final selectedDirectory = await getDirectoryPath(
            initialDirectory: p.dirname(path),
          );
          if (selectedDirectory != null && selectedDirectory.isNotEmpty) {
            cmplCwd = selectedDirectory;
            return await _loadFileIntoEditor(path);
          }
        }
        return false;
      }
      
      await _showWarning('ERROR', 'Cannot read file <$path>:\n$e');
      return false;
    }
  }

  Future<bool> _saveProblem(String fileName) async {
    try {
      await File(fileName).writeAsString(editorController.text);
      setState(() => problem.isProblemChanged = false);
      return true;
    } catch (e) {
      // Handle macOS sandbox restrictions
      if (e.toString().contains('Operation not permitted') || 
          e.toString().contains('Permission denied')) {
        if (await _askYesNo('Access Denied',
            'Cannot access file due to sandbox restrictions.\n\n'
            'Please select a location to save the file.')) {
          final loc = await getSaveLocation(acceptedTypeGroups: [
            const XTypeGroup(
                label: 'CMPL or CMPLData Files', extensions: ['cmpl', 'cdat', 'xdat']),
          ]);
          if (loc != null && loc.path.isNotEmpty) {
            try {
              await File(loc.path).writeAsString(editorController.text);
              setState(() => problem.isProblemChanged = false);
              return true;
            } catch (e2) {
              await _showWarning('ERROR', 'Cannot save file <${loc.path}>:\n$e2');
              return false;
            }
          }
        }
        return false;
      }
      
      await _showWarning('ERROR', 'Cannot save file <$fileName>:\n$e');
      return false;
    }
  }

  Future<void> _actionSaveProblem() async {
    String? fn;
    if (problem.problemName.isEmpty) {
      final loc = await getSaveLocation(acceptedTypeGroups: [
        const XTypeGroup(
            label: 'CMPL or CMPLData Files', extensions: ['cmpl', 'cdat']),
      ]);
      fn = loc?.path;
    } else {
      fn = p.join(
          problem.problemPath, problem.cmplListElement(problem.activeCmplIndex));
    }
    if (fn == null || fn.isEmpty) return;

    await _saveProblem(fn);
    if (problem.activeCmplIndex == 0) {
      problem.setProblem(fn);
      await windowManager.setTitle('Cmpl Studio - ${problem.problemName}');
      setState(() => problemTabController.index = 0);
    }
    cmplCwd = p.dirname(fn);
  }

  Future<void> _actionSaveProblemAs() async {
    final loc = await getSaveLocation(acceptedTypeGroups: [
      const XTypeGroup(
          label: 'CMPL or CMPLData Files', extensions: ['cmpl', 'cdat']),
    ]);
    final fn = loc?.path;
    if (fn == null || fn.isEmpty) return;

    await _saveProblem(fn);
    if (problem.activeCmplIndex == 0) {
      problem.setProblem(fn);
      await windowManager.setTitle('Cmpl Studio - ${problem.problemName}');
      setState(() => problemTabController.index = 0);
      _rebuildCmplList();
    }
    cmplCwd = p.dirname(fn);
  }

  Future<void> _onFileListTap(int index) async {
    if (index == problem.activeCmplIndex) return;

    if (problem.isProblemChanged) {
      final sName = p.join(
          problem.problemPath, problem.cmplListElement(problem.activeCmplIndex));
      if (await _askYesNo(
          'Save file', 'File <$sName> is changed. \n\nDo you want to save it?')) {
        await _saveProblem(sName);
      }
    }

    final fName = p.join(problem.problemPath, problem.cmplListElement(index));
    final file = File(fName);
    var newIndex = index;

    if (!await file.exists()) {
      if (await _askYesNo('Save file',
          'File <$fName> does not exist. \n\nDo you want to create it?')) {
        try {
          await file.create();
          setState(() => problem.activeCmplIndex = index);
          await _loadFileIntoEditor(fName);
        } catch (e) {
          await _showWarning('Error', 'Cannot create file <$fName>: $e');
          newIndex = problem.activeCmplIndex;
        }
      } else {
        newIndex = problem.activeCmplIndex;
      }
    } else {
      setState(() => problem.activeCmplIndex = newIndex);
      final ok = await _loadFileIntoEditor(fName);
      if (!ok) {
        newIndex = problem.activeCmplIndex;
      }
    }

    setState(() {
      activeFileListIndex = newIndex;
      problem.activeCmplIndex = newIndex;
    });
  }

  Future<void> _onMessageTap(CmplMessage msg) async {
    var idx = 0;
    for (var i = 0; i < problem.cmplListLength; i++) {
      if (problem.cmplListElement(i).contains(msg.file)) {
        idx = i;
        break;
      }
    }

    final fileName = p.join(problem.problemPath, problem.cmplListElement(idx));
    setState(() {
      activeFileListIndex = idx;
      problem.activeCmplIndex = idx;
    });
    await _loadFileIntoEditor(fileName);
    setState(() => problemTabController.index = 0);
    _gotoLine(msg.line);
  }

  // ---------------------------------------------------------------------
  // solving (mirrors on_actionSolve / on_actionCancel / on_cmplFinished ...)
  // ---------------------------------------------------------------------

  Future<void> _actionSolve() async {
    if (problem.isProblemChanged) {
      final sName = p.join(
          problem.problemPath, problem.cmplListElement(problem.activeCmplIndex));
      if (await _askYesNo(
          'Save file', 'File <$sName> is changed. \n\nDo you want to save it?')) {
        await _saveProblem(sName);
      }
    }

    _checkAsyncMode();

    final r = CmplRunner(cmplBinary: paths.cmplBinary, problem: problem);
    runner = r;

    r.onStarted = () {
      if (!mounted) return;
      setState(() {
        isSolving = true;
        problemTabController.index = 1;
      });
    };
    r.onFinished = () => _onCmplFinished(r);
    r.onError = (msg) => _onCmplError(r, msg);

    _outputSub = r.output.listen((chunk) {
      if (!mounted) return;
      setState(() => outputController.text += chunk);
      _scrollToEnd(outputScrollController);
    });

    setState(() {
      outputController.text = '';
      solutionController.text = '';
      problemTabController.index = 1;
      messageItems.clear();
      _setMessageTabVisible(false);
    });

    await r.run();
  }

  void _actionCancel() {
    runner?.cancelProblem();
    setState(() {
      isSolving = false;
      outputController.text += '\nCmpl has been canceled';
      messageItems.add('Cmpl has been canceled');
    });
  }

  void _onCmplFinished(CmplRunner r) {
    if (!mounted) return;
    setState(() {
      isSolving = false;

      if (r.generalStatus == 'internalError') {
        _setMessageTabVisible(true);
        problemTabController.index = 0;
        messageItems.add(r.cmplErrorMessage);
      } else if (r.generalStatus == 'normal') {
        if (problem.asyncMode == AsyncMode.solve ||
            problem.asyncMode == AsyncMode.retrieve) {
          if (r.solutionFound) {
            solutionController.text = r.solutionText;
            problemTabController.index = 2;
          } else {
            problemTabController.index = 1;
          }
        }
      } else if (r.generalStatus == 'error') {
        _setMessageTabVisible(true);
        problemTabController.index = 0;
        messageItems.add(r.statusMessage);
        if (r.nrOfMessages > 0) {
          messageItems.add('Click an error message to access it in your code.');
          messageItems.addAll(r.cmplMessages);
        }
      }

      runner = null;
    });
    _outputSub?.cancel();
  }

  void _onCmplError(CmplRunner r, String msg) {
    if (!mounted) return;
    setState(() {
      isSolving = false;
      outputController.text += r.generalStatus;
      messageItems.add(r.cmplErrorMessage);
      _setMessageTabVisible(true);
      runner = null;
    });
    _outputSub?.cancel();
  }

  void _scrollToEnd(ScrollController controller) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (controller.hasClients) {
        controller.jumpTo(controller.position.maxScrollExtent);
      }
    });
  }

  // ---------------------------------------------------------------------
  // helper external processes (New window / CMPL manual / CmplShell)
  // ---------------------------------------------------------------------

  Future<void> _newColiopWindow() async {
    try {
      await Process.start(Platform.resolvedExecutable, []);
    } catch (_) {
      await _showWarning('ERROR', 'Could not open a new Cmpl Studio window');
    }
  }

  Future<void> _openManual() async {
    try {
      await Process.start(paths.manualBinary, []);
    } catch (_) {
      await _showWarning(
          'ERROR', 'Cannot find manual handler <${paths.manualBinary}>');
    }
  }

  Future<void> _openCmplShell() async {
    try {
      if (Platform.isWindows) {
        await Process.start(
            'rundll32', ['url.dll,FileProtocolHandler', paths.cmplShellPath]);
      } else if (Platform.isMacOS) {
        await Process.start('open', [paths.cmplShellPath]);
      } else {
        await Process.start(paths.cmplShellPath, []);
      }
    } catch (_) {
      await _showWarning(
          'ERROR', 'Cannot start CmplShell <${paths.cmplShellPath}>');
    }
  }

  // ---------------------------------------------------------------------
  // editing actions (mirrors on_action{Copy,Cut,Paste,Undo,Redo,Zoom*,Print})
  // ---------------------------------------------------------------------

  void _copy() {
    if (editorFocusNode.hasFocus) {
      _copyFrom(editorController);
    } else if (outputFocusNode.hasFocus) {
      _copyFrom(outputController);
    } else if (solutionFocusNode.hasFocus) {
      _copyFrom(solutionController);
    }
  }

  void _copyFrom(TextEditingController controller) {
    final sel = controller.selection;
    if (!sel.isValid || sel.isCollapsed) return;
    Clipboard.setData(ClipboardData(text: sel.textInside(controller.text)));
  }

  void _cut() {
    final sel = editorController.selection;
    if (!sel.isValid || sel.isCollapsed) return;
    Clipboard.setData(ClipboardData(text: sel.textInside(editorController.text)));
    final newText = editorController.text
        .replaceRange(sel.start, sel.end, '');
    editorController.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: sel.start),
    );
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData('text/plain');
    if (data?.text == null) return;
    final sel = editorController.selection;
    final text = editorController.text;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    final newText = text.replaceRange(start, end, data!.text!);
    editorController.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: start + data.text!.length),
    );
  }

  void _zoomIn() => setState(() => fontSize = fontSize + 1);
  void _zoomOut() => setState(() => fontSize = (fontSize - 1).clamp(6, 72));

  Future<void> _goToLineDialog() async {
    final controller = TextEditingController(text: '${_currentLineNumber()}');
    final maxLine = editorController.text.split('\n').length;
    final result = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Line number'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: 'Enter a line number (1-$maxLine)'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel')),
          TextButton(
            onPressed: () =>
                Navigator.of(ctx).pop(int.tryParse(controller.text)),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    if (result != null) _gotoLine(result);
  }

  Future<void> _actionPrint() async {
    String content;
    switch (currentTabIndex) {
      case 0:
        content = editorController.text;
        break;
      case 1:
        content = outputController.text;
        break;
      case 2:
        content = solutionController.text;
        break;
      default:
        content = '';
    }
    if (content.isEmpty) return;

    try {
      await Printing.layoutPdf(
        name: 'Cmpl Studio',
        dynamicLayout: false,
        onLayout: (format) async {
          final doc = pw.Document();
          doc.addPage(
            pw.MultiPage(
              build: (context) => [
                pw.Text(content, style: const pw.TextStyle(fontSize: 9)),
              ],
            ),
          );
          return doc.save();
        },
      );
    } catch (e) {
      if (mounted) {
        await _showWarning('Print error', 'Cannot print the document:\n$e');
      }
    }
  }

  // ---------------------------------------------------------------------
  // small dialogs (mirrors clpAnswerMessage / clpWarning)
  // ---------------------------------------------------------------------

  Future<bool> _askYesNo(String title, String msg) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(msg),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('No')),
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Yes')),
        ],
      ),
    );
    return result ?? false;
  }

  Future<void> _showWarning(String title, String msg) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(msg),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('OK')),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // derived enabled/visible state
  // ---------------------------------------------------------------------

  bool get _editorTabActive => currentTabIndex == 0;

  bool get _canPrint {
    switch (currentTabIndex) {
      case 0:
        return editorController.text.isNotEmpty;
      case 1:
        return outputController.text.isNotEmpty;
      case 2:
        return solutionController.text.isNotEmpty;
      default:
        return false;
    }
  }

  String get _editorFontFamily => Platform.isMacOS ? 'Menlo' : 'monospace';

  // letterSpacing is pinned to 0 rather than left to inherit the ambient
  // theme's default: Material's default TextTheme applies non-zero letter
  // spacing, which the no-wrap width measurement below doesn't know about.
  // On a long line that gap compounds across every character and the line
  // wraps regardless of the measured width's safety buffer.
  TextStyle get _editorTextStyle => TextStyle(
        fontFamily: _editorFontFamily,
        fontSize: fontSize,
        height: 1.0,
        letterSpacing: 0,
      );

  bool get _canSave => problem.isProblemChanged && editorController.text.isNotEmpty;
  bool get _canSaveAs =>
      editorController.text.isNotEmpty && problem.activeCmplIndex == 0;
  bool get _canSolve => !isSolving && problem.problem.isNotEmpty;
  bool get _canCancel => isSolving;

  // ---------------------------------------------------------------------
  // build
  // ---------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        _accel(LogicalKeyboardKey.keyN): _newProblem,
        _accel(LogicalKeyboardKey.keyN, shift: true): () => _newColiopWindow(),
        _accel(LogicalKeyboardKey.keyO): () => _openProblemDialog(),
        _accel(LogicalKeyboardKey.keyS):
            _canSave ? () => _actionSaveProblem() : () {},
        _accel(LogicalKeyboardKey.keyS, shift: true): () =>
            _actionSaveProblemAs(),
        _accel(LogicalKeyboardKey.keyP):
            _canPrint ? () => _actionPrint() : () {},
        _accel(LogicalKeyboardKey.keyQ): () => windowManager.close(),
        _accel(LogicalKeyboardKey.keyZ):
            _editorTabActive ? () => editorUndoController.undo() : () {},
        _accel(LogicalKeyboardKey.keyY):
            _editorTabActive ? () => editorUndoController.redo() : () {},
        _accel(LogicalKeyboardKey.keyX): _editorTabActive ? _cut : () {},
        _accel(LogicalKeyboardKey.keyC): _copy,
        _accel(LogicalKeyboardKey.keyV):
            _editorTabActive ? () => _paste() : () {},
        _accel(LogicalKeyboardKey.equal): _zoomIn,
        _accel(LogicalKeyboardKey.minus): _zoomOut,
        _accel(LogicalKeyboardKey.keyG):
            _editorTabActive ? () => _goToLineDialog() : () {},
        const SingleActivator(LogicalKeyboardKey.f5):
            _canSolve ? () => _actionSolve() : () {},
        const SingleActivator(LogicalKeyboardKey.f6):
            _canCancel ? _actionCancel : () {},
      },
      child: PlatformMenuBar(
        menus: _buildPlatformMenus(),
        child: Focus(
          autofocus: true,
          child: Scaffold(
            appBar: PreferredSize(
              preferredSize: const Size.fromHeight(48),
              child: _buildToolbar(),
            ),
            body: _buildBody(),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // menu bar (mirrors the <QMenuBar> in coliopui.ui)
  // ---------------------------------------------------------------------

  List<PlatformMenuItem> _buildPlatformMenus() {
    return [
      if (Platform.isMacOS)
        const PlatformMenu(
          label: 'Cmpl Studio',
          menus: [
            PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.about,
            ),
            PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.servicesSubmenu,
            ),
            PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.hide,
            ),
            PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.hideOtherApplications,
            ),
            PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.showAllApplications,
            ),
            PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.quit,
            ),
          ],
        ),
      PlatformMenu(label: 'File', menus: [
        _platformItem('New Cmpl Studio Window', _newColiopWindow,
            LogicalKeyboardKey.keyN, shift: true),
        PlatformMenuItemGroup(members: [
          _platformItem('New Problem', _newProblem, LogicalKeyboardKey.keyN),
          _platformItem('Open Problem', _openProblemDialog, LogicalKeyboardKey.keyO),
          _platformItem('Save Problem', _actionSaveProblem, LogicalKeyboardKey.keyS,
              enabled: _canSave),
          _platformItem('Save Problem as ..', _actionSaveProblemAs,
              LogicalKeyboardKey.keyS, shift: true, enabled: _canSaveAs),
        ]),
        PlatformMenuItemGroup(members: [
          _platformItem('Print', _actionPrint, LogicalKeyboardKey.keyP,
              enabled: _canPrint),
        ]),
      ]),
      PlatformMenu(label: 'Edit', menus: [
        PlatformMenuItemGroup(members: [
          _platformItem('Undo', editorUndoController.undo, LogicalKeyboardKey.keyZ,
              enabled: _editorTabActive),
          _platformItem('Redo', editorUndoController.redo, LogicalKeyboardKey.keyY,
              enabled: _editorTabActive),
        ]),
        PlatformMenuItemGroup(members: [
          _platformItem('Cut', _cut, LogicalKeyboardKey.keyX,
              enabled: _editorTabActive),
          _platformItem('Copy', _copy, LogicalKeyboardKey.keyC),
          _platformItem('Paste', _paste, LogicalKeyboardKey.keyV,
              enabled: _editorTabActive),
        ]),
        PlatformMenuItemGroup(members: [
          _platformItem('Zoom in', _zoomIn, LogicalKeyboardKey.equal),
          _platformItem('Zoom out', _zoomOut, LogicalKeyboardKey.minus),
          _platformItem('Go to line', _goToLineDialog, LogicalKeyboardKey.keyG,
              enabled: _editorTabActive),
        ]),
      ]),
      PlatformMenu(label: 'Actions', menus: [
        _platformItem('Solve', _actionSolve, LogicalKeyboardKey.f5,
            enabled: _canSolve),
        _platformItem('Cancel', _actionCancel, LogicalKeyboardKey.f6,
            enabled: _canCancel),
        if (Platform.isMacOS || Platform.isWindows)
          _platformItem('Open CmplShell', _openCmplShell, null),
      ]),
      PlatformMenu(label: 'Help', menus: [
        _platformItem('CMPL Manual', _openManual, null),
      ]),
    ];
  }

  PlatformMenuItem _platformItem(String label, VoidCallback action,
      LogicalKeyboardKey? key, {bool enabled = true, bool shift = false}) {
    return PlatformMenuItem(
      label: label,
      shortcut: key == null ? null : _accel(key, shift: shift),
      onSelected: enabled ? action : null,
    );
  }

  // ---------------------------------------------------------------------
  // toolbar (mirrors the <QToolBar name="clpToolBar"> in coliopui.ui)
  // ---------------------------------------------------------------------

  Widget _buildToolbar() {
    return Material(
      elevation: 1,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _toolButton(Icons.note_add, 'New Problem', _newProblem),
            _toolButton(Icons.folder_open, 'Open Problem', () => _openProblemDialog()),
            _toolButton(Icons.save, 'Save Problem', () => _actionSaveProblem(),
                enabled: _canSave),
            _toolButton(Icons.print, 'Print', () => _actionPrint(),
                enabled: _canPrint),
            const _ToolbarDivider(),
            _toolButton(Icons.content_cut, 'Cut', _cut, enabled: _editorTabActive),
            _toolButton(Icons.content_copy, 'Copy', _copy),
            _toolButton(Icons.content_paste, 'Paste', () => _paste(),
                enabled: _editorTabActive),
            _toolButton(Icons.undo, 'Undo', () => editorUndoController.undo(),
                enabled: _editorTabActive),
            _toolButton(Icons.redo, 'Redo', () => editorUndoController.redo(),
                enabled: _editorTabActive),
            const _ToolbarDivider(),
            _toolButton(Icons.zoom_in, 'Zoom in', _zoomIn),
            _toolButton(Icons.zoom_out, 'Zoom out', _zoomOut),
            const _ToolbarDivider(),
            _toolButton(Icons.arrow_forward, 'Go to line', () => _goToLineDialog(),
                enabled: _editorTabActive),
            const _ToolbarDivider(),
            _toolButton(Icons.play_arrow, 'Solve', () => _actionSolve(),
                enabled: _canSolve),
            _toolButton(Icons.stop, 'Cancel', _actionCancel, enabled: _canCancel),
          ],
        ),
      ),
    );
  }

  Widget _toolButton(IconData icon, String tooltip, VoidCallback onTap,
      {bool enabled = true}) {
    return Tooltip(
      message: tooltip,
      child: IconButton(
        icon: Icon(icon),
        onPressed: enabled ? onTap : null,
      ),
    );
  }

  // ---------------------------------------------------------------------
  // problem tabs pane (mirrors clpProblemTab: Problem / Output / Solution)
  // ---------------------------------------------------------------------

  Widget _buildBody() {
    if (messageTabVisible) {
      return Resizable(
        axis: Axis.vertical,
        startChild: _buildProblemTabsPane(),
        endChild: Container(
          constraints: const BoxConstraints(minHeight: 120),
          child: _buildMessageTabsPane(),
        ),
      );
    } else {
      return _buildProblemTabsPane();
    }
  }

  Widget _buildProblemTabsPane() {
    return Column(
      children: [
        TabBar(
          controller: problemTabController,
          isScrollable: true,
          tabs: const [
            Tab(text: 'Problem'),
            Tab(text: 'Output'),
            Tab(text: 'Solution'),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: problemTabController,
            children: [
              _buildEditorWithFileList(),
              _buildOutputPane(),
              _buildSolutionPane(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEditorWithFileList() {
    if (showFileList) {
      return Resizable(
        axis: Axis.horizontal,
        startChild: _buildEditorPane(),
        endChild: Container(
          constraints: const BoxConstraints(maxWidth: 300, minWidth: 140),
          child: _buildFileListPane(),
        ),
      );
    } else {
      return _buildEditorPane();
    }
  }

  /// Width needed to render the longest line of [text] in [style] without
  /// wrapping. Since the editor uses a monospace font, the longest line by
  /// character count is also the widest, so only that one line needs a
  /// layout pass. [textScaler] must match the one the TextField itself
  /// renders with, otherwise the measurement undershoots under a non-default
  /// system text scale and that widest line wraps regardless of the buffer.
  double _maxLineWidth(String text, TextStyle style, TextScaler textScaler) {
    if (text.isEmpty) return 0;
    var longest = '';
    for (final line in text.split('\n')) {
      if (line.length > longest.length) longest = line;
    }
    return (TextPainter(
      text: TextSpan(text: longest, style: style),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout())
        .width;
  }

  Widget _buildEditorPane() {
    final lines = editorController.text.split('\n');
    final lineHeight = (TextPainter(
      text: TextSpan(text: 'M', style: _editorTextStyle),
      textDirection: TextDirection.ltr,
    )..layout()).preferredLineHeight;
    return Row(
      children: [
        // Line numbers
        Container(
          width: 50,
          color: Colors.grey[200],
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: ListView.builder(
            itemCount: lines.length,
            itemBuilder: (context, index) {
              return SizedBox(
                height: lineHeight,
                child: Text(
                  '${index + 1}',
                  style: _editorTextStyle.copyWith(color: Colors.grey[600]),
                  textAlign: TextAlign.right,
                ),
              );
            },
          ),
        ),
        // Editor: no line wrapping, horizontal scrollbar appears once a
        // line is wider than the available space.
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final contentWidth = _maxLineWidth(editorController.text,
                      _editorTextStyle, MediaQuery.textScalerOf(context)) +
                  48;
              final width = contentWidth > constraints.maxWidth
                  ? contentWidth
                  : constraints.maxWidth;
              return Scrollbar(
                controller: editorHorizontalScrollController,
                thumbVisibility: true,
                child: SingleChildScrollView(
                  controller: editorHorizontalScrollController,
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: width,
                    height: constraints.maxHeight,
                    child: TextField(
                      controller: editorController,
                      focusNode: editorFocusNode,
                      undoController: editorUndoController,
                      maxLines: null,
                      expands: true,
                      textAlignVertical: TextAlignVertical.top,
                      style: _editorTextStyle,
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.all(8),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildFileListPane() {
    return ListView.builder(
      itemCount: problem.cmplListLength,
      itemBuilder: (context, index) {
        return ListTile(
          dense: true,
          selected: index == problem.activeCmplIndex,
          title: Text(problem.cmplListElement(index),
              style: _editorTextStyle),
          onTap: () => _onFileListTap(index),
        );
      },
    );
  }

  Widget _buildOutputPane() {
    return TextField(
      controller: outputController,
      focusNode: outputFocusNode,
      scrollController: outputScrollController,
      readOnly: true,
      maxLines: null,
      expands: true,
      textAlignVertical: TextAlignVertical.top,
      style: _editorTextStyle,
      decoration: const InputDecoration(
        border: InputBorder.none,
        contentPadding: EdgeInsets.all(8),
      ),
    );
  }

  Widget _buildSolutionPane() {
    return TextField(
      controller: solutionController,
      focusNode: solutionFocusNode,
      scrollController: solutionScrollController,
      readOnly: true,
      maxLines: null,
      expands: true,
      textAlignVertical: TextAlignVertical.top,
      style: _editorTextStyle,
      decoration: const InputDecoration(
        border: InputBorder.none,
        contentPadding: EdgeInsets.all(8),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // message tabs pane (mirrors clpMessageTab: Messages)
  // ---------------------------------------------------------------------

  Widget _buildMessageTabsPane() {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          color: Colors.grey[100],
          child: const Text('Messages'),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: messageItems.length,
            itemBuilder: (context, index) {
              final item = messageItems[index];
              if (item is CmplMessage) {
                return ListTile(
                  dense: true,
                  title: Text(item.toString(),
                      style: _editorTextStyle),
                  onTap: () => _onMessageTap(item),
                );
              }
              return ListTile(
                dense: true,
                title: Text('$item',
                    style: _editorTextStyle),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Resizable Container mit Splitter zum Anpassen der Größe
class Resizable extends StatefulWidget {
  const Resizable({
    super.key,
    required this.axis,
    required this.startChild,
    required this.endChild,
  });

  final Axis axis;
  final Widget startChild;
  final Widget endChild;

  @override
  State<Resizable> createState() => _ResizableState();
}

class _ResizableState extends State<Resizable> {
  late double _dividerPosition;

  @override
  void initState() {
    super.initState();
    _dividerPosition = 0.7; // 70% für start, 30% für end
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    setState(() {
      final renderBox = context.findRenderObject() as RenderBox?;
      if (renderBox == null) return;

      final size = renderBox.size;
      if (widget.axis == Axis.horizontal) {
        _dividerPosition = (_dividerPosition * size.width + details.delta.dx) / size.width;
      } else {
        _dividerPosition = (_dividerPosition * size.height + details.delta.dy) / size.height;
      }

      // Clamp to 0.2 - 0.8
      _dividerPosition = _dividerPosition.clamp(0.2, 0.8);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.axis == Axis.horizontal) {
      return Row(
        children: [
          Flexible(
            flex: (_dividerPosition * 100).toInt(),
            child: widget.startChild,
          ),
          MouseRegion(
            cursor: SystemMouseCursors.resizeColumn,
            child: GestureDetector(
              onHorizontalDragUpdate: _handleDragUpdate,
              child: Container(
                width: 1,
                color: Colors.grey[300],
              ),
            ),
          ),
          Flexible(
            flex: (((1 - _dividerPosition) * 100).toInt()),
            child: widget.endChild,
          ),
        ],
      );
    } else {
      return Column(
        children: [
          Flexible(
            flex: (_dividerPosition * 100).toInt(),
            child: widget.startChild,
          ),
          MouseRegion(
            cursor: SystemMouseCursors.resizeRow,
            child: GestureDetector(
              onVerticalDragUpdate: _handleDragUpdate,
              child: Container(
                height: 1,
                color: Colors.grey[300],
              ),
            ),
          ),
          Flexible(
            flex: (((1 - _dividerPosition) * 100).toInt()),
            child: widget.endChild,
          ),
        ],
      );
    }
  }
}

class _ToolbarDivider extends StatelessWidget {
  const _ToolbarDivider();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      child: VerticalDivider(width: 1),
    );
  }
}
