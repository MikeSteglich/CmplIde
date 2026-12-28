/// State of the app: project folder with its files, open documents, computation and results.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'backend/backend.dart';
import 'backend/backend_remote.dart';
import 'backend/browser.dart';
import 'backend/bundle.dart';
import 'backend/disk.dart';
import 'backend/files.dart';
import 'document.dart';
import 'i18n/strings.dart';
import 'model/cmpl_data.dart';
import 'model/cmpl_model.dart';
import 'model/cmpl_result.dart';
import 'xls/workbook.dart';
import 'xls/xlsdata.dart';

const appName = 'Cmpl Studio';
const appVersion = '1.0.0'; // as in pubspec.yaml, not that of cmpl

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
  final List<String> sameName; // further data files with the name of the model
  const ModelFiles(this.name, this.files, [this.sameName = const []]);

  /// as in the list on the left
  List<String> get shown => [...files, ...sameName];
}

/// file opened before, with its project
typedef RecentFile = ({String directory, String name});

class AppState extends ChangeNotifier {
  final SharedPreferences prefs;
  final Backend? _local; // null in the browser
  late Backend backend = onServer ? _remote() : _local!;
  final ProjectFiles files;
  Strings strings;

  /// address the app in the browser was loaded from, its standard server
  final String? pageServer;

  AppState(
    this.prefs,
    this._local,
    this.files,
    this.strings, {
    String? pageServer,
  }) : pageServer = pageServer ?? (kIsWeb ? pageOrigin : null);

  static Future<AppState> create({
    Backend? backend,
    ProjectFiles? files,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final language = prefs.getString('language') ?? systemLanguage();
    final s = AppState(
      prefs,
      backend ?? (localSupported ? createLocalBackend() : null),
      files ?? createFiles(),
      await Strings.load(language),
    );
    await s._moveKey();
    await s._loadProjects();
    final connected = s.connect();
    if (!s.onServer) await connected; // a server may be far away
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

  /// Models whose files the list on the left shows. A project just opened shows only its models.
  final Set<String> expanded = {};
  void toggleExpanded(String model) {
    if (!expanded.remove(model)) expanded.add(model);
    notifyListeners();
  }

  /// The list has only files that belong to a model: named in it or with its name, and their Excel files.
  bool isListed(String name) => models.any(
    (m) => m.name == name || m.shown.any((f) => f == name || bookOf[f] == name),
  );

  /// shows the files of the models [names] belong to
  void showInList(Iterable<String> names) {
    for (final m in models) {
      if (m.shown.any((f) => names.contains(f) || names.contains(bookOf[f]))) {
        expanded.add(m.name);
      }
    }
    notifyListeners();
  }

  /// light, dark or as the system
  ThemeMode get look =>
      ThemeMode.values.asNameMap()[prefs.getString('look')] ?? ThemeMode.system;
  void setLook(ThemeMode v) {
    prefs.setString('look', v.name);
    notifyListeners();
  }

  /// computing on a CMPL server instead of this computer
  bool get onServer => _local == null || (prefs.getBool('server.use') ?? false);

  bool get canComputeHere => _local != null;

  /// CMPL server; the app in the browser uses the one it comes from as long as no other is set
  String get serverUrl {
    final url = prefs.getString('server.url') ?? '';
    return url.isEmpty ? pageServer ?? '' : url;
  }

  /// Each server has its own key, which is never sent to another one.
  String get apiKey => apiKeyOf(serverUrl);
  String apiKeyOf(String url) => prefs.getString(_keyName(url)) ?? '';
  static String _keyName(String url) {
    final u = Uri.tryParse(url.trim());
    return 'server.apiKey:${u == null ? url : RemoteBackend.apiUrl(url)}';
  }

  /// the key of a version that knew only one server
  Future<void> _moveKey() async {
    final old = prefs.getString('server.apiKey');
    if (old == null) return;
    if (old.isNotEmpty && serverUrl.isNotEmpty && apiKey.isEmpty) {
      await prefs.setString(_keyName(serverUrl), old);
    }
    await prefs.remove('server.apiKey');
  }

  Future<void> setServer(String url, String apiKey, {bool? use}) async {
    final standard =
        pageServer != null &&
        (url.isEmpty || _keyName(url) == _keyName(pageServer!));
    await prefs.setString('server.url', standard ? '' : url);
    if (serverUrl.isNotEmpty) {
      await (apiKey.isEmpty
          ? prefs.remove(_keyName(serverUrl))
          : prefs.setString(_keyName(serverUrl), apiKey));
    }
    if (use != null) await prefs.setBool('server.use', use);
    await connect();
  }

  RemoteBackend _remote() => RemoteBackend(serverUrl, apiKey, files);

  /// takes the place of computing from the settings and asks it for its solvers
  Future<void> connect() async {
    final b = backend = onServer ? _remote() : _local!;
    List<String> list;
    try {
      list = onServer && apiKey.isEmpty ? const [] : await b.solvers();
    } on BackendException {
      list = const []; // reported with the next computation
    }
    if (b != backend) return;
    solvers = list;
    notifyListeners();
  }

  /// projects opened last
  List<String> get recent {
    final list = prefs.getStringList('recent') ?? const [];
    return [...list, ..._stored.where((d) => !list.contains(d))];
  }

  //*********** projects of the browser ************

  ProjectStore? get store =>
      files is ProjectStore ? files as ProjectStore : null;
  List<String> _stored = const [];
  Future<void> _loadProjects() async =>
      _stored = await store?.projects() ?? const [];

  Future<void> createProject(
    String name,
    Map<String, List<int>> list, {
    Map<String, FolderFile> from = const {},
    Object? folder,
  }) async {
    final dir = await store!.create(name, list);
    await disk?.link(dir, _places(list, from), folder);
    await _loadProjects();
    await openProject(dir);
  }

  static Map<String, FolderFile> _places(
    Map<String, List<int>> list,
    Map<String, FolderFile> from,
  ) => {
    for (final e in list.entries)
      e.key:
          from[e.key] ??
          FolderFile(e.key, () async => Uint8List.fromList(e.value)),
  };

  /// in the browser: the files on the disk that belong to the projects
  late final Disk? disk = kIsWeb ? createDisk(files) : null;

  /// files of the project that are newer here than on the disk
  Set<String> pending = const {};

  /// folder of the project on the disk, if there is one
  String? diskFolder;

  Future<void> updateDisk() async {
    final dir = directory;
    if (dir == null || disk == null) return;
    final list = await disk!.pending(dir), folder = await disk!.folderOf(dir);
    if (dir != directory) return;
    pending = list;
    diskFolder = folder;
    notifyListeners();
  }

  /// new files for the project; those with the name of an existing one replace it
  Future<void> addFiles(
    Map<String, List<int>> list, {
    Map<String, FolderFile> from = const {},
  }) async {
    final dir = directory!;
    for (final e in list.entries) {
      await files.write(dir, e.key, e.value);
    }
    await disk?.link(dir, _places(list, from));
    await updateDisk();
    for (final name in list.keys) {
      if (documents.containsKey(name) || workbooks.containsKey(name)) {
        await reload(name);
      }
    }
    await _rebuild(await files.list(dir));
  }

  /// all files of the project in the browser, open ones as on the screen
  Future<Map<String, Uint8List>> projectFiles() async => {
    ...await store!.all(directory!),
    for (final d in documents.values)
      d.name: Uint8List.fromList(d.bytesFor(d.text)),
  };

  Future<void> deleteFile(String name) async {
    final dir = directory!;
    final names = await files.list(dir);
    if (names.length < 2) return deleteProject();
    await store!.delete(dir, name);
    await disk?.forget(dir, name);
    await openProject(dir, keepList: true);
  }

  Future<void> deleteProject() async {
    final dir = directory!;
    await cancel();
    await store!.delete(dir);
    await disk?.forget(dir);
    await _loadProjects();
    _close();
    directory = null;
    await prefs.setStringList('recent', recent.where((d) => d != dir).toList());
    await prefs.setStringList('recentFiles', [
      for (final f in recentFiles)
        if (f.directory != dir) jsonEncode([f.directory, f.name]),
    ]);
    notifyListeners();
  }

  /// files opened last, the current one first
  List<RecentFile> get recentFiles => [
    for (final e in prefs.getStringList('recentFiles') ?? const <String>[])
      if (jsonDecode(e) case [final String d, final String n])
        (directory: d, name: n),
  ];

  Future<void> _remember(String dir, String name) async {
    await prefs.reload(); // another window may have added files
    final e = jsonEncode([dir, name]);
    final old = prefs.getStringList('recentFiles') ?? const [];
    await prefs.setStringList(
      'recentFiles',
      [e, ...old.where((x) => x != e)].take(15).toList(),
    );
    await prefs.setString('file:$dir', name);
  }

  /// false: the file is gone and no longer in the list
  Future<bool> recentExists(RecentFile f) async {
    if (await files.exists(f.directory, f.name)) return true;
    final e = jsonEncode([f.directory, f.name]);
    await prefs.setStringList('recentFiles', [
      ...?prefs.getStringList('recentFiles')?.where((x) => x != e),
    ]);
    notifyListeners();
    return false;
  }

  /// false: the folder is gone and no longer in the list
  Future<bool> projectExists(String dir) async {
    try {
      await files.list(dir);
      return true;
    } catch (_) {
      await prefs.setStringList(
        'recent',
        recent.where((d) => d != dir).toList(),
      );
      notifyListeners();
      return false;
    }
  }

  Future<void> clearRecent() async {
    await prefs.remove('recentFiles');
    // the open project stays: it is opened again at the next start
    await prefs.setStringList('recent', [?directory]);
    notifyListeners();
  }

  Future<void> setLanguage(String language) async {
    strings = await Strings.load(language);
    await prefs.setString('language', language);
    for (final b in workbooks.values) {
      b.workbook.german = language == 'de';
    }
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
  final Set<String> missing = {}; // files named in a model that do not exist
  final Map<String, Document> documents = {}; // open files
  final Map<String, WorkbookFile> workbooks = {}; // open Excel files
  final Map<String, String> bookOf = {}; // XlsData file -> its Excel file
  Document? current;
  WorkbookFile? currentBook; // an Excel file shown without its XlsData file
  String? model; // model to be solved

  String get projectName => directory == null ? '' : p.basename(directory!);
  OpenFile? get currentFile => currentBook ?? current;
  List<OpenFile> get unsaved =>
      [...documents.values, ...workbooks.values].where((d) => d.dirty).toList();
  bool isDirty(String name) =>
      (documents[name]?.dirty ?? workbooks[name]?.dirty ?? false) ||
      pending.contains(name);

  void _close() {
    _timer?.cancel();
    for (final d in [...documents.values, ...workbooks.values]) {
      d.dispose();
    }
    documents.clear();
    workbooks.clear();
    _opening.clear();
    bookOf.clear();
    current = null;
    currentBook = null;
    model = null;
    _closedData.clear();
    _clearResults();
  }

  /// Opens the folder. [keepList]: the list on the left stays as it is.
  Future<void> openProject(
    String dir, {
    String? file,
    bool keepList = false,
  }) async {
    await cancel();
    await disk?.pull(dir);
    final names = await files.list(dir); // fails before anything is closed
    _close();
    if (!keepList) expanded.clear();
    directory = dir;
    pending = const {};
    diskFolder = null;
    await updateDisk();
    await _rebuild(names);
    await prefs.setStringList(
      'recent',
      [dir, ...recent.where((d) => d != dir)].take(10).toList(),
    );
    final last = prefs.getString('file:$dir');
    final first =
        file ??
        (last != null && names.contains(last) && isListed(last)
            ? last
            : null) ??
        models.firstOrNull?.name;
    if (first != null) await open(first);
    model ??= models.firstOrNull?.name;
    notifyListeners();
  }

  /// reads the folder again: new files, changes by other programs
  Future<List<String>> refresh() async {
    final dir = directory;
    if (dir == null) return const [];
    await disk?.pull(dir);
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
    for (final b in workbooks.values.toList()) {
      final time = await files.modified(dir, b.name);
      if (time == null || time == b.modified) continue;
      if (b.dirty) {
        b.modified = time;
        conflicts.add(b.name);
      } else {
        await reload(b.name);
      }
    }
    if (dir != directory) return const [];
    await _rebuild(await files.list(dir));
    return conflicts;
  }

  Future<void> reload(String name) async {
    final dir = directory!;
    if (workbooks[name] case final b?) {
      final time = await files.modified(dir, name);
      b.reload(await _readBook(dir, name), time);
    } else {
      documents[name]?.reload(
        await files.read(dir, name),
        await files.modified(dir, name),
      );
    }
  }

  //*********** Excel files ************

  XlsDataLib? _lib;
  Future<XlsDataLib> get lib async => _lib ??= await XlsDataLib.load();

  Future<Workbook> _readBook(String dir, String name) async {
    if (!await files.exists(dir, name)) {
      throw XlsDataException('xls.noFile', {'name': name});
    }
    final bytes = await files.readBytes(dir, name);
    try {
      return Workbook(bytes)..german = strings.language == 'de';
    } catch (e) {
      throw XlsDataException('xls.unreadable', {'name': name});
    }
  }

  final Map<String, Future<WorkbookFile>> _opening = {};

  Future<WorkbookFile> openBook(String name) =>
      _opening[name] ??= _openBook(name)
        ..then<void>(
          (_) {},
          onError: (_) {
            _opening.remove(name); // no result: it is the failed future
          },
        );

  Future<WorkbookFile> _openBook(String name) async {
    final dir = directory!;
    final time = await files.modified(dir, name);
    final b = WorkbookFile(name, await _readBook(dir, name), time);
    if (dir != directory) return b;
    b.addListener(notifyListeners);
    workbooks[name] = b;
    notifyListeners();
    return b;
  }

  final Map<String, (String, XlsDataPlan)> _plans = {};

  /// content of the XlsData file [name] with the text [xdat]
  XlsDataPlan plan(XlsDataLib lib, String name, String xdat) {
    final p = _plans[name];
    if (p != null && p.$1 == xdat) return p.$2;
    final now = XlsDataPlan.read(lib, xdat);
    _plans[name] = (xdat, now);
    return now;
  }

  /// Name of the Excel file as in the folder: capital letters matter on Linux, but not where most files come from.
  String _bookName(String name, List<String> names) => names.contains(name)
      ? name
      : names.where((n) => n.toLowerCase() == name.toLowerCase()).firstOrNull ??
            name;

  final Map<String, String> _xlsTexts = {}; // of files that are not open

  /// texts of the XlsData files of [model]
  Map<String, String> xlsTexts(String model) => {
    for (final f in filesOf(model))
      if (kindOfFile(f) == FileKind.xls) f: ?documents[f]?.text ?? _xlsTexts[f],
  };

  /// Excel files of the folder
  List<String> excelFiles = const [];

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
    final books = <String, String>{};
    for (final f in {
      ...used,
      ...names,
    }.where((f) => kindOfFile(f) == FileKind.xls && !gone.contains(f))) {
      try {
        final text = documents[f]?.text ?? (await files.read(dir, f)).text;
        _xlsTexts[f] = text;
        final w = workbookOf(text);
        if (w == null || w.isEmpty) continue;
        final book = _bookName(w, names);
        books[f] = book;
        if (!names.contains(book) && !await files.exists(dir, book)) {
          gone.add(book);
        }
      } catch (_) {
        // not readable: shown without its Excel file
      }
    }
    if (dir != directory) return;
    excelFiles = names.where((n) => kindOfFile(n) == FileKind.excel).toList();
    bookOf
      ..clear()
      ..addAll(books);
    final listed = {
      for (final m in found) ...[
        m.name,
        for (final f in m.files) ...[f, ?books[f]],
      ],
    }.map((n) => n.toLowerCase()).toSet();
    models = [
      for (final m in found)
        ModelFiles(m.name, m.files, [
          for (final n in names)
            if (!listed.contains(n.toLowerCase()) &&
                const {
                  FileKind.data,
                  FileKind.xls,
                  FileKind.excel,
                }.contains(kindOfFile(n)) &&
                _baseName(n) == _baseName(m.name))
              n,
        ]),
    ];
    missing
      ..clear()
      ..addAll(gone);
    if (model != null && !names.contains(model)) model = null;
    unawaited(_readData(dir));
    notifyListeners();
  }

  static String _baseName(String n) => p.withoutExtension(n).toLowerCase();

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

  Future<void> open(String name) async {
    if (kindOfFile(name) != FileKind.excel) {
      await _openText(name);
      return;
    }
    final dir = directory!;
    final b = await openBook(name);
    if (dir != directory) return;
    currentBook = b;
    await _remember(dir, name);
    notifyListeners();
  }

  Future<Document> _openText(String name) async {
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
    currentBook = null;
    await _remember(dir, name);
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
      if (dir == null || kindOfFile(name) == FileKind.data) return;
      try {
        await _rebuild(await files.list(dir));
      } catch (_) {
        // the folder is not available at the moment
      }
    });
    notifyListeners();
  }

  /// file Excel keeps beside an open one
  static String _mark(String name) =>
      p.join(p.dirname(name), '~\$${p.basename(name)}');
  Future<bool> _exists(String name) async =>
      await disk?.exists(directory!, p.normalize(name)) ??
      await files.exists(directory!, name);

  /// Files with changes that Excel has open at the moment, as far as it can be seen.
  Future<List<String>> openInExcel(List<OpenFile> list) async => [
    for (final d in list)
      if (d is WorkbookFile && await _exists(_mark(d.name))) d.name,
  ];

  Future<void> save(OpenFile d) async {
    if (d is WorkbookFile) {
      if (!d.dirty) return;
      final data = d.workbook.save(await lib);
      await files.write(directory!, d.name, data);
      d.saved(data, await files.modified(directory!, d.name));
      return;
    }
    if (d is! Document) return;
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
    showInList([name]);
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
    _solvedInputs = {};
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
    status = RunStatus.running;
    tab = ResultTab.output;
    notifyListeners();
    final watch = Stopwatch()..start();
    try {
      var text = documents[name]?.text ?? (await files.read(dir, name)).text;
      _solvedTexts = {for (final d in documents.values) d.name: d.text};
      _cancelRequested = false;
      final xls = await _xlsData(dir, name);
      _solvedInputs = {for (final x in xls) x.file: x.inputs};
      if (xls.isNotEmpty) text = xlsDataAsData(name, text);
      final run = await backend.solve(
        SolveRequest(
          directory: dir,
          modelName: name,
          modelText: text,
          unsaved: {
            for (final d in documents.values)
              if (d.dirty && d.name != name) d.name: d.text,
            for (final x in xls) x.file: x.data,
          },
          solver: solver,
          checkOnly: checkOnly,
        ),
      );
      _run = run;
      if (_cancelRequested) unawaited(run.cancel());
      run.output.listen(output.add);
      final r = await run.result;
      messages = [
        for (final m in r.messages?.messages ?? const <CmplMessage>[])
          _placeInXls(m, xls),
      ];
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
        if (status == RunStatus.solved) _enterSolution(xls);
      }
    } on _XlsFailure catch (e) {
      status = RunStatus.failed;
      messages = [e.message];
    } catch (e) {
      status = RunStatus.failed;
      failure = e is BackendException ? e.key : 'run.error';
      failureArgs = e is BackendException ? e.args : {'reason': '$e'};
    }
    _run = null;
    duration = watch.elapsed;
    tab = switch (status) {
      RunStatus.solved =>
        messages.any((m) => m.isError)
            ? ResultTab.messages
            : ResultTab.solution,
      RunStatus.failed ||
      RunStatus.noSolution ||
      RunStatus.checked => ResultTab.messages,
      _ => ResultTab.output,
    };
    notifyListeners();
    final first = messages.where((m) => m.isError && m.line > 0).firstOrNull;
    if (first != null && dir == directory) await goTo(first);
  }

  //*********** XlsData in the computation ************

  Map<String, String> _solvedInputs = {}; // XlsData file -> values used

  CmplMessage _xlsMessage(String file, Object e) => switch (e) {
    XlsDataException() => CmplMessage(
      'error',
      file,
      e.line,
      1,
      strings(e.key, e.args),
    ),
    _ => CmplMessage('error', file, 0, 1, '$e'),
  };

  Future<List<_XlsRun>> _xlsData(String dir, String model) async {
    final result = <_XlsRun>[];
    for (final f in filesOf(model)) {
      if (kindOfFile(f) != FileKind.xls) continue;
      try {
        if (!await files.exists(dir, f)) {
          throw XlsDataException('xls.noFile', {'name': f});
        }
        final xdat = documents[f]?.text ?? (await files.read(dir, f)).text;
        final l = await lib, pl = plan(l, f, xdat);
        final names = await files.list(dir);
        final book = await openBook(_bookName(pl.file, names));
        final inputs = book.workbook.inputCells(pl);
        final data = checked(l.call('xd_cmpldata', [xdat, inputs]));
        result.add(_XlsRun(f, xdat, book, inputs, data));
      } catch (e) {
        throw _XlsFailure(_xlsMessage(f, e));
      }
    }
    return result;
  }

  /// writes the solution into the open workbooks; the files are saved by the user
  void _enterSolution(List<_XlsRun> xls) {
    for (final x in xls) {
      try {
        final cells = checked(
          _lib!.call('xd_solution', [x.xdat, x.inputs, solutions!.xml]),
        );
        x.book.change((w) => w.applySolution(cells));
      } catch (e) {
        messages = [...messages, _xlsMessage(x.file, e)];
      }
    }
  }

  /// cmpl reports lines of the CmplData made from the workbook: here is the line of the element in the XlsData file
  CmplMessage _placeInXls(CmplMessage m, List<_XlsRun> xls) {
    final x = xls.where((x) => x.file == m.file).firstOrNull;
    if (x == null) return m;
    final name = x.data
        .split('\n')
        .take(m.line)
        .where((l) => l.startsWith('%'))
        .lastOrNull;
    final id = RegExp(r'^%(\w+)').firstMatch(name ?? '')?[1];
    final line = id == null
        ? -1
        : x.xdat
              .split('\n')
              .indexWhere((l) => RegExp('^\\s*%?$id\\b').hasMatch(l));
    return CmplMessage(m.type, m.file, line + 1, 1, m.description);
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
    if (_solvedInputs.entries.any((e) => _inputsNow(e.key) != e.value)) {
      return true;
    }
    return documents.values.any(
      (d) =>
          used.contains(d.name) && (_solvedTexts[d.name] ?? d.text) != d.text,
    );
  }

  final Map<String, (String, int, String?)> _inputs = {};

  /// values of the XlsData file [name] in its workbook, null if they cannot be read
  String? _inputsNow(String name) {
    final book = workbooks[bookOf[name]]?.workbook;
    final xdat = documents[name]?.text ?? _xlsTexts[name];
    if (book == null || xdat == null || _lib == null) return null;
    final old = _inputs[name];
    if (old != null && old.$1 == xdat && old.$2 == book.revision) return old.$3;
    String? now;
    try {
      now = book.inputCells(plan(_lib!, name, xdat));
    } catch (_) {
      // the message comes with the next computation
    }
    _inputs[name] = (xdat, book.revision, now);
    return now;
  }

  /// opens the place of a message
  Future<void> goTo(CmplMessage m) async {
    try {
      final d = await _openText(m.file);
      if (d.kind == FileKind.xls && m.line == 0) return;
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

/// An XlsData file in a computation.
class _XlsRun {
  final String file, xdat;
  final WorkbookFile book;
  final String inputs, data; // cells and CmplData
  _XlsRun(this.file, this.xdat, this.book, this.inputs, this.data);
}

class _XlsFailure implements Exception {
  final CmplMessage message;
  _XlsFailure(this.message);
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
