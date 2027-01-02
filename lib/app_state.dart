/// State of the app: project folder with its files, open documents, computation and results.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'backend/archive.dart';
import 'backend/backend.dart';
import 'backend/backend_remote.dart';
import 'backend/browser.dart';
import 'backend/bundle.dart';
import 'backend/disk.dart';
import 'backend/files.dart';
import 'backend/versions.dart';
export 'backend/versions.dart' show appVersion;

import 'document.dart';
import 'i18n/strings.dart';
import 'model/cmpl_data.dart';
import 'model/cmpl_model.dart';
import 'model/cmpl_result.dart';
import 'xls/formula.dart';
import 'xls/workbook.dart';
import 'xls/xlsdata.dart';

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
  final List<String> more; // named in its included files
  const ModelFiles(this.name, this.files, [this.more = const []]);

  /// as in the list on the left
  List<String> get shown => [...files, ...more];
}

/// A file in the question before deleting. [usedBy]: files that name it and stay.
typedef DeleteItem = ({String name, List<String> usedBy, bool chosen});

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

  /// whether the list of files is shown
  bool get sidebar => prefs.getBool('showSidebar') ?? true;
  void toggleSidebar() {
    prefs.setBool('showSidebar', !sidebar);
    notifyListeners();
  }

  /// whether solution, messages and output take the place of the model; opening a file ends it
  bool fullResults = false;
  void toggleResults() {
    fullResults = !fullResults;
    fullDocument = false;
    notifyListeners();
  }

  /// whether the model or its data take the place of the results, too; solving ends it
  bool fullDocument = false;
  void toggleDocument() {
    fullDocument = !fullDocument;
    fullResults = false;
    notifyListeners();
  }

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

  /// The list has only files that belong to a model: named in it, and their Excel files.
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

  /// CMPL server; the app in the browser uses the one it comes from
  String get serverUrl => pageServer ?? prefs.getString('server.url') ?? '';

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
    final set = prefs.getString('server.url') ?? '';
    final url = set.isEmpty ? serverUrl : set;
    if (old.isNotEmpty && url.isNotEmpty && apiKeyOf(url).isEmpty) {
      await prefs.setString(_keyName(url), old);
    }
    await prefs.remove('server.apiKey');
  }

  Future<void> setServer(String url, String apiKey, {bool? use}) async {
    if (pageServer == null) await prefs.setString('server.url', url);
    if (serverUrl.isNotEmpty) {
      await (apiKey.isEmpty
          ? prefs.remove(_keyName(serverUrl))
          : prefs.setString(_keyName(serverUrl), apiKey));
    }
    if (use != null) await prefs.setBool('server.use', use);
    await connect();
  }

  RemoteBackend _remote() => RemoteBackend(serverUrl, apiKey, files);

  /// solvers of this computer, null in the browser
  SolverSettings? get solverSettings => _local?.solverSettings;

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
    String? file,
    bool single = false,
  }) async {
    final dir = await store!.create(name, list);
    await disk?.link(dir, _places(list, from), folder);
    await openProject(dir, file: file, single: single);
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
    if (dir == null) return;
    if (disk == null) {
      if (_bundles[dir] case final b?) {
        final now = await _times(dir);
        if (dir != directory) return;
        pending = {
          for (final e in now.entries)
            if (b.times[e.key] != e.value) e.key,
          // deleted here, but still in the bundle
          for (final n in b.times.keys)
            if (!now.containsKey(n)) n,
        };
        notifyListeners();
      }
      return;
    }
    final list = await disk!.pending(dir), folder = await disk!.folderOf(dir);
    if (dir != directory) return;
    pending = list;
    diskFolder = folder;
    notifyListeners();
  }

  //*********** bundle ************

  /// Name of the file the project is kept in with all its files, null: they are files of a folder. The app works with
  /// a copy: on the desktop in a temporary folder, in the browser as a project like the others.
  String? bundle;

  /// the open one on the desktop by its temporary folder
  final Map<
    String,
    ({
      String path,
      DateTime? time,
      Map<String, DateTime?> times,
      Set<String> names,
    })
  >
  _bundles = {};
  String? get bundlePath => _bundles[directory]?.path;

  /// whether the bundle or the model [path] is open
  bool shows(String path) =>
      directory != null &&
      (bundlePath == null
          ? models.any((m) => p.equals(p.join(directory!, m.name), path))
          : p.equals(bundlePath!, path));

  Future<Map<String, DateTime?>> _times(String dir) async => {
    for (final n in {...await files.list(dir), ...documents.keys})
      if (kindOfFile(n) != FileKind.other) n: await files.modified(dir, n),
  };

  static Map<String, Uint8List> readBundle(String name, Uint8List bytes) {
    Map<String, Uint8List> list;
    try {
      list = unzip(bytes);
    } on BackendException {
      rethrow;
    } catch (_) {
      list = const {};
    }
    if (!list.keys.any((n) => kindOfFile(n) == FileKind.model)) {
      throw BackendException('bundle.bad', {'name': name});
    }
    return list;
  }

  /// the model of a bundle that is shown alone, null: there are several
  static String? modelOf(Iterable<String> names) {
    final list = names.where(
      (n) => kindOfFile(n) == FileKind.model && !n.contains('/'),
    );
    return list.length == 1 ? list.single : null;
  }

  /// opens a bundle on the disk, on the desktop
  Future<void> openBundle(String path) async {
    final list = readBundle(
      p.basename(path),
      await files.readBytes(p.dirname(path), p.basename(path)),
    );
    final dir = await files.newPlace(p.basename(path));
    for (final e in list.entries) {
      await files.write(dir, e.key, e.value);
    }
    _bundles[dir] = (
      path: path,
      time: await files.modified(p.dirname(path), p.basename(path)),
      times: const {},
      names: list.keys.toSet(),
    );
    final model = modelOf(list.keys);
    await openProject(dir, file: model, single: model != null);
    await _bundleSaved(dir);
  }

  Future<void> _bundleSaved(String dir) async {
    final b = _bundles[dir]!;
    _bundles[dir] = (
      path: b.path,
      time: await files.modified(p.dirname(b.path), p.basename(b.path)),
      times: await _times(dir),
      names: b.names,
    );
    await updateDisk();
  }

  /// the files as saved in the copy, without those a solver has left there
  Future<Uint8List> bundleBytes() async {
    final dir = directory!, names = _bundles[dir]?.names;
    final all = await files.all(dir);
    all.removeWhere(
      (n, _) =>
          names != null &&
          kindOfFile(n) == FileKind.other &&
          !names.contains(n) &&
          !isListed(n),
    );
    return zip(all);
  }

  /// Writes the bundle on the desktop; false: another program has changed it, and it was left as it is.
  Future<bool> writeBundle({bool force = false}) async {
    final dir = directory!, b = _bundles[dir]!;
    final folder = p.dirname(b.path), name = p.basename(b.path);
    final time = await files.modified(folder, name);
    if (!force && time != null && time != b.time) return false;
    await files.write(folder, name, await bundleBytes());
    await _bundleSaved(dir);
    return true;
  }

  /// All files of the project or of the model [model] as on the screen.
  Future<Map<String, Uint8List>> contents(String? model) async => {
    if (bundle != null)
      for (final n in unzip(await bundleBytes()).keys) n: await contentOf(n)
    else if (model != null) ...{
      model: await contentOf(model),
      for (final f in await companions(model, model))
        f.name: await contentOf(f.name),
    },
  };

  /// files from the disk for the project [dir]; those with the name of an existing one replace it
  Future<void> putFiles(
    String dir,
    Map<String, List<int>> list,
    Map<String, FolderFile> from,
  ) async {
    for (final e in list.entries) {
      await files.write(dir, e.key, e.value);
    }
    await disk?.link(dir, _places(list, from));
  }

  /// the same for the open project
  Future<void> addFiles(
    Map<String, List<int>> list, {
    Map<String, FolderFile> from = const {},
  }) async {
    final dir = directory!;
    await putFiles(dir, list, from);
    await updateDisk();
    for (final name in list.keys) {
      if (documents.containsKey(name) || workbooks.containsKey(name)) {
        await reload(name);
      }
    }
    await _rebuild(await files.list(dir));
  }

  /// The files of the project in the browser, open ones as on the screen. Of a model shown alone only its files.
  Future<Map<String, Uint8List>> projectFiles() async => {
    ...await files.all(directory!),
    for (final d in documents.values)
      d.name: Uint8List.fromList(d.bytesFor(d.text)),
  }..removeWhere((n, _) => only != null && !isListed(n));

  /// files opened last, the current one first
  List<RecentFile> get recentFiles => [
    for (final e in prefs.getStringList('recentFiles') ?? const <String>[])
      if (jsonDecode(e) case [final String d, final String n])
        (directory: d, name: n),
  ];

  Future<void> _remember(String dir, String name) async {
    if (untitled) return;
    if (_bundles[dir] case final b?) {
      dir = p.dirname(b.path);
      name = p.basename(b.path);
    }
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

  /// what was open last: a folder, or a model shown alone
  Future<String?> lastOpened() async {
    final path = prefs.getString('last') ?? recent.firstOrNull;
    if (path == null) return null;
    if (kindOfFile(path) == FileKind.model || disk == null && isBundle(path)) {
      return await files.exists(p.dirname(path), p.basename(path))
          ? path
          : null;
    }
    return await projectExists(path) ? path : null;
  }

  Future<void> _setLast() async {
    if (untitled && store == null) return; // its folder is only temporary
    await prefs.setString(
      'last',
      bundlePath ?? (only == null ? directory! : p.join(directory!, only)),
    );
  }

  Future<void> clearRecent() async {
    await prefs.remove('recentFiles');
    // the open project stays: it is opened again at the next start
    await prefs.setStringList('recent', [if (bundlePath == null) ?directory]);
    notifyListeners();
  }

  Future<void> setLanguage(String language) async {
    strings = await Strings.load(language);
    await prefs.setString('language', language);
    for (final b in workbooks.values) {
      b.workbook.language = FormulaLanguage.of(language);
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

  /// model shown alone with its files, null: all models of the folder
  String? only;

  /// The model is new and was never saved. Until then it is in a folder of the app.
  bool untitled = false;

  /// what was shown before the new model
  ({String directory, bool whole})? _before;
  String? get placeForNew => _before?.directory;

  /// whether [dir] was shown with all its models before the new one
  bool wasWhole(String dir) =>
      _before != null && _before!.whole && p.equals(_before!.directory, dir);

  final Set<String> _newPlaces = {};
  // the browser may load the page again
  bool _isNew(String dir) =>
      _newPlaces.contains(dir) ||
      store != null &&
          (prefs.getStringList('untitled') ?? const []).contains(dir);

  Future<void> newModel(String text) async {
    final before = untitled || directory == null
        ? _before
        : bundlePath != null
        ? (directory: p.dirname(bundlePath!), whole: false)
        : (directory: directory!, whole: only == null);
    final name = strings('file.untitled');
    final dir = await files.newPlace(name);
    await files.write(dir, '$name.cmpl', utf8.encode(text));
    _newPlaces.add(dir);
    await prefs.setStringList('untitled', [
      ...?prefs.getStringList('untitled'),
      if (store != null) dir,
    ]);
    await openProject(dir, file: '$name.cmpl', single: true);
    _before = before;
  }

  /// whether the new model has files that would be lost
  Future<bool> hasNewFiles() async =>
      untitled &&
      (await files.list(
            directory!,
          )).where((n) => kindOfFile(n) != FileKind.other).length >
          1;

  /// removes the folder of a model that was never saved
  Future<void> removeNew(String dir) async {
    if (_bundles.remove(dir) == null && !_isNew(dir)) return;
    _newPlaces.remove(dir);
    await prefs.setStringList('untitled', [
      ...?prefs.getStringList('untitled')?.where((d) => d != dir),
    ]);
    await files.removePlace(dir);
  }

  List<ModelFiles> models = const [];
  final Set<String> missing = {}; // files named in a model that do not exist
  final Map<String, Document> documents = {}; // open files
  final Map<String, WorkbookFile> workbooks = {}; // open Excel files
  final Map<String, String> bookOf = {}; // XlsData file -> its Excel file
  Document? current;
  WorkbookFile? currentBook; // an Excel file shown without its XlsData file
  String? model; // model to be solved

  String get projectName => directory == null
      ? ''
      : bundle != null
      ? bundle!
      : untitled
      ? strings('file.untitled')
      : p.basename(directory!);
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
    _closedModels.clear();
    _clearResults();
  }

  /// Opens the folder. [single]: shows only the model [file], or the one [file] belongs to.
  Future<void> openProject(
    String dir, {
    String? file,
    bool single = false,
  }) async {
    await cancel();
    await disk?.pull(dir);
    final names = await files.list(dir); // fails before anything is closed
    _close();
    expanded.clear();
    final left = (untitled || bundlePath != null) && directory != dir
        ? directory
        : null;
    directory = dir;
    final path = bundlePath;
    bundle = path == null ? await disk?.bundleOf(dir) : p.basename(path);
    untitled = _isNew(dir);
    only = single && file != null && kindOfFile(file) == FileKind.model
        ? file
        : null;
    pending = const {};
    diskFolder = null;
    await updateDisk();
    await _rebuild(names);
    if (single && only == null && file != null) {
      only = models
          .where((m) => m.shown.any((f) => f == file || bookOf[f] == file))
          .firstOrNull
          ?.name;
      if (only != null) await _rebuild(names);
    }
    if (left != null) await removeNew(left);
    await _loadProjects();
    if (only == null && bundlePath == null) {
      await prefs.setStringList(
        'recent',
        [dir, ...recent.where((d) => d != dir)].take(10).toList(),
      );
    }
    await _setLast();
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
      return Workbook(bytes)..language = FormulaLanguage.of(strings.language);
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

  /// Excel files of the folder
  List<String> excelFiles = const [];

  Future<void> _rebuild(List<String> names) async {
    final dir = directory!;
    names.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final found = <ModelFiles>[];
    final used = <String>{};
    final gone = <String>{};
    if (!names.contains(only)) only = null;
    for (final n in [
      if (only != null)
        only!
      else
        ...names.where((n) => kindOfFile(n) == FileKind.model),
    ]) {
      List<String> list;
      try {
        list = filesOfModel(
          n,
          documents[n]?.text ?? (await files.read(dir, n)).text,
        );
      } catch (_) {
        list = const []; // not readable: shown without its files
      }
      // in a folder the included files are in the list themselves
      final more = only == null
          ? const <String>[]
          : await _ofIncluded(dir, n, list);
      found.add(ModelFiles(n, list, more));
      used.addAll([...list, ...more]);
      for (final f in [...list, ...more]) {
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
    models = found;
    missing
      ..clear()
      ..addAll(gone);
    if (model != null && !names.contains(model)) model = null;
    unawaited(_readData(dir));
    notifyListeners();
  }

  /// files named in the files [list] of [model] includes, and so on
  Future<List<String>> _ofIncluded(
    String dir,
    String model,
    List<String> list,
  ) async {
    final result = <String>[], seen = {model};
    final todo = [...list];
    while (todo.isNotEmpty) {
      final f = todo.removeAt(0);
      if (kindOfFile(f) != FileKind.model || !seen.add(f)) continue;
      try {
        final text = documents[f]?.text ?? (await files.read(dir, f)).text;
        for (final g in filesOfModel(p.basename(f), text)) {
          // names in an included file belong to its own folder
          final folder = p.dirname(f);
          final n = folder == '.' || p.isAbsolute(g)
              ? g
              : p.normalize(p.join(folder, g)).replaceAll(r'\', '/');
          if (n == model || list.contains(n) || result.contains(n)) continue;
          result.add(n);
          todo.add(n);
        }
      } catch (_) {
        // reported by cmpl
      }
    }
    return result;
  }

  /// The files that belong to [model] and their names beside a copy of it with the name [as]: a file that has its name
  /// from the model gets the new one.
  Future<List<({String name, String to})>> companions(
    String model,
    String as,
  ) async {
    final dir = directory!;
    final m = models.where((m) => m.name == model).firstOrNull;
    if (m == null) return const [];
    final text = documents[model]?.text ?? (await files.read(dir, model)).text;
    final used = [...m.files, ...await _ofIncluded(dir, model, m.files)];
    final books = {for (final f in used) ?bookOf[f]};
    final result = <({String name, String to})>[];
    for (final f in {...used, ...books}) {
      // what is outside of the folder stays where it is
      if (f == model || p.isAbsolute(f) || p.normalize(f).startsWith('..')) {
        continue;
      }
      if (!await files.exists(dir, f)) continue;
      // the files of a new model have its name only until it is saved
      final follows = !untitled
          ? namedByModel(model, text, f)
          : _baseName(f) == _baseName(model);
      result.add((
        name: f,
        to: follows ? '${p.withoutExtension(as)}${p.extension(f)}' : f,
      ));
    }
    return result;
  }

  /// The file [name] of [model] as on the screen for a copy beside [files]. Those of a new model are named after it, that
  /// changes with it - in the model and, for the Excel file, in the XlsData file.
  Future<Uint8List> contentBeside(
    String name,
    String model,
    Iterable<({String name, String to})> files,
  ) async {
    if (name == model) return _modelBeside(model, files);
    final bytes = await contentOf(name);
    final book = bookOf[name];
    final to = files.where((f) => f.name == book).firstOrNull?.to;
    if (!untitled || to == null || to == book) return bytes;
    final file = FileText.decode(bytes);
    return Uint8List.fromList(file.encode(renameWorkbook(file.text, to)));
  }

  Future<Uint8List> _modelBeside(
    String model,
    Iterable<({String name, String to})> files,
  ) async {
    final bytes = await contentOf(model);
    if (!untitled) return bytes;
    final file = FileText.decode(bytes);
    var text = file.text;
    for (final f in files) {
      if (f.to != f.name && !namedByModel(model, text, f.name)) {
        text = renameFile(model, text, f.name, f.to);
      }
    }
    return Uint8List.fromList(file.encode(text));
  }

  /// the file as it is on the screen
  Future<Uint8List> contentOf(String name) async {
    if (documents[name] case final d?) {
      return Uint8List.fromList(d.bytesFor(d.text));
    }
    if (workbooks[name] case final b? when b.dirty) {
      return b.workbook.save(await lib);
    }
    return files.readBytes(directory!, name);
  }

  /// The copy [name] takes the place of [old] in the window, whose changes are only in the copy.
  Future<void> continueAs(String old, String name) async {
    await reload(old);
    if (only == old) only = name;
    if (expanded.contains(old)) expanded.add(name);
    await _rebuild(await files.list(directory!));
    if (documents.containsKey(name) || workbooks.containsKey(name)) {
      await reload(name);
    }
    await _setLast();
    await open(name);
  }

  /// Files [model] needs that are not in its folder, or not at all, with those of its included and XlsData files.
  Future<List<String>> lacking(String model, {bool outside = false}) async {
    final dir = directory!;
    final direct = filesOfModel(model, (await _textOf(model)));
    final all = [...direct, ...await _ofIncluded(dir, model, direct)];
    final names = await files.list(dir);
    final result = <String>{};
    Future<bool> bad(String f) async => outside
        ? isOutside(f)
        : !names.contains(f) && !await files.exists(dir, f);
    for (final f in all) {
      if (await bad(f)) result.add(f);
      if (kindOfFile(f) != FileKind.xls || !await files.exists(dir, f)) {
        continue;
      }
      final w = workbookOf(await _textOf(f));
      if (w == null || w.isEmpty) continue;
      final book = _bookName(w, names);
      if (await bad(book)) result.add(book);
    }
    return result.toList();
  }

  Future<String> _textOf(String name) async =>
      documents[name]?.text ?? (await files.read(directory!, name)).text;

  /// What brings the files of [model] into its folder: new files with their contents, and the texts of files of the
  /// folder that name them.
  Future<({Map<String, Uint8List> files, Map<String, String> texts})> bringIn(
    String model,
  ) async {
    final dir = directory!;
    final copies = <String, Uint8List>{}, texts = <String, String>{};
    final places = <String, String>{}; // old place -> name in the folder
    final done = <String>{};
    String inFolder(String from) => places[from] ??= () {
      final base = p.posix.basename(from.replaceAll(r'\', '/'));
      var name = base;
      for (var i = 2; places.containsValue(name); i++) {
        name = '${p.withoutExtension(base)}$i${p.extension(base)}';
      }
      return name;
    }();

    /// [from] with the names of the files in the folder
    Future<String> visit(String from, String text) async {
      if (!done.add(from)) return text;
      final outside = isOutside(from);
      final folder = p.dirname(from);
      var result = text;
      Future<void> one(String written, String place, bool book) async {
        // a file beside one outside comes with it
        if (isOutside(place)) {
          final to = inFolder(place);
          if (!copies.containsKey(to) && await files.exists(dir, place)) {
            copies[to] = await files.readBytes(dir, place);
            if (!book && kindOfFile(place) != FileKind.data) {
              final file = FileText.decode(copies[to]!);
              final now = await visit(place, file.text);
              if (now != file.text) {
                copies[to] = Uint8List.fromList(file.encode(now));
              }
            }
          }
          if (to != written) {
            result = book
                ? renameWorkbook(result, to)
                : renameFile(p.basename(from), result, written, to);
          }
        } else if (!book &&
            kindOfFile(place) != FileKind.data &&
            await files.exists(dir, place)) {
          final old = await _textOf(place), now = await visit(place, old);
          if (now != old) texts[place] = now;
        }
      }

      if (kindOfFile(from) == FileKind.xls) {
        // the Excel file is searched from the folder of the model
        final w = workbookOf(text);
        if (w != null && w.isNotEmpty) await one(w, w, true);
      } else if (kindOfFile(from) == FileKind.model) {
        for (final f in filesOfModel(p.basename(from), text)) {
          final place = folder == '.' || isOutside(f) && p.isAbsolute(f)
              ? f
              : p.normalize(p.join(folder, f)).replaceAll(r'\', '/');
          await one(f, place, false);
        }
      }
      return outside || result != text ? result : text;
    }

    final old = await _textOf(model), now = await visit(model, old);
    if (now != old) texts[model] = now;
    return (files: copies, texts: texts);
  }

  /// writes new files into the folder and changes [texts] in the editor, where they can be undone
  Future<void> putIn(
    Map<String, Uint8List> list, [
    Map<String, String> texts = const {},
  ]) async {
    final dir = directory!;
    for (final e in list.entries) {
      await files.write(dir, e.key, e.value);
      if (documents.containsKey(e.key) || workbooks.containsKey(e.key)) {
        await reload(e.key);
      } else {
        _opening.remove(e.key);
      }
    }
    final back = currentFile?.name;
    for (final e in texts.entries) {
      (await _openText(e.key)).replaceAll(e.value);
    }
    await _rebuild(await files.list(dir));
    if (texts.isNotEmpty && back != null) await open(back);
    await updateDisk();
  }

  /// sheets an Excel file needs for the XlsData files that name it
  Future<List<String>> sheetsFor(String book) async {
    final result = <String>{};
    for (final e in bookOf.entries) {
      if (e.value != book) continue;
      try {
        final x = plan(await lib, e.key, await _textOf(e.key));
        result.addAll([x.sheet, for (final r in x.ranges) r.sheet]);
      } on XlsDataException {
        // reported when the model is solved
      }
    }
    return [
      for (final n in result)
        if (n.isNotEmpty) n,
    ];
  }

  /// texts of the XlsData files of the models shown that name the Excel file [from], with [to] in its place
  Future<Map<String, String>> withBook(String from, String to) async => {
    for (final f in {for (final m in models) ...m.shown})
      if (bookOf[f] == from) f: renameWorkbook(await _textOf(f), to),
  };

  Future<void> renameInModel(String model, String from, String to) async {
    final d = await _openText(model);
    d.replaceAll(renameFile(model, d.text, from, to));
  }

  static String _baseName(String n) => p.withoutExtension(n).toLowerCase();

  /// files the solution of [model] depends on, that are open - with the models' included files
  Set<String> filesOf(String model) => {
    ...?models.where((m) => m.name == model).firstOrNull?.files,
  };

  final Map<String, (DateTime?, CmplData)> _closedData = {};

  /// texts of models that are not open and belong to another one by %include
  final Map<String, (DateTime?, String)> _closedModels = {};

  /// Names the model [name] has from other files: from its data and included files, and from the models that include it.
  Map<String, CmplName> namesFrom(String name) {
    final around = models.where(
      (m) => m.name != name && m.shown.contains(name),
    );
    final result = <String, CmplName>{};
    for (final f in {
      for (final m in [...models.where((m) => m.name == name), ...around]) ...{
        m.name,
        ...m.shown,
        for (final i in m.files)
          ...?models.where((x) => x.name == i).firstOrNull?.files,
      },
    }) {
      if (f == name) continue;
      final text = documents[f]?.text ?? _closedModels[f]?.$2;
      final list = switch (kindOfFile(f)) {
        FileKind.data => namesOfData(f, documents[f]?.data ?? dataOf(f)),
        FileKind.xls => namesOfXls(f, documents[f]?.text ?? _xlsTexts[f]),
        FileKind.model when text != null => namesOfModel(text, f),
        _ => const <CmplName>[],
      };
      for (final n in list) {
        result.putIfAbsent(n.name, () => n);
      }
    }
    return result;
  }

  /// content of a data file that is not open, for the suggestions; it is read in the background
  CmplData? dataOf(String name) => _closedData[name]?.$2;

  Future<void> _readData(String dir) async {
    var changed = false;
    for (final m in models) {
      final included = m.shown.where((f) => kindOfFile(f) == FileKind.model);
      if (included.isEmpty) continue;
      for (final f in {m.name, ...included}) {
        if (documents.containsKey(f) || missing.contains(f)) continue;
        try {
          final time = await files.modified(dir, f);
          if (_closedModels[f] case final old? when old.$1 == time) continue;
          final text = (await files.read(dir, f)).text;
          if (dir != directory) return;
          _closedModels[f] = (time, text);
          changed = true;
        } catch (_) {
          _closedModels.remove(f);
        }
      }
    }
    for (final f in models.expand((m) => m.shown).toSet()) {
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
        changed = true;
      } catch (_) {
        _closedData.remove(f);
      }
    }
    if (changed && dir == directory) notifyListeners();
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
    fullResults = false;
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
    fullResults = false;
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
      await updateDisk();
      return;
    }
    if (d is! Document) return;
    final text = d.text;
    await files.write(directory!, d.name, d.bytesFor(text));
    d.saved(text, await files.modified(directory!, d.name));
    await updateDisk();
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

  //*********** deleting ************

  /// whether the model [name] is all there is: a new one, or the only one of a bundle
  Future<bool> isWhole(String name) async =>
      kindOfFile(name) == FileKind.model &&
      (untitled ||
          bundle != null && modelOf(await files.list(directory!)) == name);

  /// The file [name] and those it needs, which may be deleted with it. Of a model those are chosen that no other file of
  /// the folder uses, but no included models: they may be used alone.
  Future<List<DeleteItem>> deletable(String name) async {
    final dir = directory!, names = await files.list(dir);
    names.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final uses = <String, Set<String>>{};
    Future<void> read(String f) async {
      if (uses.containsKey(f)) return;
      final kind = kindOfFile(f), found = uses[f] = <String>{};
      if (kind != FileKind.model && kind != FileKind.xls) return;
      List<String> list;
      try {
        final text = await _textOf(f);
        final folder = p.dirname(f);
        list = kind == FileKind.xls
            ? [?workbookOf(text)]
            : [
                for (final g in filesOfModel(p.basename(f), text))
                  folder == '.' || isOutside(g) && p.isAbsolute(g)
                      ? g
                      : p.join(folder, g),
              ];
      } catch (_) {
        return; // not readable or not there
      }
      for (final g in list) {
        if (g.isEmpty || isOutside(g)) continue;
        found.add(_bookName(p.normalize(g).replaceAll(r'\', '/'), names));
      }
      for (final g in found.toList()) {
        await read(g);
      }
    }

    // all models of the folder, also those not shown
    for (final n in {name, ...names}) {
      await read(n);
    }
    final all = [name];
    for (var i = 0; i < all.length; i++) {
      for (final f in uses[all[i]]!) {
        if (!all.contains(f)) all.add(f);
      }
    }
    final stay = {
      for (final f in uses.keys)
        if (!all.contains(f) || f != name && kindOfFile(f) == FileKind.model) f,
    };
    List<String> usedBy(String f) => [
      for (final e in uses.entries)
        if (e.key != f && stay.contains(e.key) && e.value.contains(f)) e.key,
    ];
    for (var more = true; more;) {
      final now = [
        for (final f in all)
          if (f != name && !stay.contains(f) && usedBy(f).isNotEmpty) f,
      ];
      stay.addAll(now);
      more = now.isNotEmpty;
    }
    return [
      for (final f in all)
        if (f == name || await files.exists(dir, f))
          (
            name: f,
            usedBy: usedBy(f),
            chosen:
                f == name ||
                kindOfFile(name) == FileKind.model && !stay.contains(f),
          ),
    ];
  }

  /// Deletes files of the project: on the desktop to the trash, with [forGood] and in the browser for good. In a bundle
  /// they are gone when it is saved. Returns those that cannot be moved to the trash, they stay.
  Future<List<String>> deleteFiles(
    Iterable<String> names, {
    bool forGood = false,
  }) async {
    final dir = directory!, left = <String>[], gone = <String>{};
    final copy = untitled || _bundles.containsKey(dir);
    try {
      for (final n in names) {
        await disk?.delete(dir, n);
        if (store != null || copy || forGood) {
          await files.delete(dir, n);
        } else if (!await files.toTrash(dir, n)) {
          left.add(n);
          continue;
        }
        _bundles[dir]?.times.putIfAbsent(n, () => null);
        gone.add(n);
      }
    } finally {
      if (gone.isNotEmpty) await _deleted(dir, gone);
    }
    return left;
  }

  Future<void> _deleted(String dir, Set<String> gone) async {
    if (bundle == null) {
      await _forgetRecent((f) => f.directory == dir && gone.contains(f.name));
    }
    if (dir != directory) return;
    List<String> names;
    try {
      names = await files.list(dir);
    } catch (_) {
      names = const []; // the browser has no empty projects
    }
    if (gone.contains(only) || names.isEmpty && store != null) {
      return closeProject(empty: names.isEmpty);
    }
    if (gone.contains(solvedModel)) _clearResults();
    for (final n in gone) {
      final d = documents.remove(n), b = workbooks.remove(n);
      _opening.remove(n);
      _closedData.remove(n);
      _closedModels.remove(n);
      _xlsTexts.remove(n);
      expanded.remove(n);
      if (d != null && d == current) current = null;
      if (b != null && b == currentBook) currentBook = null;
      d?.dispose();
      b?.dispose();
    }
    if (gone.contains(model)) model = null;
    notifyListeners();
    await _rebuild(names);
    await updateDisk();
    final next = model ?? models.firstOrNull?.name;
    if (currentFile == null && next != null) await open(next);
  }

  /// Deletes the new model or the whole bundle that is open; false: the bundle cannot be moved to the trash, it stays.
  Future<bool> deleteWhole({bool forGood = false}) async {
    final dir = directory!;
    if (bundlePath case final path?) {
      final folder = p.dirname(path), name = p.basename(path);
      if (forGood) {
        await files.delete(folder, name);
      } else if (!await files.toTrash(folder, name)) {
        return false;
      }
      await _forgetRecent((f) => f.directory == folder && f.name == name);
    } else if (store != null) {
      await disk?.deleteBundle(dir);
      await _forgetRecent((f) => f.directory == dir);
      if (!untitled) await files.removePlace(dir);
    }
    await closeProject(empty: store != null);
    return true;
  }

  Future<void> _forgetRecent(bool Function(RecentFile f) gone) async {
    await prefs.reload();
    await prefs.setStringList('recentFiles', [
      for (final f in recentFiles)
        if (!gone(f)) jsonEncode([f.directory, f.name]),
    ]);
  }

  /// Back to the start page. [empty]: nothing is left of the project.
  Future<void> closeProject({bool empty = false}) async {
    final dir = directory!, copy = untitled || bundlePath != null;
    _close();
    expanded.clear();
    directory = null;
    bundle = null;
    only = null;
    untitled = false;
    pending = const {};
    diskFolder = null;
    models = const [];
    missing.clear();
    excelFiles = const [];
    fullResults = fullDocument = false;
    notifyListeners();
    if (copy) await removeNew(dir);
    if (empty) {
      await disk?.forget(dir);
      await prefs.setStringList('recent', [
        ...?prefs.getStringList('recent')?.where((d) => d != dir),
      ]);
    }
    await prefs.remove('last');
    await _loadProjects();
    notifyListeners();
  }

  //*********** computation ************

  SolveRun? _run;
  bool _fromServer = false; // messages of the last run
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
    _fromServer = false;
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

  /// After an error on a server: a note if its cmpl is not the one of this app, this can be the cause. The web version
  /// has no cmpl of its own, it comes from the server.
  Future<void> _reportOtherCmpl() async {
    final b = backend, local = _local;
    if (status != RunStatus.failed || b is! RemoteBackend || local == null) {
      return;
    }
    const causes = {'run.fatal', 'run.broken', 'server.refused'};
    if (failure == null ? !_fromServer : !causes.contains(failure)) return;
    try {
      final server = await b.version(fresh: true), own = await local.version();
      if (server == null || own == null || !isOlderOrOther(server, own)) return;
      messages = [
        ...messages,
        CmplMessage(
          'warning',
          '',
          0,
          1,
          strings('server.otherCmpl', {'server': server, 'own': own}),
        ),
      ];
    } on BackendException {
      // the error itself is reported
    }
  }

  Future<void> solve({bool checkOnly = false}) async {
    final name = model, dir = directory;
    if (running || name == null || dir == null) return;
    _clearResults();
    solvedModel = name;
    status = RunStatus.running;
    tab = ResultTab.output;
    fullDocument = false;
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
      _fromServer = backend is RemoteBackend;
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
    await _reportOtherCmpl();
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
    if (xls.isEmpty) return;
    final solution = jsonEncode(solutions!.json);
    for (final x in xls) {
      try {
        final cells = checked(
          _lib!.call('xd_solution', [x.xdat, x.inputs, solution]),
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
