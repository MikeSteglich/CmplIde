/// Main window: project bar, files at the left, editor, results at the lower edge.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' show max;
import 'dart:ui' show AppExitResponse;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../backend/archive.dart';
import '../backend/backend.dart';
import '../backend/browser.dart';
import '../backend/bundle.dart';
import '../backend/disk.dart';
import '../backend/files.dart';
import '../backend/system.dart';
import '../document.dart';
import '../i18n/strings.dart';
import '../model/cmpl_model.dart';
import '../model/help_text.dart';
import '../xls/new_book.dart';
import '../xls/xlsdata.dart';
import 'about.dart';
import 'data_view.dart';
import 'dialogs.dart';
import 'editor_view.dart';
import 'help.dart';
import 'legal.dart';
import 'results_panel.dart';
import 'settings_dialog.dart';
import 'sheet_view.dart';
import 'sidebar.dart';
import 'splitter.dart';
import 'theme.dart';
import 'xls_view.dart';

/// Entry of the menus, used for the menu bar of macOS and the one in the window alike.
class Command {
  final String label;
  final VoidCallback? action;
  final SingleActivator? shortcut;

  /// further keys for the same, not shown in the menu
  final List<SingleActivator> more;

  /// entries of a submenu
  final List<List<Command>>? sub;

  /// for a choice: whether it is this one
  final bool? chosen;
  const Command(
    this.label,
    this.action, [
    this.shortcut,
    this.more = const [],
    this.chosen,
  ]) : sub = null;
  const Command.menu(this.label, this.sub)
    : action = null,
      shortcut = null,
      chosen = null,
      more = const [];
}

class MainScreen extends StatefulWidget {
  final AppState state;
  final SystemActions? system;
  const MainScreen({super.key, required this.state, this.system});

  @override
  State<MainScreen> createState() => MainScreenState();
}

class MainScreenState extends State<MainScreen> {
  late final AppLifecycleListener _lifecycle;
  bool _asking = false;

  AppState get state => widget.state;
  Strings get s => state.strings;

  /// keys with Cmd, also on the keyboard of an iPad
  bool get _mac => switch (defaultTargetPlatform) {
    TargetPlatform.macOS || TargetPlatform.iOS => true,
    _ => false,
  };
  bool get _systemMenu =>
      defaultTargetPlatform == TargetPlatform.macOS && !kIsWeb;

  /// has the focus when nothing in the window has it, so that the keys of the menus work
  final _window = FocusNode();

  void _toggleResults() {
    // a hidden editor must not take any keys
    if (!state.fullResults) _window.requestFocus();
    state.toggleResults();
  }

  bool get _hasDocument => state.current != null || state.currentBook != null;
  void _toggleDocument() {
    // the focus may be in the results, which are hidden now
    if (!state.fullDocument) _window.requestFocus();
    state.toggleDocument();
  }

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: _refresh,
      onExitRequested: () async =>
          await leaveApp() ? AppExitResponse.exit : AppExitResponse.cancel,
    );
    state.disk?.onDrop(_dropped);
    if (kIsWeb) _lookForManual();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _window.dispose();
    super.dispose();
  }

  //*********** actions ************

  /// runs [f] and shows errors, e.g. of the file system
  Future<void> _try(Future<void> Function() f) async {
    try {
      await f();
    } on BackendException catch (e) {
      if (mounted) showNote(context, s(e.key, e.args));
    } on XlsDataException catch (e) {
      if (mounted) showNote(context, s(e.key, e.args));
    } catch (e) {
      if (mounted)
        await ask<void>(context, s('error'), '$e', [(s('ok'), null)]);
    }
  }

  /// other programs may have changed the files
  Future<void> _refresh() async {
    if (_asking || state.directory == null) return;
    _asking = true;
    try {
      for (final name in await state.refresh()) {
        if (!mounted) return;
        final reload = await ask(context, name, s('file.changed'), [
          (s('file.reload'), true),
          (s('file.keepMine'), false),
        ]);
        if (reload == true) await state.reload(name);
      }
    } catch (_) {
      // the folder is not available at the moment
    } finally {
      _asking = false;
    }
  }

  /// Before the project is left: question about unsaved changes, end of the computation; false: stay. [except]: files
  /// whose changes are kept elsewhere.
  Future<bool> leave({Set<String> except = const {}}) async {
    List<OpenFile> unsaved() => [
      for (final d in state.unsaved)
        if (!except.contains(d.name)) d,
    ];
    final names = {
      if (await state.hasNewFiles()) state.only!,
      if (state.bundlePath != null && state.pending.isNotEmpty) state.bundle!,
      for (final d in unsaved()) d.name,
    };
    if (names.isNotEmpty) {
      if (!mounted) return false;
      final save = await ask(
        context,
        s('unsaved.title'),
        '${s('unsaved.text')}\n\n${names.join('\n')}',
        [(s('unsaved.discard'), false), (s('unsaved.save'), true)],
      );
      if (save == null) return false;
      if (save) {
        final fresh = state.untitled;
        await _save(unsaved(), const {}, true);
        if (fresh ? state.untitled : unsaved().isNotEmpty) return false;
        if (state.bundlePath != null && state.pending.isNotEmpty) return false;
      }
    }
    await state.cancel();
    return true;
  }

  Future<bool> leaveApp() async {
    if (!await leave()) return false;
    if (state.untitled || state.bundlePath != null) {
      await state.removeNew(state.directory!);
    }
    return true;
  }

  /// Says once that another program opens files with these [endings], and how the user can change it.
  Future<void> tellOthers(List<String> endings) async {
    final told = state.prefs.getStringList('toldOthers') ?? const [];
    final now = endings.where((e) => !told.contains(e)).toList();
    if (now.isEmpty || !mounted) return;
    await state.prefs.setStringList('toldOthers', [...told, ...now]);
    if (!mounted) return;
    await ask<void>(
      context,
      s('type.others'),
      s('type.othersText', {'endings': now.join(', ')}),
      [(s('ok'), null)],
    );
  }

  /// opens a folder with all its models, a model alone, or a bundle
  Future<void> openPath(String path) => _try(() async {
    if (state.store == null && isBundle(path)) {
      await state.openBundle(path);
      return;
    }
    final file = kindOfFile(path) == FileKind.model;
    await state.openProject(
      file ? p.dirname(path) : path,
      file: file ? p.basename(path) : null,
      single: file,
    );
  });

  /// "Open folder": all its models
  Future<void> _openFolder() async {
    if (state.store != null) return _openInBrowser(single: false);
    if (!await leave()) return;
    await _try(() async {
      final dir = await getDirectoryPath(confirmButtonText: s('open'));
      if (dir != null) await openPath(dir);
    });
  }

  /// "Open": one model with its files
  Future<void> _openModel() async {
    if (state.store != null) return _openFilesOrFolder();
    if (!await leave()) return;
    await _try(() async {
      final f = await openFile(
        acceptedTypeGroups: [
          const XTypeGroup(label: 'CMPL', extensions: ['cmpl', 'cmplz']),
        ],
      );
      if (f != null) await openPath(f.path);
    });
  }

  Future<void> _newModel() async {
    if (!await leave()) return;
    await _try(() async {
      await state.newModel(_emptyModel);
      await state.updateDisk();
    });
  }

  //*********** projects of the browser ************

  /// Files chosen by the user with their contents, those of a ZIP file unpacked; null: none. The browser keeps the way
  /// back to the file on the disk if it can write it, but not into a ZIP file.
  Future<(Picked, Map<String, Uint8List>)?> _pick() async {
    final chosen = await _pickFiles();
    return chosen == null ? null : _unpack(chosen);
  }

  Future<Picked?> _pickFiles() async {
    const types = ['cmpl', 'cmplz', 'cdat', 'xdat', 'xlsx', 'zip'];
    final Picked? chosen;
    if (state.disk!.writes) {
      chosen = await state.disk!.pickFiles([for (final x in types) '.$x']);
    } else {
      final list = await openFiles(
        acceptedTypeGroups: [
          // an iPad does not let the user choose files with an ending it does not know
          if (defaultTargetPlatform != TargetPlatform.iOS)
            const XTypeGroup(label: 'CMPL', extensions: types),
        ],
      );
      chosen = Picked('', [
        for (final f in list) FolderFile(f.name, f.readAsBytes),
      ]);
    }
    return chosen == null || chosen.files.isEmpty ? null : chosen;
  }

  Future<(Picked, Map<String, Uint8List>)?> _unpack(Picked chosen) async {
    final contents = <String, Uint8List>{}, files = <FolderFile>[];
    String? zip;
    for (final f in chosen.files) {
      final bytes = await f.read();
      if (p.extension(f.name).toLowerCase() != '.zip' && !isBundle(f.name)) {
        contents[f.name] = bytes;
        files.add(f);
        continue;
      }
      zip ??= f.name;
      for (final e in unzip(bytes).entries) {
        contents[e.key] = e.value;
        files.add(FolderFile(e.key, () async => e.value));
      }
    }
    if (contents.keys.every((n) => kindOfFile(n) == FileKind.other)) {
      if (mounted) showNote(context, s('web.noFiles'));
      return null;
    }
    final models = contents.keys.where((n) => kindOfFile(n) == FileKind.model);
    final first = zip ?? models.firstOrNull ?? contents.keys.first;
    return (Picked(p.basenameWithoutExtension(first), files), contents);
  }

  Future<Picked?> _pickFolder() =>
      state.disk!.writes ? state.disk!.pickFolder() : pickFolder();

  /// "Open" and "Open folder" in the browser. A page cannot read the neighbours of a chosen file, so the user chooses
  /// the folder in both cases.
  Future<void> _openInBrowser({required bool single}) async {
    if (!await leave()) return;
    await _try(() async {
      if (!state.disk!.writes && !picksFolders) {
        if (await _pickFiles() case final chosen?) await _openPicked(chosen);
      } else if (await _pickFolder() case final chosen?) {
        await _openChosen(chosen, single: single);
      }
    });
  }

  /// "Open" in the browser: its window for the choice shows either files or folders
  Future<void> _openFilesOrFolder() async {
    if (!await leave() || !mounted) return;
    final texts = [s('web.openFiles'), s('web.openFolder')];
    final kind = picksFolders || state.disk!.writes
        ? await choose(context, s('web.openWhat'), texts)
        : texts.first;
    if (kind == null) return;
    await _try(() async {
      if (kind == texts.first) {
        if (await _pickFiles() case final chosen?) await _openPicked(chosen);
      } else if (await _pickFolder() case final chosen?) {
        await _openChosen(chosen, single: true);
      }
    });
  }

  /// chosen files: a bundle, or models and data
  Future<void> _openPicked(Picked chosen) async {
    final b = chosen.files.where((f) => isBundle(f.name)).firstOrNull;
    if (b != null) return _openBundle(b);
    if (await _unpack(chosen) case (final c, final contents)?) {
      await _start(c, contents, single: true);
    }
  }

  /// a bundle in the browser
  Future<void> _openBundle(FolderFile file) async {
    final disk = state.disk!;
    final list = AppState.readBundle(file.name, await file.read());
    var dir = await disk.projectOf(Picked('', [file]));
    if (dir != null && await disk.bundleOf(dir) == null) dir = null;
    if (dir == null) {
      dir = await state.store!.create(
        p.basenameWithoutExtension(file.name),
        list,
      );
      await disk.linkBundle(dir, file.name, file.handle);
    } else if (await disk.bundleChanged(dir)) {
      var take = true;
      if ((await disk.pending(dir)).isNotEmpty) {
        if (!mounted) return;
        final answer = await ask(context, file.name, s('bundle.newer'), [
          (s('cancel'), null),
          (s('file.keepMine'), false),
          (s('web.takeDisk'), true),
        ]);
        if (answer == null) return;
        take = answer;
      }
      if (take) {
        for (final e in list.entries) {
          await state.files.write(dir, e.key, e.value);
        }
        await disk.linkBundle(dir, file.name, file.handle);
      }
    }
    final model = AppState.modelOf((await state.files.all(dir)).keys);
    await state.openProject(dir, file: model, single: model != null);
  }

  Future<void> _openChosen(Picked chosen, {required bool single}) async {
    final top = [
      for (final f in chosen.files)
        if (!f.name.contains('/')) f,
    ];
    final models = [
      for (final f in top)
        if (kindOfFile(f.name) == FileKind.model) f.name,
    ]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    if (models.isEmpty) {
      if (mounted) showNote(context, s('web.noFiles'));
      return;
    }
    if (!mounted) return;
    final only = !single
        ? null
        : models.length == 1
        ? models.single
        : await choose(context, s('web.chooseModel'), models);
    if (single && only == null) return;
    String base(String n) => p.withoutExtension(n).toLowerCase();
    await _start(chosen, {
      for (final f in top)
        if (only == null
            ? kindOfFile(f.name) != FileKind.other
            : f.name == only ||
                  base(f.name) == base(only) &&
                      const {
                        FileKind.data,
                        FileKind.xls,
                        FileKind.excel,
                      }.contains(kindOfFile(f.name)))
          f.name: await f.read(),
    }, single: single);
  }

  /// files or a folder dragged into the window
  Future<void> _dropped(Picked chosen) async {
    if (!await leave()) return;
    await _try(() async {
      if (chosen.name.isNotEmpty) {
        await _openChosen(chosen, single: true);
      } else if (chosen.files.isNotEmpty) {
        await _openPicked(chosen);
      }
    });
  }

  Future<void> _start(
    Picked chosen,
    Map<String, Uint8List> contents, {
    required bool single,
  }) async {
    final from = {
      for (final f in chosen.files)
        if (contents.containsKey(f.name)) f.name: f,
    };
    final models = contents.keys.where((n) => kindOfFile(n) == FileKind.model);
    if (models.isEmpty) {
      if (mounted) showNote(context, s('web.noFiles'));
      return;
    }
    // several files chosen together are shown together
    final only = single && models.length == 1 ? models.single : null;
    // those of a folder of the model may be chosen without it
    final found = await findLacking(contents, chosen.files);
    from.addAll(found);
    for (final e in found.entries) {
      contents[e.key] = await e.value.read();
    }
    final old = await state.disk!.projectOf(chosen);
    if (old == null) {
      await state.createProject(
        chosen.name,
        contents,
        from: from,
        folder: chosen.folder,
        file: only,
        single: only != null,
      );
    } else {
      // opening brings the files up to date, only new ones are missing
      final here = await state.files.all(old);
      from.removeWhere((n, _) => here.containsKey(n));
      await state.putFiles(old, {
        for (final n in from.keys) n: contents[n]!,
      }, from);
      await state.openProject(old, file: only, single: only != null);
    }
    if (chosen.name.isNotEmpty) _chosen[state.directory!] = chosen;
    await _askLacking();
  }

  /// names the files the models lack, and loads them from a folder or a choice of files
  Future<void> _askLacking() async {
    while (true) {
      final files = await state.projectFiles();
      final lacking = lackingFiles(files);
      if (lacking.isEmpty || !mounted) return;
      final folder = await ask<bool?>(
        context,
        s('web.lacking'),
        '${lacking.join('\n')}\n\n${s('web.lackingText')}${state.disk!.writes ? '' : ' ${s('web.lackingUpload')}'}',
        [
          (s('web.later'), null),
          (s('web.chooseFiles'), false),
          (s('web.chooseFolder'), true),
        ],
      );
      if (folder == null) return;
      final chosen = folder ? await _pickFolder() : (await _pick())?.$1;
      if (chosen == null) continue; // cancelled
      final found = await findLacking(files, chosen.files);
      if (found.isNotEmpty) {
        await state.addFiles({
          for (final e in found.entries) e.key: await e.value.read(),
        }, from: found);
      } else if (mounted) {
        showNote(context, s('web.notFound'));
      }
    }
  }

  /// Saves in the browser and in the files on the disk. A browser that cannot write files downloads them instead.
  /// [together]: several downloads as one ZIP file.
  Future<void> _saveToDisk(Set<String> names, {bool together = false}) async {
    final disk = state.disk!, dir = state.directory!;
    Future<void> inBrowser() async {
      for (final n in names) {
        final d = state.documents[n] ?? state.workbooks[n];
        if (d != null && d.dirty) await state.save(d);
      }
    }

    void note(String key, [Map<String, Object> args = const {}]) {
      if (mounted) showNote(context, s(key, args));
    }

    if (state.bundle case final name?) {
      final allowed = await disk.allow(dir, const ['.bundle']);
      await inBrowser();
      final bytes = await state.bundleBytes();
      if (!disk.writes) {
        download(name, bytes);
        await disk.linkBundle(dir, name);
        await state.updateDisk();
        note('web.downloaded', {'files': name});
        return;
      }
      if (!allowed) {
        await state.updateDisk();
        note('web.notAllowed');
        return;
      }
      try {
        var r = await disk.writeBundle(dir, bytes);
        if (r == DiskResult.changed) {
          if (!await _replaceBundle(name)) return;
          r = await disk.writeBundle(dir, bytes, force: true);
        }
        if (r == DiskResult.unplaced) {
          download(name, bytes);
          await disk.linkBundle(dir, name);
        }
        note(r == DiskResult.unplaced ? 'web.downloaded' : 'web.written', {
          'files': name,
        });
      } catch (e) {
        if (mounted) {
          await ask<void>(context, s('error'), '${s('web.notWritten')}\n\n$e', [
            (s('ok'), null),
          ]);
        }
      } finally {
        await state.updateDisk();
      }
      return;
    }

    if (!disk.writes) {
      await inBrowser();
      if (together && names.length > 1) {
        await _downloadZip(names);
        return;
      }
      for (final n in names) {
        download(p.basename(n), await state.files.readBytes(dir, n));
        await disk.downloaded(dir, n);
        // Safari loses the first of two downloads started together
        if (names.length > 1) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
      }
      await state.updateDisk();
      note('web.downloaded', {'files': names.map(p.basename).join(', ')});
      return;
    }

    if (!await disk.staysInBrowser(dir)) {
      var placed = true;
      for (final n in names) {
        placed = placed && await disk.hasPlace(dir, n);
      }
      if (!placed) {
        if (!mounted) return;
        final folder = await ask(context, s('web.where'), s('web.whereText'), [
          (s('web.onlyBrowser'), false),
          (s('web.chooseFolder'), true),
        ]);
        if (folder == null) return;
        if (folder) {
          await _chooseFolder();
          return;
        }
        await disk.stayInBrowser(dir);
      }
    }
    // the question of the browser must follow the click directly
    final allowed = await disk.allow(dir, names);
    await inBrowser();
    if (!allowed) {
      await state.updateDisk();
      note('web.notAllowed');
      return;
    }
    final written = <String>[];
    var unplaced = false;
    try {
      for (final n in names) {
        var r = await disk.write(dir, n);
        if (r == DiskResult.changed) {
          if (!mounted) return;
          final mine = await ask(context, n, s('web.diskChanged'), [
            (s('cancel'), null),
            (s('web.takeDisk'), false),
            (s('web.replaceYes'), true),
          ]);
          if (mine == null) continue;
          if (mine) {
            r = await disk.write(dir, n, force: true);
          } else {
            await disk.pull(dir, names: [n]);
            if (state.documents.containsKey(n) ||
                state.workbooks.containsKey(n)) {
              await state.reload(n);
            }
          }
        }
        if (r == DiskResult.written) written.add(n);
        if (r == DiskResult.unplaced) unplaced = true;
      }
    } catch (e) {
      if (mounted) {
        await ask<void>(context, s('error'), '${s('web.notWritten')}\n\n$e', [
          (s('ok'), null),
        ]);
      }
      return;
    } finally {
      await state.updateDisk();
    }
    if (written.isNotEmpty) {
      final folder = state.diskFolder;
      note('web.written', {
        'files': [
          for (final n in written) folder == null ? n : '$folder/$n',
        ].join(', '),
      });
    } else if (unplaced) {
      note('web.savedBrowser');
    }
  }

  /// all files of a model in one file, which can be opened again as it is
  Future<void> _downloadZip(Set<String> names) async {
    final dir = state.directory!;
    final base = state.only == null
        ? state.projectName
        : p.withoutExtension(state.only!);
    download(
      '$base$bundleEnding',
      zip({for (final n in names) n: await state.files.readBytes(dir, n)}),
    );
    for (final n in names) {
      await state.disk!.downloaded(dir, n);
    }
    await state.updateDisk();
    if (mounted) {
      showNote(context, s('web.downloaded', {'files': '$base$bundleEnding'}));
    }
  }

  /// a folder on the disk for the project, all its files are written there
  Future<void> _chooseFolder() async {
    final chosen = await state.disk!.pickFolder(write: true);
    if (chosen == null) return;
    await state.disk!.moveTo(state.directory!, chosen.folder!);
    await _saveToDisk((await state.projectFiles()).keys.toSet());
  }

  Future<void> _openExample() => _try(() async {
    if (!await leave()) return;
    const names = [
      'transport.cmpl',
      'transport.cdat',
      'transport-excel.cmpl',
      'transport.xdat',
      'transport.xlsx',
    ];
    await state.createProject(s('web.exampleName'), {
      for (final n in names)
        n: (await rootBundle.load('assets/example/$n')).buffer.asUint8List(),
    });
  });

  /// Computes the model. On a server the API key is asked for, if there is none or the server does not accept it.
  Future<void> _solve({bool checkOnly = false}) async {
    if (state.onServer && state.apiKey.isEmpty && !await _askKey()) return;
    final model = state.model;
    if (model == null) return;
    var go = false;
    await _try(() async => go = await _complete(model));
    if (!go) return;
    await state.solve(checkOnly: checkOnly);
    if (state.failure == 'server.badKey' && mounted && await _askKey()) {
      await state.solve(checkOnly: checkOnly);
    }
  }

  Future<bool> _askKey() async {
    final again = state.apiKey.isNotEmpty;
    final v = await askValues(
      context,
      s,
      s('key.title'),
      [s('settings.apiKey')],
      text: [
        if (again) s('server.badKey'),
        s(kIsWeb ? 'key.text' : 'key.textApp', {'url': state.serverUrl}),
      ].join('\n\n'),
      secret: true,
    );
    if (v == null) return false;
    await state.setServer(state.serverUrl, v.single);
    return true;
  }

  Future<void> _openRecent(String dir) async {
    if (!await leave()) return;
    await _try(() async {
      if (!await state.projectExists(dir)) {
        throw BackendException('recentMissing', {'name': dir});
      }
      await state.openProject(dir);
    });
  }

  Future<void> _openRecentFile(RecentFile f) => _try(() async {
    final path = p.join(f.directory, f.name);
    if (path == state.bundlePath) return;
    if (!await state.recentExists(f)) {
      throw BackendException('recentMissing', {
        'name': p.join(f.directory, f.name),
      });
    }
    if (f.directory == state.directory && state.isListed(f.name)) {
      await state.open(f.name);
    } else if (await leave()) {
      if (state.store == null && isBundle(f.name)) return openPath(path);
      await state.openProject(f.directory, file: f.name, single: true);
    }
  });

  /// files and projects opened last
  List<List<Command>> _recentMenu() {
    final files = state.recentFiles;
    final projects = state.recent.where((d) => d != state.directory);
    return [
      if (files.isNotEmpty)
        [
          for (final f in files)
            Command(
              '${f.name} – ${p.basename(f.directory)}',
              () => _openRecentFile(f),
            ),
        ],
      if (projects.isNotEmpty)
        [
          for (final d in projects)
            Command(
              s('project.named', {'name': p.basename(d)}),
              () => _openRecent(d),
            ),
        ],
      if (files.isNotEmpty || projects.isNotEmpty)
        [Command(s('recent.clear'), state.clearRecent)],
    ];
  }

  bool _goodName(String name) {
    final ok = !name.contains(RegExp(r'[/\\:*?"<>|]')) && !name.startsWith('.');
    if (!ok && mounted) showNote(context, s('file.badName'));
    return ok;
  }

  //*********** save as ************

  /// where the panels of the system begin
  String? get _folder => state.untitled
      ? state.placeForNew
      : state.bundlePath != null
      ? p.dirname(state.bundlePath!)
      : state.directory;

  static String _withExtension(String name, String ext) =>
      p.extension(name).toLowerCase() == ext ? name : '$name$ext';

  /// Asks for the new name and the folder: [dir] null: a new project of the browser, which may have a [folder].
  Future<({String? dir, String name, Object? folder, String title})?> _place(
    String name,
  ) async {
    final ext = p.extension(name).toLowerCase();
    if (state.store == null) {
      final to = await getSaveLocation(
        suggestedName: name,
        initialDirectory: _folder,
        acceptedTypeGroups: [
          XTypeGroup(label: 'CMPL', extensions: [ext.substring(1)]),
        ],
        confirmButtonText: s('file.save'),
      );
      if (to == null) return null;
      final path = _withExtension(to.path, ext);
      // the system has asked only for the name without the ending
      if (path != to.path &&
          await state.files.exists(p.dirname(path), p.basename(path)) &&
          !await _replace([p.basename(path)])) {
        return null;
      }
      return (
        dir: p.dirname(path),
        name: p.basename(path),
        folder: null,
        title: '',
      );
    }
    if (!mounted) return null;
    final v = await askValues(
      context,
      s,
      s('file.saveAs'),
      [s('file.nameNew')],
      initial: [name],
    );
    if (v == null || !_goodName(v.single)) return null;
    final to = _withExtension(v.single, ext);
    if (!state.disk!.writes) {
      if (state.untitled || state.bundle != null) {
        return (
          dir: null,
          name: to,
          folder: null,
          title: p.withoutExtension(to),
        );
      }
      return (dir: state.directory, name: to, folder: null, title: '');
    }
    final chosen = await state.disk!.pickFolder(write: true);
    if (chosen == null) return null;
    return (
      dir: await state.disk!.projectOf(chosen),
      name: to,
      folder: chosen.folder,
      title: chosen.name,
    );
  }

  Future<bool> _replace(List<String> names) async =>
      mounted &&
      await ask(
            context,
            s('file.saveAs'),
            '${s('web.replace')}\n\n${names.join('\n')}',
            [(s('cancel'), false), (s('web.replaceYes'), true)],
          ) ==
          true;

  Future<bool> _differs(String dir, String name, Uint8List bytes) async =>
      await state.files.exists(dir, name) &&
      !listEquals(await state.files.readBytes(dir, name), bytes);

  /// "Save as": the file alone or a bundle
  Future<void> _saveAs() async {
    final d = state.currentFile;
    if (d == null) return;
    final model = state.untitled || kindOfFile(d.name) == FileKind.model;
    final texts = [
      s('saveAs.bundle'),
      model ? s('saveAs.model') : s('saveAs.file', {'name': d.name}),
    ];
    // the first is the usual one: a bundle where the browser cannot write into folders
    if (state.disk?.writes ?? true) texts.insert(0, texts.removeLast());
    final kind = await choose(context, s('file.saveAs'), texts);
    if (kind == null) return;
    await (kind == s('saveAs.bundle') ? _saveAsBundle() : _saveAsFile());
  }

  /// All files of the model in one file, which is open from then on. Files from outside of its folder come with it.
  Future<void> _saveAsBundle() => _try(() async {
    final web = state.store != null, fresh = state.untitled;
    final model = fresh ? state.only! : state.model;
    if (model == null) return;
    final proposal =
        state.bundle ?? '${p.withoutExtension(model)}$bundleEnding';
    final String name;
    String? path;
    Object? handle;
    if (!web) {
      final to = await _place(proposal);
      if (to == null) return;
      name = to.name;
      path = p.join(to.dir!, name);
      if (path == state.bundlePath) return _save(state.unsaved);
    } else if (state.disk!.writes) {
      final to = await state.disk!.pickNew(proposal);
      if (to == null) return;
      name = to.name;
      handle = to.handle;
    } else {
      if (!mounted) return;
      final v = await askValues(
        context,
        s,
        s('saveAs.bundle'),
        [s('file.nameNew')],
        initial: [proposal],
      );
      if (v == null || !_goodName(v.single)) return;
      name = _withExtension(v.single, bundleEnding);
    }

    final Map<String, Uint8List> contents;
    if (fresh) {
      final as = '${p.basenameWithoutExtension(name)}.cmpl';
      final all = await state.companions(model, as);
      contents = {
        as: await state.contentBeside(model, model, all),
        for (final f in all)
          f.to: await state.contentBeside(f.name, model, all),
      };
      if (!await _askForBooks(model, as, null, contents)) return;
    } else {
      contents = await state.contents(model);
      final outside = await state.bringIn(model);
      for (final e in outside.files.entries) {
        contents.putIfAbsent(e.key, () => e.value);
      }
      for (final e in outside.texts.entries) {
        if (contents[e.key] case final old?) {
          contents[e.key] = Uint8List.fromList(
            FileText.decode(old).encode(e.value),
          );
        }
      }
    }
    // changes of files that are not in the bundle
    if (!fresh && !await leave(except: contents.keys.toSet())) return;
    final bytes = zip(contents);
    if (path != null) {
      await state.files.write(p.dirname(path), name, bytes);
      await state.openBundle(path);
      if (mounted) showNote(context, s('file.saved', {'name': path}));
      return;
    }
    if (handle != null) {
      await state.disk!.writeTo(handle, bytes);
    } else {
      download(name, bytes);
    }
    final dir = await state.store!.create(
      p.basenameWithoutExtension(name),
      contents,
    );
    await state.disk!.linkBundle(dir, name, handle);
    final only = AppState.modelOf(contents.keys);
    await state.openProject(dir, file: only, single: only != null);
    if (mounted) {
      showNote(
        context,
        s(handle == null ? 'web.downloaded' : 'web.written', {'files': name}),
      );
    }
  });

  Future<bool> _replaceBundle(String name) async =>
      mounted &&
      await ask(context, name, s('bundle.changed'), [
            (s('cancel'), false),
            (s('web.replaceYes'), true),
          ]) ==
          true;

  //*********** export ************

  /// a copy of the current file
  Future<void> _exportFile() => _try(() async {
    final d = state.currentFile;
    if (d == null) return;
    final name = p.basename(d.name), bytes = await state.contentOf(d.name);
    if (state.store != null) {
      download(name, bytes);
      if (mounted) showNote(context, s('export.downloaded', {'files': name}));
      return;
    }
    final to = await _place(name);
    if (to == null) return;
    await state.files.write(to.dir!, to.name, bytes);
    if (p.equals(to.dir!, state.directory!)) await state.refresh();
    if (mounted) {
      showNote(context, s('export.done', {'name': p.join(to.dir!, to.name)}));
    }
  });

  /// copies of all files of the model or the bundle in a folder, as a ZIP file if the browser cannot write into one
  Future<void> _exportAll() => _try(() async {
    final disk = state.disk;
    final Object? folder;
    if (disk == null) {
      folder = await getDirectoryPath(confirmButtonText: s('export.here'));
      if (folder == null) return;
    } else if (disk.writes) {
      folder = (await disk.pickFolder(write: true))?.folder;
      if (folder == null) return;
    } else {
      folder = null;
    }
    final contents = await state.contents(state.model);
    if (contents.isEmpty) return;
    if (folder == null) {
      final base = p.withoutExtension(state.bundle ?? state.model!);
      download('$base.zip', zip(contents));
      if (mounted) {
        showNote(context, s('export.downloaded', {'files': '$base.zip'}));
      }
      return;
    }
    Future<bool> differs(String name, Uint8List bytes) async {
      if (disk == null) return _differs(folder! as String, name, bytes);
      final h = await disk.fileIn(folder!, name);
      return h != null && !listEquals(await disk.read(h), bytes);
    }

    final old = [
      for (final e in contents.entries)
        if (await differs(e.key, e.value)) e.key,
    ];
    if (old.isNotEmpty) {
      if (!mounted) return;
      final replace = await ask<bool?>(
        context,
        s('file.export'),
        '${s('saveAs.exist')}\n\n${old.join('\n')}',
        [
          (s('cancel'), null),
          (s('web.replaceYes'), true),
          (s('saveAs.keep'), false),
        ],
      );
      if (replace == null) return;
      if (!replace) contents.removeWhere((n, _) => old.contains(n));
    }
    for (final e in contents.entries) {
      if (disk == null) {
        await state.files.write(folder as String, e.key, e.value);
      } else {
        await disk.writeTo(
          (await disk.fileIn(folder, e.key, create: true))!,
          e.value,
        );
      }
    }
    if (mounted) {
      showNote(context, s('export.done', {'name': contents.keys.join(', ')}));
    }
  });

  /// takes the current file of a bundle from the disk, after a change by another program such as Excel
  Future<void> _replaceFile() => _try(() async {
    final d = state.currentFile;
    if (d == null) return;
    final loaded = await _read(d.name, p.extension(d.name).toLowerCase());
    if (loaded == null) return;
    if (!mounted) return;
    final ok =
        !d.dirty ||
        await ask(context, d.name, s('bundle.replaceText'), [
              (s('cancel'), false),
              (s('web.replaceYes'), true),
            ]) ==
            true;
    if (ok) await state.putIn({d.name: loaded.bytes});
  });

  /// "Save as" for a file: a copy of the model, which is shown from then on. Elsewhere it needs the files that belong
  /// to it.
  Future<void> _saveAsFile() => _try(() async {
    final current = state.currentFile;
    if (!state.untitled &&
        current != null &&
        kindOfFile(current.name) != FileKind.model) {
      return _saveDataAs(current);
    }
    final model = state.untitled ? state.only! : current?.name;
    if (model == null) return;
    final to = await _place(model);
    if (to == null) return;
    final web = state.store != null, from = state.directory!;
    final same = to.dir != null && p.equals(to.dir!, from);
    if (same && to.name == model) return _save([state.documents[model]!]);

    final all = await state.companions(model, to.name);
    var copied = [
      for (final f in all)
        if (!same || f.to != f.name) f,
    ];
    if (!same && !state.untitled && copied.isNotEmpty) {
      if (!mounted) return;
      final with_ = await ask<bool?>(
        context,
        s('file.saveAs'),
        '${s('saveAs.files')}\n\n${[for (final f in copied) f.to].join('\n')}',
        [
          (s('cancel'), null),
          (s('saveAs.modelOnly'), false),
          (s('saveAs.copy'), true),
        ],
      );
      if (with_ == null) return;
      if (!with_) copied = [];
    }
    final contents = {
      for (final f in copied)
        f.to: await state.contentBeside(f.name, model, copied),
    };
    final text = await state.contentBeside(model, model, copied);
    if (!await _askForBooks(model, to.name, same ? null : to.dir, contents)) {
      return;
    }
    if (to.dir case final dir?) {
      final old = [
        for (final e in contents.entries)
          if (await _differs(dir, e.key, e.value)) e.key,
      ];
      if (old.isNotEmpty) {
        if (!mounted) return;
        final replace = await ask<bool?>(
          context,
          s('file.saveAs'),
          '${s('saveAs.exist')}\n\n${old.join('\n')}',
          [
            (s('cancel'), null),
            (s('web.replaceYes'), true),
            (s('saveAs.keep'), false),
          ],
        );
        if (replace == null) return;
        if (!replace) contents.removeWhere((n, _) => old.contains(n));
      }
      if (web &&
          await _differs(dir, to.name, text) &&
          !await _replace([to.name])) {
        return;
      }
    }
    contents[to.name] = text;

    var dir = to.dir;
    if (dir == null) {
      dir = await state.store!.create(to.title, contents);
      if (to.folder != null) await state.disk!.moveTo(dir, to.folder!);
    } else {
      for (final e in contents.entries) {
        await state.files.write(dir, e.key, e.value);
      }
    }
    if (same) {
      await state.continueAs(model, to.name);
    } else {
      // changes of files that were not copied
      if (!state.untitled &&
          !await leave(except: {model, for (final f in copied) f.name})) {
        return;
      }
      await state.openProject(
        dir,
        file: to.name,
        single: !state.wasWhole(dir) || !state.untitled,
      );
    }
    if (!web) {
      if (mounted) {
        showNote(context, s('file.saved', {'name': p.join(dir, to.name)}));
      }
    } else if (state.disk!.writes) {
      await _saveToDisk(contents.keys.toSet());
    } else {
      // the files may have changes that are only on the screen
      for (final f in all) {
        final d = state.documents[f.to] ?? state.workbooks[f.to];
        if (d != null && d.dirty) await state.save(d);
      }
      await _saveToDisk({
        to.name,
        for (final f in all)
          if (await state.files.exists(dir, f.to)) f.to,
      }, together: true);
    }
  });

  /// An Excel file that is not there yet must not be found by chance beside the copies [contents] in [dir]: the user
  /// decides. That of a new model gets its name [as]. false: cancelled.
  Future<bool> _askForBooks(
    String model,
    String as,
    String? dir,
    Map<String, Uint8List> contents,
  ) async {
    for (final e in [...contents.entries]) {
      if (kindOfFile(e.key) != FileKind.xls) continue;
      final file = FileText.decode(e.value);
      final old = workbookOf(file.text);
      if (old == null || old.isEmpty || isOutside(old)) continue;
      if (contents.keys.any((n) => n.toLowerCase() == old.toLowerCase())) {
        continue;
      }
      var book = old;
      if (state.untitled &&
          p.withoutExtension(old).toLowerCase() ==
              p.withoutExtension(model).toLowerCase()) {
        book = '${p.withoutExtension(as)}.xlsx';
      }
      if (dir != null && await state.files.exists(dir, book)) {
        if (!mounted) return false;
        final use = await ask<bool?>(
          context,
          book,
          s('xls.useThere', {'name': book}),
          [
            (s('cancel'), null),
            (s('xls.useNew'), false),
            (s('file.useExisting'), true),
          ],
        );
        if (use == null) return false;
        if (!use) book = _freeBook(book, await state.files.list(dir));
      }
      if (book != old) {
        contents[e.key] = Uint8List.fromList(
          file.encode(renameWorkbook(file.text, book)),
        );
      }
    }
    return true;
  }

  /// A copy of a data or Excel file. In the folder of the model it can take the place of the old file.
  Future<void> _saveDataAs(OpenFile d) async {
    final web = state.store != null,
        from = state.directory!,
        model = state.model;
    final String dir, name;
    if (web) {
      final v = await askValues(
        context,
        s,
        s('file.saveAs'),
        [s('file.nameNew')],
        initial: [d.name],
      );
      if (v == null || !_goodName(v.single)) return;
      dir = from;
      name = _withExtension(v.single, p.extension(d.name).toLowerCase());
    } else {
      final to = await _place(d.name);
      if (to == null) return;
      dir = to.dir!;
      name = to.name;
    }
    final same = p.equals(dir, from);
    if (same && name == d.name) return _save([d]);
    final bytes = await state.contentOf(d.name);
    if (web && await _differs(dir, name, bytes) && !await _replace([name])) {
      return;
    }
    await state.files.write(dir, name, bytes);
    if (same && model != null && state.filesOf(model).contains(d.name)) {
      if (!mounted) return;
      final use = await ask(
        context,
        name,
        s('saveAs.use', {'model': model, 'old': d.name}),
        [(s('saveAs.useNot'), false), (s('saveAs.useYes'), true)],
      );
      if (use == true) {
        await state.renameInModel(model, d.name, name);
        await state.continueAs(d.name, name);
      }
    }
    if (web) {
      await _saveToDisk({name});
    } else if (mounted) {
      showNote(context, s('file.saved', {'name': p.join(dir, name)}));
    }
  }

  //*********** files of a model that are not there ************

  /// folders chosen in this window, by project: a file of them can be read again without a question
  final Map<String, Picked> _chosen = {};

  /// Creates or loads the file [name] that the model needs, as the user decides. Its name now: a loaded Excel file
  /// keeps its own; null: neither.
  Future<String?> _provide(String name) async {
    final dir = state.directory!, web = state.store != null;
    if (_chosen[dir] case final chosen?) {
      final found = await findLacking(await state.projectFiles(), chosen.files);
      if (found.containsKey(name)) {
        await state.addFiles({
          for (final e in found.entries) e.key: await e.value.read(),
        }, from: found);
        return name;
      }
    }
    if (!mounted) return null;
    final kind = kindOfFile(name), ext = p.extension(name).toLowerCase();
    // an old Excel file cannot be created
    final book = state.bookOf.containsValue(name);
    final creates = !book || kind == FileKind.excel;
    final text = s(book ? 'file.createBook' : 'file.createText');
    final create = await ask<bool?>(context, name, text, [
      (s('cancel'), null),
      (s('file.load'), false),
      if (creates) (s('file.create'), true),
    ]);
    if (create == null) return null;
    final Uint8List bytes;
    if (!create) {
      final loaded = await _read(name, ext);
      if (loaded == null) return null;
      if (book) return _useBook(name, loaded.name, loaded.bytes);
      bytes = loaded.bytes;
    } else if (kind == FileKind.excel) {
      final sheets = await state.sheetsFor(name);
      bytes = newWorkbook(sheets.isEmpty ? [s('xls.sheet1')] : sheets);
    } else {
      bytes = Uint8List.fromList(utf8.encode(_template(name)));
    }
    await state.putIn({name: bytes});
    if (web) await state.updateDisk();
    state.showInList([name]);
    return name;
  }

  /// An empty Excel file with [sheets] for the XlsData file [xdat], under a name of the user's choice without [name];
  /// null: the user does not want to.
  Future<String?> _newBook(
    String xdat,
    List<String> sheets, [
    String? name,
  ]) async {
    String? result;
    await _try(() async {
      var book = name;
      if (book == null) {
        final v = await askValues(
          context,
          s,
          s('xls.newBook'),
          [s('file.nameNew')],
          initial: [_freeBook(xdat)],
        );
        if (v == null || !_goodName(v.single)) return;
        book = _withExtension(v.single, '.xlsx');
      }
      if (await state.files.exists(state.directory!, book)) {
        if (!mounted) return;
        final use = await ask(
          context,
          book,
          s('xls.bookThere', {'name': book}),
          [(s('cancel'), false), (s('file.useExisting'), true)],
        );
        if (use == true) result = book;
        return;
      }
      await state.putIn({
        book: newWorkbook(sheets.isEmpty ? [s('xls.sheet1')] : sheets),
      });
      if (state.store != null) await state.updateDisk();
      state.showInList([book]);
      result = book;
    });
    return result;
  }

  /// an Excel file from another place, copied into the folder
  Future<String?> _loadBook() async {
    String? result;
    await _try(() async {
      final loaded = await _read('Excel', '.xlsx');
      if (loaded == null) return;
      result = await _useBook(null, loaded.name, loaded.bytes);
    });
    return result;
  }

  /// Puts the Excel file [loaded] into the folder. In place of [missing] it is named so in the XlsData files; null: the
  /// user does not want to.
  Future<String?> _useBook(
    String? missing,
    String loaded,
    Uint8List bytes,
  ) async {
    // < and > enclose the name in the XlsData file
    final base = loaded.replaceAll(RegExp('[<>]'), '_');
    final folder = missing == null ? '.' : p.posix.dirname(missing);
    final name =
        missing != null &&
            base.toLowerCase() == p.posix.basename(missing).toLowerCase()
        ? missing
        : folder == '.'
        ? base
        : p.posix.join(folder, base);
    final dir = state.directory!;
    var write = true;
    if (await _differs(dir, name, bytes)) {
      if (!mounted) return null;
      final replace = await ask<bool?>(
        context,
        name,
        s('file.bookExists', {'name': name}),
        [
          (s('cancel'), null),
          (s('web.replaceYes'), true),
          (s('file.useExisting'), false),
        ],
      );
      if (replace == null) return null;
      write = replace;
    } else if (await state.files.exists(dir, name)) {
      write = false; // the file itself was chosen
    }
    await state.putIn(
      {if (write) name: bytes},
      missing == null || name == missing
          ? const {}
          : await state.withBook(missing, name),
    );
    state.showInList([name]);
    return name;
  }

  /// a file chosen for [name], with its own name
  Future<({String name, Uint8List bytes})?> _read(
    String name,
    String ext,
  ) async {
    if (state.store == null) {
      final f = await openFile(
        initialDirectory: _folder,
        acceptedTypeGroups: [
          if (ext.length > 1)
            XTypeGroup(label: name, extensions: [ext.substring(1)]),
        ],
      );
      return f == null ? null : (name: f.name, bytes: await f.readAsBytes());
    }
    final contents = (await _pick())?.$2;
    if (contents == null) return null;
    final same =
        findFile(name, contents.keys) ??
        contents.keys
            .where((n) => p.extension(n).toLowerCase() == ext)
            .firstOrNull;
    if (same == null) {
      if (mounted) showNote(context, s('web.notFound'));
      return null;
    }
    return (name: p.posix.basename(same), bytes: contents[same]!);
  }

  /// models whose note about files outside of the folder was closed
  final Set<String> _noteClosed = {};

  /// Copies the files outside of the folder of [model] into it and names them so in the model; false: not done.
  Future<bool> _bringIn(String model) async {
    final plan = await state.bringIn(model);
    if (!mounted) return false;
    final names = await state.lacking(model, outside: true);
    if (!mounted) return false;
    final ok = await ask(
      context,
      s('outside.title'),
      '${names.join('\n')}\n\n${s('outside.ask', {
        'files': {model, ...plan.texts.keys}.join(', '),
      })}',
      [(s('cancel'), false), (s('outside.copy'), true)],
    );
    if (ok != true) return false;
    final old = [
      for (final e in plan.files.entries)
        if (await _differs(state.directory!, e.key, e.value)) e.key,
    ];
    if (old.isNotEmpty) {
      if (!mounted) return false;
      final replace = await ask<bool?>(
        context,
        s('outside.title'),
        '${s('saveAs.exist')}\n\n${old.join('\n')}',
        [
          (s('cancel'), null),
          (s('web.replaceYes'), true),
          (s('saveAs.keep'), false),
        ],
      );
      if (replace == null) return false;
      if (!replace) plan.files.removeWhere((n, _) => old.contains(n));
    }
    await state.putIn(plan.files, plan.texts);
    await state.updateDisk();
    return true;
  }

  /// Before a computation: asks for the files that are missing; false: the user does not want to go on.
  Future<bool> _complete(String model) async {
    final asked = <String>{};
    while (true) {
      final list = await state.lacking(model);
      if (list.isEmpty) return true;
      final name = list.first;
      if (!asked.add(name)) return true; // the computation reports it
      final done = isOutside(name)
          ? await _bringIn(model)
          : await _provide(name) != null;
      if (!done) return false;
    }
  }

  /// note above a model that uses files outside of its folder
  Widget? _outsideNote() {
    final m = state.models.where((m) => m.name == state.model).firstOrNull;
    if (m == null) return null;
    final key = p.join(state.directory!, m.name);
    final list = {
      for (final f in m.shown) ...[f, ?state.bookOf[f]],
    }.where(isOutside).toList();
    if (list.isEmpty || _noteClosed.contains(key)) return null;
    final web = state.store != null;
    return Container(
      color: Ui.warningLight,
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      child: Row(
        spacing: 8,
        children: [
          Icon(Icons.info_outline, size: 17, color: Ui.warning),
          Expanded(
            child: Text(
              s(web ? 'outside.web' : 'outside.app', {
                'model': m.name,
                'files': list.join(', '),
              }),
            ),
          ),
          TextButton(
            onPressed: () => _try(() async {
              if (await _bringIn(m.name) && web) await _complete(m.name);
            }),
            child: Text(s(web ? 'outside.load' : 'outside.copyAsk')),
          ),
          IconButton(
            tooltip: s('close'),
            icon: const Icon(Icons.close, size: 17),
            onPressed: () => setState(() => _noteClosed.add(key)),
          ),
        ],
      ),
    );
  }

  static const _emptyModel = 'par:\n\nvar:\n\nobj:\n\ncon:\n';

  /// Name for a new Excel file of the XlsData file [name] that no file has yet: the user decides whether to use one that
  /// is there.
  String _freeBook(String name, [Iterable<String>? among]) {
    final base = p.withoutExtension(p.basename(name));
    final used = {
      for (final f in among ?? state.excelFiles) p.basename(f).toLowerCase(),
    };
    var book = '$base.xlsx';
    for (var i = 2; used.contains(book.toLowerCase()); i++) {
      book = '$base$i.xlsx';
    }
    return book;
  }

  String _template(String name) => kindOfFile(name) == FileKind.xls
      ? 'source\nfile < ${_freeBook(name)} >\n\ninput\n\noutput\n'
      : '';

  /// Saves [list], after a question if Excel has one of the files open.
  /// [together]: several downloads as one file
  Future<void> _save(
    List<OpenFile> list, [
    Set<String> more = const {},
    bool together = false,
  ]) => _try(() async {
    if (state.untitled) {
      // in the usual form, without a question
      return state.disk?.writes == false ? _saveAsBundle() : _saveAsFile();
    }
    final open = await state.openInExcel(
      list.where((d) => d.dirty || d is! WorkbookFile).toList(),
    );
    if (open.isNotEmpty) {
      if (!mounted) return;
      final ok = await ask(context, open.join(', '), s('xls.open'), [
        (s('cancel'), false),
        (s('file.save'), true),
      ]);
      if (ok != true) return;
    }
    if (state.disk != null) {
      return _saveToDisk({
        for (final d in list) d.name,
        ...more,
      }, together: together);
    }
    for (final d in list) {
      await state.save(d);
    }
    if (state.bundlePath case final path?) {
      if (!await state.writeBundle()) {
        if (!await _replaceBundle(state.bundle!)) return;
        await state.writeBundle(force: true);
      }
      if (mounted) showNote(context, s('file.saved', {'name': path}));
    }
  });

  bool get _canSaveAll =>
      state.untitled || state.unsaved.isNotEmpty || state.pending.isNotEmpty;
  void _saveAll() => _save(state.unsaved, state.pending, true);

  void _saveCurrent() {
    final d = state.currentFile, b = _book;
    if (d != null) {
      _save([d, if (b != null && b != d && state.isDirty(b.name)) b]);
    }
  }

  /// Excel file in the window, alone or beside its XlsData file
  WorkbookFile? get _book {
    if (state.currentBook != null) return state.currentBook;
    final d = state.current;
    return d != null && d.kind == FileKind.xls && d.table
        ? state.workbooks[state.bookOf[d.name]]
        : null;
  }

  Future<void> _open(String name) => _try(() async {
    if (state.missing.contains(name)) {
      if (isOutside(name)) {
        final model = state.models
            .where(
              (m) => m.shown.any((f) => name == f || name == state.bookOf[f]),
            )
            .firstOrNull;
        if (model != null && await _bringIn(model.name)) {
          await _complete(model.name);
        }
        return;
      }
      final now = await _provide(name);
      if (now == null) return;
      name = now;
    }
    await state.open(name);
  });

  VoidCallback? get _deleteCurrent {
    final name = state.currentFile?.name;
    return name == null || state.running || isOutside(name)
        ? null
        : () => _delete(name);
  }

  /// Asks which of the files that belong to [name] are deleted with it, and deletes them.
  Future<void> _delete(String name) => _try(() async {
    final dir = state.directory!, disk = state.disk, bundle = state.bundle;
    if (await state.isWhole(name)) {
      final label = bundle ?? name;
      if (!mounted) return;
      final ok = await confirmDelete(
        context,
        s,
        s('delete.title', {'name': label}),
        state.untitled
            ? s('delete.new')
            : [
                s('delete.bundle'),
                if (disk == null)
                  s('delete.trash')
                else
                  s(disk.writes ? 'delete.disk' : 'delete.browser'),
              ].join(' '),
        const [],
      );
      if (ok == null || dir != state.directory) return;
      if (bundle != null && disk != null && disk.writes) {
        if (!await disk.allow(dir, const ['.bundle'])) {
          if (mounted) showNote(context, s('delete.notAllowed'));
          return;
        }
      }
      if (!await state.deleteWhole() && await _forGood([label])) {
        await state.deleteWhole(forGood: true);
      }
      return;
    }
    final items = await state.deletable(name);
    var onDisk = false;
    for (final i in items) {
      onDisk = onDisk || disk != null && await disk.hasPlace(dir, i.name);
    }
    final model = kindOfFile(name) == FileKind.model;
    if (!mounted) return;
    final names = await confirmDelete(
      context,
      s,
      s('delete.title', {'name': name}),
      [
        if (items.first.usedBy case final u when u.isNotEmpty)
          s('delete.used', {'files': u.join(', ')}),
        if (items.length > 1) s(model ? 'delete.with' : 'delete.withBook'),
        s(
          bundle != null
              ? 'delete.inBundle'
              : state.untitled
              ? 'delete.forGood'
              : disk == null
              ? 'delete.trash'
              : onDisk
              ? 'delete.disk'
              : 'delete.browser',
        ),
      ].join('\n\n'),
      [
        if (items.length > 1)
          for (final i in items)
            (
              name: i.name,
              note: [
                if (i.name != name && i.usedBy.isNotEmpty)
                  s('delete.usedBy', {'files': i.usedBy.join(', ')})
                else if (i.name != name &&
                    model &&
                    kindOfFile(i.name) == FileKind.model)
                  s('delete.included'),
                if (state.unsaved.any((d) => d.name == i.name))
                  s('delete.unsaved'),
              ].join(', '),
              chosen: i.chosen,
              fixed: i.name == name,
            ),
      ],
    );
    if (names == null || dir != state.directory) return;
    final list = {name, ...names};
    if (bundle != null &&
        !(await state.files.list(
          dir,
        )).any((n) => kindOfFile(n) == FileKind.model && !list.contains(n))) {
      if (mounted) showNote(context, s('delete.lastModel'));
      return;
    }
    // the question of the browser must follow the click directly
    if (onDisk && !await disk!.allow(dir, list)) {
      if (mounted) showNote(context, s('delete.notAllowed'));
      return;
    }
    _chosen.remove(dir); // the files would come back from there
    final left = await state.deleteFiles(list);
    if (left.isNotEmpty && dir == state.directory && await _forGood(left)) {
      await state.deleteFiles(left, forGood: true);
    }
  });

  /// after the trash has refused [names]
  Future<bool> _forGood(List<String> names) async =>
      mounted &&
      await confirmDelete(
            context,
            s,
            s('delete.noTrash'),
            '${s('delete.noTrashText')}\n\n${names.join('\n')}',
            const [],
          ) !=
          null;

  Future<void> _goToLine() async {
    final d = state.currentBook == null ? state.current : null;
    if (d == null) return;
    final v = await askValues(context, s, s('edit.goToLine'), [s('edit.line')]);
    final n = int.tryParse(v?.single ?? '');
    if (n == null) return;
    d.table = false;
    d.goToLater(n);
  }

  /// the web version has the manual beside it if the server was set up with it
  bool _webManual = false;

  Future<void> _lookForManual() async {
    final found = await pageExists(cmplManual);
    if (found && mounted) setState(() => _webManual = true);
  }

  /// opens the manual of CMPL, null: there is none
  VoidCallback? get _manual => widget.system != null
      ? () => _try(_openManual)
      : _webManual
      ? () => _try(
          () => launchUrl(
            Uri.base.resolve(cmplManual),
            webOnlyWindowName: '_blank',
          ),
        )
      : null;

  Future<void> _openManual() async {
    final ok = await widget.system!.openManual(cmplManual);
    if (!ok && mounted) showNote(context, s('manual.missing'));
  }

  bool _helpOpen = false;

  /// short help with the topic for the word at the cursor or for the kind of the current file
  Future<void> _openHelp() async {
    if (_helpOpen) return;
    _helpOpen = true;
    try {
      final d = state.currentBook == null ? state.current : null;
      String? topic;
      if (state.currentBook != null || d?.kind == FileKind.xls) {
        topic = 'excel';
      } else if (d?.kind == FileKind.data) {
        topic = 'cdat';
      } else if (d != null) {
        final at = d.editor.selection;
        // at the start of the text it was not placed by the user
        if (at.extentIndex > 0 || at.extentOffset > 0) {
          topic = helpTopicOf(
            wordAt(d.editor.codeLines[at.extentIndex].text, at.extentOffset),
          );
        }
      }
      await showHelp(context, s, topic: topic, manual: _manual);
    } finally {
      _helpOpen = false;
    }
  }

  //*********** menus ************

  SingleActivator _key(
    LogicalKeyboardKey k, {
    bool shift = false,
    bool alt = false,
  }) => SingleActivator(k, meta: _mac, control: !_mac, shift: shift, alt: alt);

  List<(String, List<List<Command>>)> _menus() {
    final d = state.currentBook == null ? state.current : null;
    final book = _book;
    final system = widget.system;
    void edit(void Function(Document) f) {
      if (d != null) f(d);
    }

    void find({bool replace = false}) => edit((d) {
      d.setTable(false);
      replace ? d.find.replaceMode() : d.find.findMode();
    });
    return [
      (
        s('menu.file'),
        [
          [
            Command(
              s('file.newModel'),
              _newModel,
              // browsers keep it for a new window
              kIsWeb ? null : _key(LogicalKeyboardKey.keyN),
            ),
            Command(s('file.open'), _openModel, _key(LogicalKeyboardKey.keyO)),
            Command(
              s('file.openFolder'),
              _openFolder,
              _key(LogicalKeyboardKey.keyO, shift: true),
            ),
            if (_recentMenu() case final m when m.isNotEmpty)
              Command.menu(s('project.recent'), m),
          ],
          [
            Command(
              s('file.save'),
              state.currentFile == null ? null : _saveCurrent,
              _key(LogicalKeyboardKey.keyS),
            ),
            Command(
              s('file.saveAs'),
              state.currentFile == null ? null : _saveAs,
              _key(LogicalKeyboardKey.keyS, shift: true),
            ),
            Command(
              s('file.saveAll'),
              _canSaveAll ? _saveAll : null,
              _key(LogicalKeyboardKey.keyS, alt: true),
            ),
            Command.menu(s('file.export'), [
              [
                Command(
                  s('export.file'),
                  state.currentFile == null ? null : _exportFile,
                ),
                Command(
                  s('export.all'),
                  state.model == null ? null : _exportAll,
                ),
              ],
            ]),
            if (state.bundle != null)
              Command(
                s('bundle.replace'),
                state.currentFile == null ? null : _replaceFile,
              ),
          ],
          [Command(s('delete.menu'), _deleteCurrent)],
          if (system != null)
            [Command(s('window.new'), () => _try(system.newWindow))],
          if (!_systemMenu) [_settings],
        ],
      ),
      (
        s('menu.edit'),
        [
          [
            Command(s('edit.undo'), book?.undo ?? d?.editor.undo),
            Command(s('edit.redo'), book?.redo ?? d?.editor.redo),
          ],
          [
            Command(
              '${s('find')} …',
              d == null ? null : find,
              _key(LogicalKeyboardKey.keyF),
            ),
            Command(
              '${s('replace')} …',
              d == null ? null : () => find(replace: true),
            ),
            Command(
              '${s('edit.goToLine')} …',
              d == null ? null : _goToLine,
              _key(LogicalKeyboardKey.keyL),
            ),
          ],
        ],
      ),
      (
        s('menu.view'),
        [
          [
            // + is a key of its own on a German keyboard, on an English one it is = with shift
            Command(
              s('view.larger'),
              state.zoomIn,
              _key(LogicalKeyboardKey.add),
              [
                _key(LogicalKeyboardKey.equal),
                if (!_mac) _key(LogicalKeyboardKey.add, shift: true),
                if (!_mac) _key(LogicalKeyboardKey.equal, shift: true),
                _key(LogicalKeyboardKey.numpadAdd),
              ],
            ),
            Command(
              s('view.smaller'),
              state.zoomOut,
              _key(LogicalKeyboardKey.minus),
              [_key(LogicalKeyboardKey.numpadSubtract)],
            ),
            Command(
              s('view.normal'),
              state.zoomReset,
              _key(LogicalKeyboardKey.digit0),
              [_key(LogicalKeyboardKey.numpad0)],
            ),
          ],
          [
            Command(
              s(state.sidebar ? 'view.hideSidebar' : 'view.showSidebar'),
              state.directory == null ? null : state.toggleSidebar,
              _key(LogicalKeyboardKey.keyB),
            ),
            Command(
              s(state.fullResults ? 'view.halfResults' : 'view.fullResults'),
              state.directory == null ? null : _toggleResults,
              _key(LogicalKeyboardKey.keyE),
            ),
            Command(
              s(state.fullDocument ? 'view.halfDocument' : 'view.fullDocument'),
              _hasDocument ? _toggleDocument : null,
              _key(LogicalKeyboardKey.keyE, shift: true),
            ),
          ],
          [
            for (final m in ThemeMode.values)
              Command(
                s('look.${m.name}'),
                () => state.setLook(m),
                null,
                const [],
                m == state.look,
              ),
          ],
          _languages,
        ],
      ),
      (
        s('menu.model'),
        [
          [
            Command(
              s('solve'),
              state.model == null || state.running ? null : _solve,
              const SingleActivator(LogicalKeyboardKey.f5),
            ),
            Command(
              s('check'),
              state.model == null || state.running
                  ? null
                  : () => _solve(checkOnly: true),
              const SingleActivator(LogicalKeyboardKey.f7),
            ),
            Command(
              s('stop'),
              state.running && !state.cancelling ? state.cancel : null,
              const SingleActivator(LogicalKeyboardKey.f6),
            ),
          ],
        ],
      ),
      (
        s('menu.help'),
        [
          [
            Command(
              s('help'),
              _openHelp,
              const SingleActivator(LogicalKeyboardKey.f1),
            ),
            if (_manual case final open?) Command(s('manual'), open),
          ],
          if (!_systemMenu)
            [Command(s('about'), () => showAbout(context, state))],
        ],
      ),
    ];
  }

  PlatformMenuItem _platformItem(Command c) => c.sub == null
      ? PlatformMenuItem(
          label: c.chosen == true ? '✓ ${c.label}' : c.label,
          shortcut: c.shortcut,
          onSelected: c.action,
        )
      : PlatformMenu(
          label: c.label,
          menus: [
            for (final g in c.sub!)
              PlatformMenuItemGroup(
                members: [for (final x in g) _platformItem(x)],
              ),
          ],
        );

  Widget _menuItem(Command c) => c.sub == null
      ? MenuItemButton(
          onPressed: c.action,
          // an icon, the fonts of the web version have no ✓
          leadingIcon: c.chosen == null
              ? null
              : SizedBox(
                  width: 18,
                  child: c.chosen!
                      ? Icon(Icons.check, size: 17, color: Ui.accent)
                      : null,
                ),
          // the fonts of the web version have no ⌘ and ⇧
          shortcut: _mac && kIsWeb ? null : c.shortcut,
          trailingIcon: switch (c.shortcut) {
            final k? when _mac && kIsWeb => Text(
              [
                if (k.control) 'Ctrl',
                if (k.meta) 'Cmd',
                if (k.shift) 'Shift',
                if (k.alt) 'Option',
                k.trigger.keyLabel,
              ].join('+'),
              style: TextStyle(
                fontSize: 12,
                color: c.action == null ? Ui.faint : Ui.textSecondary,
              ),
            ),
            _ => null,
          },
          child: Text(c.label),
        )
      : SubmenuButton(
          menuChildren: [
            for (final (i, g) in c.sub!.indexed) ...[
              if (i > 0) const Divider(),
              for (final x in g) _menuItem(x),
            ],
          ],
          child: Text(c.label),
        );

  Command get _settings => Command(
    s('settings.menu'),
    () => showSettings(context, state),
    _key(LogicalKeyboardKey.comma),
  );

  List<Command> get _languages => [
    for (final l in supportedLanguages)
      Command(
        languageNames[l]!,
        () => state.setLanguage(l),
        null,
        const [],
        l == s.language,
      ),
  ];

  /// the language of the app at one click: its code and a menu
  Widget _languageButton() => MenuAnchor(
    builder: (context, menu, _) => Tooltip(
      message: s('settings.language'),
      child: TextButton.icon(
        style: TextButton.styleFrom(
          foregroundColor: Ui.text,
          textStyle: Ui.menuText,
          padding: const EdgeInsets.symmetric(horizontal: 8),
        ),
        icon: const Icon(Icons.language, size: 18),
        label: Text(s.language.toUpperCase()),
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
      ),
    ),
    menuChildren: [for (final c in _languages) _menuItem(c)],
  );

  Widget _withMenus(Widget child) {
    final menus = _menus();
    // on macOS the menu bar of the system handles its shortcuts itself
    final keys = {
      for (final (_, groups) in menus)
        for (final c in groups.expand((g) => g))
          if (c.action != null)
            for (final k in [if (!_systemMenu) ?c.shortcut, ...c.more])
              k: c.action!,
    };
    if (_systemMenu) {
      return PlatformMenuBar(
        menus: [
          PlatformMenu(
            label: appName,
            menus: [
              PlatformMenuItemGroup(
                members: [
                  PlatformMenuItem(
                    label: s('about'),
                    onSelected: () => showAbout(context, state),
                  ),
                ],
              ),
              PlatformMenuItemGroup(members: [_platformItem(_settings)]),
              const PlatformMenuItemGroup(
                members: [
                  PlatformProvidedMenuItem(
                    type: PlatformProvidedMenuItemType.hide,
                  ),
                  PlatformProvidedMenuItem(
                    type: PlatformProvidedMenuItemType.hideOtherApplications,
                  ),
                  PlatformProvidedMenuItem(
                    type: PlatformProvidedMenuItemType.showAllApplications,
                  ),
                ],
              ),
              const PlatformProvidedMenuItem(
                type: PlatformProvidedMenuItemType.quit,
              ),
            ],
          ),
          for (final (label, groups) in menus)
            PlatformMenu(
              label: label,
              menus: [
                for (final g in groups)
                  PlatformMenuItemGroup(
                    members: [for (final c in g) _platformItem(c)],
                  ),
              ],
            ),
        ],
        child: CallbackShortcuts(
          bindings: keys,
          child: Focus(autofocus: true, focusNode: _window, child: child),
        ),
      );
    }
    return CallbackShortcuts(
      bindings: keys,
      child: Column(
        children: [
          // set off from the toolbar: another shade and a line
          DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: Ui.border)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: MenuBar(
                    style: MenuStyle(
                      elevation: WidgetStatePropertyAll(0),
                      backgroundColor: WidgetStatePropertyAll(Ui.menuBar),
                      shape: WidgetStatePropertyAll(RoundedRectangleBorder()),
                      minimumSize: WidgetStatePropertyAll(Size.zero),
                      padding: WidgetStatePropertyAll(
                        EdgeInsets.symmetric(horizontal: 4),
                      ),
                    ),
                    children: [
                      for (final (label, groups) in menus)
                        SubmenuButton(
                          menuChildren: [
                            for (final (i, g) in groups.indexed) ...[
                              if (i > 0) const Divider(),
                              for (final c in g) _menuItem(c),
                            ],
                          ],
                          child: Text(label),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // the keys work from the start, in the browser F5 would load the page again
          Expanded(
            child: Focus(autofocus: true, focusNode: _window, child: child),
          ),
        ],
      ),
    );
  }

  //*********** window ************

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: state,
    builder: (context, _) => _withMenus(
      Scaffold(
        bottomNavigationBar: state.pageServer == null
            ? null
            : LegalBar(state.strings),
        body: state.directory == null
            ? _welcome()
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _bar(),
                  const Divider(),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, size) {
                        final side = state
                            .size('sidebar', 230)
                            .clamp(140.0, size.maxWidth * 0.5);
                        final low = state
                            .size('results', 280)
                            .clamp(90.0, max<double>(90, size.maxHeight - 200));
                        final full = state.fullResults;
                        final alone = state.fullDocument && _hasDocument;
                        return Row(
                          children: [
                            if (state.sidebar) ...[
                              SizedBox(
                                width: side,
                                child: Sidebar(
                                  state: state,
                                  onOpen: _open,
                                  onDelete: state.running ? null : _delete,
                                ),
                              ),
                              Splitter(
                                Axis.vertical,
                                size: side,
                                onMove: (d) => state.setSize('sidebar', d),
                                onReset: () => state.setSize('sidebar', 230),
                              ),
                            ],
                            Expanded(
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  // hidden below the results it keeps its place in the text
                                  Offstage(
                                    offstage: full,
                                    child: ExcludeFocus(
                                      excluding: full,
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          Expanded(child: _document()),
                                          if (!alone) ...[
                                            Splitter(
                                              Axis.horizontal,
                                              size: low,
                                              after: true,
                                              onMove: (d) =>
                                                  state.setSize('results', d),
                                              onReset: () =>
                                                  state.setSize('results', 280),
                                            ),
                                            SizedBox(height: low),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    left: 0,
                                    right: 0,
                                    bottom: 0,
                                    height: full ? size.maxHeight : low,
                                    child: Offstage(
                                      offstage: alone,
                                      child: ExcludeFocus(
                                        excluding: alone,
                                        child: ResultsPanel(
                                          state: state,
                                          onFull: _toggleResults,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
      ),
    ),
  );

  /// entries of "…" in the toolbar
  List<List<Command>> _more() {
    final system = widget.system;
    return [
      [
        Command(s('file.openFolder'), _openFolder),
        if (_recentMenu() case final m when m.isNotEmpty)
          Command.menu(s('project.recent'), m),
        Command(s('file.saveAs'), state.currentFile == null ? null : _saveAs),
        Command(s('file.saveAll'), _canSaveAll ? _saveAll : null),
        Command(s('delete.menu'), _deleteCurrent),
        if (system != null)
          Command(s('window.new'), () => _try(system.newWindow)),
      ],
      [
        Command(
          s('check'),
          state.model == null || state.running
              ? null
              : () => _solve(checkOnly: true),
        ),
      ],
      [
        Command.menu(s('settings.language'), [_languages]),
        Command(s('help'), _openHelp),
        Command(s('about'), () => showAbout(context, state)),
      ],
    ];
  }

  Widget _bar() => LayoutBuilder(
    builder: (context, size) {
      final compact = size.maxWidth < 1110; // icons without text
      Widget tool(IconData icon, String label, VoidCallback? f) => compact
          ? IconButton(tooltip: label, icon: Icon(icon, size: 19), onPressed: f)
          : TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: Ui.text,
                textStyle: Ui.menuText,
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              icon: Icon(icon, size: 18),
              label: Text(label),
              onPressed: f,
            );
      const separator = SizedBox(height: 26, child: VerticalDivider(width: 14));
      final unsaved =
          state.untitled ||
          state.bundle != null && state.pending.isNotEmpty ||
          state.isDirty(state.currentFile?.name ?? '') ||
          state.isDirty(_book?.name ?? '');
      return Container(
        height: 50,
        color: Ui.surface,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            const Logo(30),
            const SizedBox(width: 5),
            IconButton(
              tooltip: s(
                state.sidebar ? 'view.hideSidebar' : 'view.showSidebar',
              ),
              // the icon of the font has the bar at the right
              icon: Transform.flip(
                flipX: true,
                child: Icon(
                  Icons.view_sidebar_outlined,
                  size: 20,
                  color: state.sidebar ? Ui.accent : Ui.textSecondary,
                ),
              ),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 30, height: 34),
              onPressed: state.toggleSidebar,
            ),
            const SizedBox(width: 3),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: ((size.maxWidth - (compact ? 730 : 990)) * 0.6).clamp(
                  50,
                  260,
                ),
              ),
              child: PopupMenuButton<VoidCallback>(
                tooltip: state.untitled
                    ? ''
                    : state.bundlePath ?? state.directory!,
                onSelected: (f) => f(),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: _openFolder,
                    height: Ui.menuItem,
                    child: Text(s('file.openFolder')),
                  ),
                  PopupMenuItem(
                    value: _openModel,
                    height: Ui.menuItem,
                    child: Text(s('file.open')),
                  ),
                  if (state.recent.any((r) => r != state.directory)) ...[
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      enabled: false,
                      height: 30,
                      child: Text(
                        s(
                          state.store == null
                              ? 'recent.projects'
                              : 'web.projects',
                        ).toUpperCase(),
                        style: Ui.sectionLabel,
                      ),
                    ),
                  ],
                  for (final r in state.recent.where(
                    (r) => r != state.directory,
                  ))
                    PopupMenuItem(
                      value: () => _openRecent(r),
                      height: Ui.menuItem,
                      child: Tooltip(message: r, child: Text(p.basename(r))),
                    ),
                ],
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    Icon(
                      state.bundle == null
                          ? Icons.folder_outlined
                          : Icons.inventory_2_outlined,
                      size: 18,
                      color: Ui.textSecondary,
                    ),
                    Flexible(
                      child: Text(
                        state.projectName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Icon(Icons.expand_more, size: 17, color: Ui.textSecondary),
                  ],
                ),
              ),
            ),
            separator,
            tool(Icons.note_add_outlined, s('file.newShort'), _newModel),
            tool(Icons.folder_open_outlined, s('open'), _openModel),
            tool(
              Icons.save_outlined,
              s('file.save'),
              unsaved ? _saveCurrent : null,
            ),
            MenuAnchor(
              builder: (context, menu, _) => IconButton(
                tooltip: s('more'),
                icon: const Icon(Icons.more_horiz, size: 20),
                onPressed: () => menu.isOpen ? menu.close() : menu.open(),
              ),
              menuChildren: [
                for (final (i, g) in _more().indexed) ...[
                  if (i > 0) const Divider(),
                  for (final c in g) _menuItem(c),
                ],
              ],
            ),
            separator,
            if (state.solvers.isNotEmpty)
              Choice<String?>(
                value: state.solver,
                tooltip: s('solver.choose'),
                items: {
                  null: s('solver.model'),
                  for (final x in state.solvers) x: x,
                },
                onChanged: (v) => state.solver = v,
              ),
            if (state.solvers.isNotEmpty) const SizedBox(width: 8),
            if (state.running)
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: Ui.error,
                  foregroundColor: Ui.onAccent,
                ),
                onPressed: state.cancelling ? null : state.cancel,
                icon: const Icon(Icons.stop, size: 18),
                label: Text(s('stop')),
              )
            else
              FilledButton.icon(
                onPressed: state.model == null ? null : _solve,
                icon: const Icon(Icons.play_arrow, size: 18),
                label: Text(s('solve')),
              ),
            const SizedBox(width: 10),
            // the model that is solved
            Expanded(
              child: state.model == null
                  ? const SizedBox()
                  : Align(
                      alignment: Alignment.centerLeft,
                      child: Tooltip(
                        message: s('model.current'),
                        child: Text(
                          state.model!,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: Ui.textSecondary),
                        ),
                      ),
                    ),
            ),
            if (size.maxWidth >= 780) _languageButton(), // else in the menu
            IconButton(
              onPressed: _settings.action,
              tooltip: s('settings'),
              icon: const Icon(Icons.settings_outlined, size: 19),
            ),
            if (size.maxWidth >= 700) // else in the menu
              IconButton(
                onPressed: _openHelp,
                tooltip: s('help'),
                icon: const Icon(Icons.help_outline, size: 19),
              ),
          ],
        ),
      );
    },
  );

  Widget _document() {
    if (state.currentBook case final b?) {
      return ColoredBox(
        color: Ui.surface,
        child: ListenableBuilder(
          listenable: b,
          builder: (context, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _title(b.name, b.dirty),
              const Divider(),
              ?_outsideNote(),
              Expanded(
                child: SheetView(key: ObjectKey(b), file: b, strings: s),
              ),
            ],
          ),
        ),
      );
    }
    final d = state.current;
    if (d == null) {
      return Center(
        child: Text(
          s(state.models.isEmpty ? 'project.empty' : 'project.choose'),
          style: Ui.small,
        ),
      );
    }
    return ColoredBox(
      color: Ui.surface,
      child: ListenableBuilder(
        listenable: d,
        builder: (context, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _title(
              d.name,
              d.dirty,
              d.kind == FileKind.data || d.kind == FileKind.xls
                  ? Segments(
                      values: {
                        'table': s(
                          d.kind == FileKind.xls ? 'view.form' : 'view.table',
                        ),
                        'text': s('view.text'),
                      },
                      value: d.table ? 'table' : 'text',
                      onChanged: (v) => d.setTable(v == 'table'),
                    )
                  : null,
            ),
            const Divider(),
            ?_outsideNote(),
            Expanded(
              child: d.table && d.kind == FileKind.xls
                  ? XlsView(
                      key: ObjectKey(d),
                      state: state,
                      document: d,
                      onNewBook: _newBook,
                      onLoadBook: _loadBook,
                    )
                  : d.table
                  ? CallbackShortcuts(
                      bindings: {
                        _key(LogicalKeyboardKey.keyZ): d.editor.undo,
                        _key(LogicalKeyboardKey.keyZ, shift: true):
                            d.editor.redo,
                      },
                      child: DataView(
                        key: ObjectKey(d),
                        document: d,
                        state: state,
                      ),
                    )
                  : EditorView(state: state, document: d),
            ),
          ],
        ),
      ),
    );
  }

  Widget _title(String name, bool dirty, [Widget? right]) => Container(
    height: 40,
    padding: const EdgeInsets.only(left: 14, right: 4),
    child: Row(
      children: [
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onDoubleTap: _toggleDocument,
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    name,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                if (dirty)
                  Padding(
                    padding: EdgeInsets.only(left: 7),
                    child: Icon(Icons.circle, size: 7, color: Ui.accent),
                  ),
              ],
            ),
          ),
        ),
        ?right,
        const SizedBox(width: 4),
        FullButton(
          full: state.fullDocument,
          tooltip: s(
            state.fullDocument ? 'view.halfDocument' : 'view.fullDocument',
          ),
          onPressed: _toggleDocument,
        ),
      ],
    ),
  );

  Widget _welcome() => Center(
    child: SizedBox(
      width: 600,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            spacing: 14,
            children: [
              const Logo(48),
              const Expanded(
                child: Text(
                  appName,
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.w600),
                ),
              ),
              _languageButton(),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            s(state.store == null ? 'welcome' : 'web.welcome'),
            style: TextStyle(color: Ui.textSecondary),
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton(onPressed: _openModel, child: Text(s('file.open'))),
              OutlinedButton(
                onPressed: _openFolder,
                child: Text(s('file.openFolder')),
              ),
              OutlinedButton(
                onPressed: _newModel,
                child: Text(s('file.newModel')),
              ),
              if (state.store != null)
                OutlinedButton(
                  onPressed: _openExample,
                  child: Text(s('web.example')),
                ),
            ],
          ),
          const SizedBox(height: 22),
          if (state.recentFiles.isNotEmpty) ...[
            Text(s('recent.files').toUpperCase(), style: Ui.sectionLabel),
            const SizedBox(height: 4),
            for (final f in state.recentFiles.take(6))
              _recent(f.name, f.directory, () => _openRecentFile(f)),
            const SizedBox(height: 14),
          ],
          if (state.recent.isNotEmpty) ...[
            Text(
              s(
                state.store == null ? 'recent.projects' : 'web.projects',
              ).toUpperCase(),
              style: Ui.sectionLabel,
            ),
            const SizedBox(height: 4),
            for (final r in state.recent.take(6))
              _recent(
                p.basename(r),
                state.store == null ? p.dirname(r) : '',
                () => _openRecent(r),
              ),
          ],
        ],
      ),
    ),
  );

  Widget _recent(String name, String place, VoidCallback onTap) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Text(name, style: TextStyle(color: Ui.accent)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              place,
              overflow: TextOverflow.ellipsis,
              style: Ui.small,
            ),
          ),
        ],
      ),
    ),
  );
}
