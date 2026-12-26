/// State of the app: project folder with its files, open documents, computation and results.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'backend/backend.dart';
import 'backend/files.dart';
import 'document.dart';
import 'i18n/strings.dart';
import 'model/cmpl_data.dart';
import 'model/cmpl_model.dart';
import 'model/cmpl_result.dart';

const appName = 'Cmpl Studio';

enum RunStatus {
  none,
  running,
  solved,
  noSolution,
  done,
  checked,
  failed,
  cancelled,
}

enum ResultTab { solution, messages, output }

class ModelFiles {
  final String name;
  final List<String> files; // data and included files as named in the model
  const ModelFiles(this.name, this.files);
}

class AppState extends ChangeNotifier {
  final SharedPreferences prefs;
  final Backend backend;
  final ProjectFiles files;
  Strings strings;

  AppState(this.prefs, this.backend, this.files, this.strings);

  static Future<AppState> create({
    Backend? backend,
    ProjectFiles? files,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final language = prefs.getString('language') ?? systemLanguage();
    final s = AppState(
      prefs,
      backend ?? createLocalBackend(),
      files ?? createFiles(),
      await Strings.load(language),
    );
    s.solvers = await s.backend.solvers();
    return s;
  }

  //*********** settings ************

  static const zooms = [
    0.5,
    0.67,
    0.75,
    0.8,
    0.9,
    1.0,
    1.1,
    1.25,
    1.5,
    1.75,
    2.0,
    2.5,
  ];

  /// size of the whole user interface
  double get zoom => prefs.getDouble('zoom') ?? 1;
  void _setZoom(double v) {
    prefs.setDouble('zoom', v);
    notifyListeners();
  }

  void zoomIn() => _setZoom(
    zooms.firstWhere((z) => z > zoom + 0.01, orElse: () => zooms.last),
  );
  void zoomOut() => _setZoom(
    zooms.lastWhere((z) => z < zoom - 0.01, orElse: () => zooms.first),
  );
  void zoomReset() => _setZoom(1);

  double size(String key, double standard) => prefs.getDouble(key) ?? standard;
  void setSize(String key, double v) {
    prefs.setDouble(key, v);
    notifyListeners();
  }

  List<String> get recent => prefs.getStringList('recent') ?? const [];

  Future<void> setLanguage(String language) async {
    strings = await Strings.load(language);
    await prefs.setString('language', language);
    notifyListeners();
  }

  List<String> solvers = const [];

  /// chosen solver, null: as in the model
  String? get solver {
    final s = prefs.getString('solver');
    return solvers.contains(s) ? s : null;
  }

  set solver(String? v) {
    v == null ? prefs.remove('solver') : prefs.setString('solver', v);
    notifyListeners();
  }

  //*********** project ************

  String? directory;
  List<ModelFiles> models = const [];
  List<String> otherFiles = const [];
  final Set<String> missing = {}; // files named in a model that do not exist
  final Map<String, Document> documents = {}; // open files
  Document? current;
  String? model; // model to be solved

  String get projectName => directory == null ? '' : p.basename(directory!);
  List<Document> get unsaved => documents.values.where((d) => d.dirty).toList();
  bool isDirty(String name) => documents[name]?.dirty ?? false;

  /// Opens the folder, or the folder of the file [path].
  Future<void> openProject(String dir, {String? file}) async {
    await cancel();
    final names = await files.list(dir); // fails before anything is closed
    for (final d in documents.values) {
      d.dispose();
    }
    documents.clear();
    current = null;
    model = null;
    directory = dir;
    _closedData.clear();
    _clearResults();
    await _rebuild(names);
    await prefs.setStringList(
      'recent',
      [dir, ...recent.where((d) => d != dir)].take(10).toList(),
    );
    final last = prefs.getString('file:$dir');
    final first =
        file ??
        (names.contains(last) ? last : null) ??
        models.firstOrNull?.name;
    if (first != null) await open(first);
    model ??= models.firstOrNull?.name;
    notifyListeners();
  }

  /// reads the folder again: new files, changes by other programs
  Future<List<String>> refresh() async {
    final dir = directory;
    if (dir == null) return const [];
    final conflicts = <String>[];
    for (final d in documents.values.toList()) {
      final time = await files.modified(dir, d.name);
      if (time == null || time == d.modified) continue;
      final file = await files.read(dir, d.name);
      if (d.dirty && d.text != file.text) {
        d.modified = time; // asked once
        conflicts.add(d.name);
      } else {
        d.reload(file, time);
      }
    }
    if (dir != directory) return const [];
    await _rebuild(await files.list(dir));
    return conflicts;
  }

  Future<void> reload(String name) async => documents[name]?.reload(
    await files.read(directory!, name),
    await files.modified(directory!, name),
  );

  Future<void> _rebuild(List<String> names) async {
    final dir = directory!;
    names.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final found = <ModelFiles>[];
    final used = <String>{};
    final gone = <String>{};
    for (final n in names.where((n) => kindOfFile(n) == FileKind.model)) {
      List<String> list;
      try {
        list = filesOfModel(
          n,
          documents[n]?.text ?? (await files.read(dir, n)).text,
        );
      } catch (_) {
        list = const []; // not readable: shown without its files
      }
      found.add(ModelFiles(n, list));
      used.addAll(list);
      for (final f in list) {
        if (!names.contains(f) && !await files.exists(dir, f)) gone.add(f);
      }
    }
    if (dir != directory) return;
    models = found;
    missing
      ..clear()
      ..addAll(gone);
    otherFiles = [
      for (final n in names)
        if (!used.contains(n) &&
            (kindOfFile(n) == FileKind.data || kindOfFile(n) == FileKind.xls))
          n,
    ];
    if (model != null && !names.contains(model)) model = null;
    unawaited(_readData(dir));
    notifyListeners();
  }

  /// files the solution of [model] depends on, that are open - with the models' included files
  Set<String> filesOf(String model) => {
    ...?models.where((m) => m.name == model).firstOrNull?.files,
  };

  final Map<String, (DateTime?, CmplData)> _closedData = {};

  /// content of a data file that is not open, for the suggestions; it is read in the background
  CmplData? dataOf(String name) => _closedData[name]?.$2;

  Future<void> _readData(String dir) async {
    for (final f in models.expand((m) => m.files).toSet()) {
      if (kindOfFile(f) != FileKind.data ||
          documents.containsKey(f) ||
          missing.contains(f))
        continue;
      try {
        final time = await files.modified(dir, f);
        if (_closedData.containsKey(f) && _closedData[f]!.$1 == time) continue;
        final d = CmplData.parse((await files.read(dir, f)).text);
        if (dir != directory) return;
        _closedData[f] = (time, d);
      } catch (_) {
        _closedData.remove(f);
      }
    }
  }

  Future<Document> open(String name) async {
    final dir = directory!;
    var d = documents[name];
    if (d == null) {
      final file = await files.read(dir, name);
      final time = await files.modified(dir, name);
      d = documents[name] ?? Document(name, file, time);
      if (!documents.containsKey(name)) {
        documents[name] = d;
        if (solvedModel != null)
          _solvedTexts.putIfAbsent(name, () => file.text);
        d.addListener(() => _documentChanged(name));
      }
    }
    current = d;
    await prefs.setString('file:$dir', name);
    if (d.kind == FileKind.model) {
      model = name;
    } else if (model == null || !filesOf(model!).contains(name)) {
      model =
          models.where((m) => m.files.contains(name)).firstOrNull?.name ??
          model;
    }
    notifyListeners();
    return d;
  }

  Timer? _timer;
  void _documentChanged(String name) {
    // files named in the model may have changed
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 600), () async {
      final dir = directory;
      if (dir == null || kindOfFile(name) != FileKind.model) return;
      try {
        await _rebuild(await files.list(dir));
      } catch (_) {
        // the folder is not available at the moment
      }
    });
    notifyListeners();
  }

  Future<void> save(Document d) async {
    final text = d.text;
    await files.write(directory!, d.name, d.bytesFor(text));
    d.saved(text, await files.modified(directory!, d.name));
  }

  Future<void> saveAll() async {
    for (final d in unsaved) {
      await save(d);
    }
  }

  /// new file with [text], an existing one is not replaced
  Future<void> createFile(String name, String text) async {
    if (await files.exists(directory!, name)) {
      throw BackendException('fileExists', {'name': name});
    }
    await files.write(directory!, name, FileText(text).encode(text));
    await _rebuild(await files.list(directory!));
    await open(name);
  }

  //*********** computation ************

  SolveRun? _run;
  RunStatus status = RunStatus.none;
  String? solvedModel;
  CmplSolutions? solutions;
  int solutionIndex = 0;
  List<CmplMessage> messages = const [];

  String? failure; // key of a text: cmpl not found, crashed ...
  Map<String, Object> failureArgs = const {};
  Duration duration = Duration.zero;
  ResultTab tab = ResultTab.solution;
  final output = OutputLog();
  Map<String, String> _solvedTexts = {}; // open files as they were computed

  bool get running => status == RunStatus.running;

  void _clearResults() {
    status = RunStatus.none;
    solutions = null;
    solutionIndex = 0;
    messages = const [];
    failure = null;
    solvedModel = null;
    output.clear();
  }

  void showTab(ResultTab t) {
    tab = t;
    notifyListeners();
  }

  void showSolution(int i) {
    solutionIndex = i;
    notifyListeners();
  }

  Future<void> solve({bool checkOnly = false}) async {
    final name = model, dir = directory;
    if (running || name == null || dir == null) return;
    _clearResults();
    solvedModel = name;
    if (filesOf(name).any((f) => kindOfFile(f) == FileKind.xls)) {
      status = RunStatus.failed;
      failure = 'run.xls';
      tab = ResultTab.messages;
      notifyListeners();
      return;
    }
    status = RunStatus.running;
    tab = ResultTab.output;
    notifyListeners();
    final watch = Stopwatch()..start();
    try {
      final text = documents[name]?.text ?? (await files.read(dir, name)).text;
      _solvedTexts = {for (final d in documents.values) d.name: d.text};
      _cancelRequested = false;
      final run = await backend.solve(
        SolveRequest(
          directory: dir,
          modelName: name,
          modelText: text,
          unsaved: {
            for (final d in unsaved)
              if (d.name != name) d.name: d.text,
          },
          solver: solver,
          checkOnly: checkOnly,
        ),
      );
      _run = run;
      if (_cancelRequested) unawaited(run.cancel());
      run.output.listen(output.add);
      final r = await run.result;
      messages = r.messages?.messages ?? const [];
      solutions = r.solutions;
      if (r.cancelled) {
        status = RunStatus.cancelled;
      } else if (r.broken && _infeasible) {
        status = RunStatus.noSolution;
      } else if (r.broken) {
        status = RunStatus.failed;
        // a crash leaves no output, a fatal error of cmpl does
        failure = errorLine == null ? 'run.broken' : 'run.fatal';
        failureArgs = {'code': r.exitCode};
      } else if (r.messages!.status == 'error' ||
          messages.any((m) => m.isError)) {
        status = RunStatus.failed;
      } else if (checkOnly) {
        status = RunStatus.checked;
      } else if (solutions == null) {
        status = RunStatus.done; // a program without an objective
      } else {
        status = solutions!.solutions.isEmpty
            ? RunStatus.noSolution
            : RunStatus.solved;
      }
    } catch (e) {
      status = RunStatus.failed;
      failure = e is BackendException ? e.key : 'run.error';
      failureArgs = e is BackendException ? e.args : {'reason': '$e'};
    }
    _run = null;
    duration = watch.elapsed;
    tab = switch (status) {
      RunStatus.solved => ResultTab.solution,
      RunStatus.failed ||
      RunStatus.noSolution ||
      RunStatus.checked => ResultTab.messages,
      _ => ResultTab.output,
    };
    notifyListeners();
    final first = messages.where((m) => m.isError && m.line > 0).firstOrNull;
    if (first != null && dir == directory) await goTo(first);
  }

  /// error cmpl only wrote to its output, without messages
  String? get errorLine =>
      output.lines.where((l) => l.contains('error (module')).firstOrNull;

  /// cmpl 2.1.0 ends with an error instead of an empty solution when HiGHS finds an integer problem infeasible
  bool get _infeasible =>
      (errorLine?.contains('solverHighs') ?? false) &&
      errorLine!.contains('obValue') &&
      output.lines.any(
        (l) => RegExp(r'^\s*Status\s+(Primal i|I)nfeasible').hasMatch(l),
      );

  bool _cancelRequested = false;
  bool get cancelling => running && _cancelRequested;

  Future<void> cancel() async {
    if (!running) return;
    _cancelRequested = true;
    notifyListeners();
    await _run?.cancel();
  }

  bool isOutdated() {
    final name = solvedModel;
    if (name == null || running || status == RunStatus.none) return false;
    final used = {name, ...filesOf(name)};
    return documents.values.any(
      (d) =>
          used.contains(d.name) && (_solvedTexts[d.name] ?? d.text) != d.text,
    );
  }

  /// opens the place of a message
  Future<void> goTo(CmplMessage m) async {
    try {
      final d = await open(m.file);
      d.table = false;
      d.goToLater(m.line, m.column);
    } catch (_) {
      // a file outside of the project, e.g. of the library of cmpl
    }
  }

  /// message at a line of a file, from 1; only as long as the text is the one checked
  List<CmplMessage> messagesFor(Document d) => _solvedTexts[d.name] == d.text
      ? messages.where((m) => m.file == d.name && m.line > 0).toList()
      : const [];

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

/// Output of cmpl and the solver, in portions for the display.
class OutputLog extends ChangeNotifier {
  final List<String> lines = [];
  Timer? _timer;

  String get text => lines.join('\n');

  void add(String s) {
    lines.addAll(s.split('\n')..removeLast());
    if (lines.length > 60000) lines.removeRange(0, 10000);
    _timer ??= Timer(const Duration(milliseconds: 80), () {
      _timer = null;
      notifyListeners();
    });
  }

  void clear() {
    lines.clear();
    notifyListeners();
  }
}
