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

import '../app_state.dart';
import '../backend/archive.dart';
import '../backend/backend.dart';
import '../backend/browser.dart';
import '../backend/bundle.dart';
import '../backend/system.dart';
import '../document.dart';
import '../i18n/strings.dart';
import '../model/cmpl_model.dart';
import '../xls/xlsdata.dart';
import 'about.dart';
import 'data_view.dart';
import 'dialogs.dart';
import 'editor_view.dart';
import 'print.dart';
import 'results_panel.dart';
import 'settings_dialog.dart';
import 'sheet_view.dart';
import 'sidebar.dart';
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
  const Command(this.label, this.action, [this.shortcut, this.more = const []])
    : sub = null;
  const Command.menu(this.label, this.sub)
    : action = null,
      shortcut = null,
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
  bool get _mac => defaultTargetPlatform == TargetPlatform.macOS;
  bool get _systemMenu => _mac && !kIsWeb;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: _refresh,
      onExitRequested: () async =>
          await leave() ? AppExitResponse.exit : AppExitResponse.cancel,
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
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

  /// before the project is left: question about unsaved changes, end of the computation; false: stay
  Future<bool> leave() async {
    final names = state.unsaved.map((d) => d.name).join('\n');
    if (names.isNotEmpty) {
      final save = await ask(
        context,
        s('unsaved.title'),
        '${s('unsaved.text')}\n\n$names',
        [(s('unsaved.discard'), false), (s('unsaved.save'), true)],
      );
      if (save == null) return false;
      if (save) {
        await _save(state.unsaved);
        if (state.unsaved.isNotEmpty) return false;
      }
    }
    await state.cancel();
    return true;
  }

  Future<void> openPath(String path) => _try(() async {
    final file = kindOfFile(path) == FileKind.model;
    await state.openProject(
      file ? p.dirname(path) : path,
      file: file ? p.basename(path) : null,
    );
  });

  Future<void> _openFolder() async {
    if (!await leave()) return;
    final dir = await getDirectoryPath(confirmButtonText: s('open'));
    if (dir != null) await openPath(dir);
  }

  Future<void> _openModel() async {
    if (!await leave()) return;
    final f = await openFile(
      acceptedTypeGroups: [
        const XTypeGroup(label: 'CMPL', extensions: ['cmpl']),
      ],
    );
    if (f != null) await openPath(f.path);
  }

  //*********** projects of the browser ************

  /// files chosen by the user, those of a ZIP file unpacked; null: none
  Future<(String, Map<String, Uint8List>)?> _pick() async {
    final list = await openFiles(
      acceptedTypeGroups: [
        const XTypeGroup(
          label: 'CMPL',
          extensions: ['cmpl', 'cdat', 'xdat', 'xlsx', 'zip'],
        ),
      ],
    );
    if (list.isEmpty) return null;
    final result = <String, Uint8List>{};
    for (final f in list) {
      final bytes = await f.readAsBytes();
      if (p.extension(f.name).toLowerCase() == '.zip') {
        result.addAll(unzip(bytes));
      } else {
        result[f.name] = bytes;
      }
    }
    if (result.keys.every((n) => kindOfFile(n) == FileKind.other)) {
      if (mounted) showNote(context, s('web.noFiles'));
      return null;
    }
    final zip = list.where((f) => f.name.toLowerCase().endsWith('.zip'));
    final models = result.keys.where((n) => kindOfFile(n) == FileKind.model);
    final first =
        zip.firstOrNull?.name ?? models.firstOrNull ?? result.keys.first;
    return (p.basenameWithoutExtension(first), result);
  }

  /// "Open" in the browser: a new project with the chosen files
  Future<void> _openFiles() async {
    if (!await leave()) return;
    await _try(() async {
      if (await _pick() case (final name, final list)?) {
        // those of a folder of the model may be chosen without it
        list.addAll(
          await findLacking(list, [
            for (final e in list.entries)
              FolderFile(e.key, () async => e.value),
          ]),
        );
        await state.createProject(name, list);
        await _askLacking();
      }
    });
  }

  /// "Open folder" in the browser: the files directly in it and all others the models name
  Future<void> _openFolderFiles() async {
    if (!await leave()) return;
    await _try(() async {
      final chosen = await pickFolder();
      if (chosen == null) return;
      final (name, source) = chosen;
      final list = {
        for (final f in source)
          if (!f.name.contains('/') && kindOfFile(f.name) != FileKind.other)
            f.name: await f.read(),
      };
      if (list.isEmpty) {
        if (mounted) showNote(context, s('web.noFiles'));
        return;
      }
      list.addAll(await findLacking(list, source));
      await state.createProject(name, list);
      await _askLacking();
    });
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
        '${lacking.join('\n')}\n\n${s('web.lackingText')}',
        [
          (s('web.later'), null),
          (s('web.chooseFiles'), false),
          (s('web.chooseFolder'), true),
        ],
      );
      if (folder == null) return;
      final List<FolderFile> source;
      if (folder) {
        source = (await pickFolder())?.$2 ?? const [];
      } else {
        final chosen = await _pick();
        source = [
          for (final e in (chosen?.$2 ?? const <String, Uint8List>{}).entries)
            FolderFile(e.key, () async => e.value),
        ];
      }
      if (source.isEmpty) continue; // cancelled
      final found = await findLacking(files, source);
      if (found.isNotEmpty) {
        await state.addFiles(found);
      } else if (mounted) {
        showNote(context, s('web.notFound'));
      }
    }
  }

  Future<void> _addFiles() => _try(() async {
    final chosen = await _pick();
    if (chosen == null) return;
    final list = chosen.$2, dir = state.directory!;
    final old = [
      for (final n in list.keys)
        if (await state.files.exists(dir, n)) n,
    ];
    if (old.isNotEmpty) {
      if (!mounted) return;
      final ok = await ask(
        context,
        s('web.add'),
        '${s('web.replace')}\n\n${old.join('\n')}',
        [(s('cancel'), false), (s('web.replaceYes'), true)],
      );
      if (ok != true) return;
    }
    await state.addFiles(list);
    await _askLacking();
  });

  Future<void> _newProject() async {
    if (!await leave() || !mounted) return;
    final v = await askValues(context, s, s('web.new'), [s('web.name')]);
    if (v == null) return;
    await _try(
      () => state.createProject(v.single, {
        '${v.single.replaceAll(RegExp(r'[/\\:*?"<>|]'), ' ').trim()}.cmpl': utf8
            .encode(_emptyModel),
      }),
    );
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

  void _download() {
    final d = state.currentFile!;
    _try(() async {
      await state.save(d); // the file as it is on the screen
      download(
        p.basename(d.name),
        await state.files.readBytes(state.directory!, d.name),
      );
    });
  }

  void _downloadAll() => _try(() async {
    await state.saveAll();
    download(
      '${state.projectName}.zip',
      zip(await state.store!.all(state.directory!)),
    );
  });

  Future<void> _delete({required bool project}) async {
    final ok = await ask(
      context,
      project ? state.projectName : state.currentFile!.name,
      s(project ? 'web.deleteProjectText' : 'web.deleteFileText'),
      [(s('cancel'), false), (s('web.delete'), true)],
    );
    if (ok != true) return;
    await _try(
      project
          ? state.deleteProject
          : () => state.deleteFile(state.currentFile!.name),
    );
  }

  List<Command> get _storeCommands => [
    Command(s('web.add'), state.directory == null ? null : _addFiles),
    Command(s('web.download'), state.currentFile == null ? null : _download),
    Command(
      s('web.downloadAll'),
      state.directory == null ? null : _downloadAll,
    ),
  ];

  List<Command> get _deleteCommands => [
    Command(
      s('web.deleteFile'),
      state.currentFile == null ? null : () => _delete(project: false),
    ),
    Command(
      s('web.deleteProject'),
      state.directory == null ? null : () => _delete(project: true),
    ),
  ];

  /// Computes the model. On a server the API key is asked for, if there is none or the server does not accept it.
  Future<void> _solve({bool checkOnly = false}) async {
    if (state.onServer && state.apiKey.isEmpty && !await _askKey()) return;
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
        s(kIsWeb ? 'key.text' : 'key.textApp'),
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
    if (!await state.recentExists(f)) {
      throw BackendException('recentMissing', {
        'name': p.join(f.directory, f.name),
      });
    }
    if (f.directory == state.directory) {
      await state.open(f.name);
    } else if (await leave()) {
      await state.openProject(f.directory, file: f.name);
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

  Future<void> _newFile() async {
    final v = await askValues(context, s, s('file.new'), [s('file.name')]);
    if (v == null) return;
    var name = v.single;
    if (p.extension(name).isEmpty) name = '$name.cmpl';
    if (name.contains(RegExp(r'[/\\:*?"<>|]')) || name.startsWith('.')) {
      if (mounted) showNote(context, s('file.badName'));
      return;
    }
    await _try(
      () => state.createFile(
        name,
        kindOfFile(name) == FileKind.model ? _emptyModel : _template(name),
      ),
    );
  }

  static const _emptyModel = 'par:\n\nvar:\n\nobj:\n\ncon:\n';

  String _template(String name) => kindOfFile(name) == FileKind.xls
      ? 'source\nfile < ${state.excelFiles.firstOrNull ?? 'daten.xlsx'} >\n\ninput\n\noutput\n'
      : '';

  /// saves [list], after a question if Excel has one of the files open
  Future<void> _save(List<OpenFile> list) => _try(() async {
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
    for (final d in list) {
      await state.save(d);
    }
  });

  void _saveCurrent() {
    final d = state.currentFile, b = _book;
    if (d != null) _save([d, if (b != null && b != d && b.dirty) b]);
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
    if (!state.missing.contains(name)) {
      await state.open(name);
      return;
    }
    final web = state.store != null, excel = kindOfFile(name) == FileKind.excel;
    if (web && excel) return _askLacking();
    if (excel) {
      throw XlsDataException('xls.noFile', {'name': name});
    }
    final create = await ask(context, name, s('file.createText'), [
      (s('cancel'), false),
      (s('create'), true),
      if (web) (s('web.load'), false),
    ]);
    if (create == null) return;
    if (create) {
      await state.createFile(name, _template(name));
    } else if (web) {
      await _askLacking();
    }
  });

  Future<void> _goToLine() async {
    final d = state.currentBook == null ? state.current : null;
    if (d == null) return;
    final v = await askValues(context, s, s('edit.goToLine'), [s('edit.line')]);
    final n = int.tryParse(v?.single ?? '');
    if (n == null) return;
    d.table = false;
    d.goToLater(n);
  }

  Future<void> _openManual() async {
    final ok = await widget.system!.openManual();
    if (!ok && mounted) showNote(context, s('manual.missing'));
  }

  //*********** menus ************

  SingleActivator _key(LogicalKeyboardKey k, {bool shift = false}) =>
      SingleActivator(k, meta: _mac, control: !_mac, shift: shift);

  List<(String, List<List<Command>>)> _menus() {
    final d = state.currentBook == null ? state.current : null;
    final book = _book;
    final project = state.directory != null;
    final system = widget.system, web = state.store != null;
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
            if (web) ...[
              Command(s('web.open'), _openFiles, _key(LogicalKeyboardKey.keyO)),
              Command(
                s('web.openFolder'),
                _openFolderFiles,
                _key(LogicalKeyboardKey.keyO, shift: true),
              ),
              Command(s('web.new'), _newProject),
            ] else ...[
              Command(
                s('project.openFolder'),
                _openFolder,
                _key(LogicalKeyboardKey.keyO),
              ),
              Command(
                s('project.openModel'),
                _openModel,
                _key(LogicalKeyboardKey.keyO, shift: true),
              ),
            ],
            if (_recentMenu() case final m when m.isNotEmpty)
              Command.menu(s('project.recent'), m),
            Command(
              s('file.new'),
              project ? _newFile : null,
              _key(LogicalKeyboardKey.keyN),
            ),
          ],
          [
            Command(
              s('file.save'),
              state.currentFile == null ? null : _saveCurrent,
              _key(LogicalKeyboardKey.keyS),
            ),
            Command(
              s('file.saveAll'),
              state.unsaved.isEmpty ? null : () => _save(state.unsaved),
              _key(LogicalKeyboardKey.keyS, shift: true),
            ),
            Command(
              s('file.print'),
              d == null ? null : () => _try(() => printText(d.name, d.text)),
              _key(LogicalKeyboardKey.keyP),
            ),
          ],
          if (web) ...[_storeCommands, _deleteCommands],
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
            for (final m in ThemeMode.values)
              Command(
                '${m == state.look ? '✓ ' : ''}${s('look.${m.name}')}',
                () => state.setLook(m),
              ),
          ],
          [
            for (final l in supportedLanguages)
              Command(
                '${l == s.language ? '✓ ' : ''}${languageNames[l]}',
                () => state.setLanguage(l),
              ),
          ],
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
          if (system?.openShell case final Future<void> Function() shell)
            [Command('CmplShell', () => _try(shell))],
        ],
      ),
      (
        s('menu.help'),
        [
          if (system != null) [Command(s('manual'), () => _try(_openManual))],
          if (!_systemMenu)
            [Command(s('about'), () => showAbout(context, state))],
        ],
      ),
    ];
  }

  PlatformMenuItem _platformItem(Command c) => c.sub == null
      ? PlatformMenuItem(
          label: c.label,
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
              style: TextStyle(fontSize: 12, color: Ui.textSecondary),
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
          child: Focus(autofocus: true, child: child),
        ),
      );
    }
    return CallbackShortcuts(
      bindings: keys,
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: MenuBar(
                  style: MenuStyle(
                    elevation: WidgetStatePropertyAll(0),
                    backgroundColor: WidgetStatePropertyAll(Ui.surface),
                    shape: WidgetStatePropertyAll(RoundedRectangleBorder()),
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
          // the keys work from the start, in the browser F5 would load the page again
          Expanded(child: Focus(autofocus: true, child: child)),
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
                        return Row(
                          children: [
                            SizedBox(
                              width: side,
                              child: Sidebar(
                                state: state,
                                onOpen: _open,
                                onNew: _newFile,
                              ),
                            ),
                            _Splitter(
                              Axis.vertical,
                              (d) => state.setSize('sidebar', side + d),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(child: _document()),
                                  _Splitter(
                                    Axis.horizontal,
                                    (d) => state.setSize('results', low - d),
                                  ),
                                  SizedBox(
                                    height: low,
                                    child: ResultsPanel(state: state),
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
    final system = widget.system, web = state.store != null;
    return [
      [
        if (web) ...[
          Command(s('web.openFolder'), _openFolderFiles),
          Command(s('web.new'), _newProject),
        ] else
          Command(s('project.openFolder'), _openFolder),
        if (_recentMenu() case final m when m.isNotEmpty)
          Command.menu(s('project.recent'), m),
        Command(
          s('file.saveAll'),
          state.unsaved.isEmpty ? null : () => _save(state.unsaved),
        ),
        if (system != null)
          Command(s('window.new'), () => _try(system.newWindow)),
      ],
      if (web) ...[_storeCommands, _deleteCommands],
      [
        Command(
          s('check'),
          state.model == null || state.running
              ? null
              : () => _solve(checkOnly: true),
        ),
        if (system?.openShell case final Future<void> Function() shell)
          Command('CmplShell', () => _try(shell)),
      ],
      [Command(s('about'), () => showAbout(context, state))],
    ];
  }

  Widget _bar() => LayoutBuilder(
    builder: (context, size) {
      final compact = size.maxWidth < 1000; // icons without text
      Widget tool(IconData icon, String label, VoidCallback? f) => compact
          ? IconButton(tooltip: label, icon: Icon(icon, size: 19), onPressed: f)
          : TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: Ui.text,
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              icon: Icon(icon, size: 18),
              label: Text(label),
              onPressed: f,
            );
      const separator = SizedBox(height: 26, child: VerticalDivider(width: 14));
      final unsaved =
          (state.currentFile?.dirty ?? false) || (_book?.dirty ?? false);
      return Container(
        height: 50,
        color: Ui.surface,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            const Logo(30),
            const SizedBox(width: 10),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: ((size.maxWidth - (compact ? 580 : 800)) * 0.6).clamp(
                  50,
                  260,
                ),
              ),
              child: PopupMenuButton<VoidCallback>(
                tooltip: state.directory!,
                onSelected: (f) => f(),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: _openFolder,
                    height: 36,
                    child: Text(s('project.openFolder')),
                  ),
                  PopupMenuItem(
                    value: _openModel,
                    height: 36,
                    child: Text(s('project.openModel')),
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
                      height: 36,
                      child: Tooltip(message: r, child: Text(p.basename(r))),
                    ),
                ],
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    Icon(
                      Icons.folder_outlined,
                      size: 18,
                      color: Ui.textSecondary,
                    ),
                    Flexible(
                      child: Text(
                        state.projectName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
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
            tool(Icons.note_add_outlined, s('file.newShort'), _newFile),
            tool(
              Icons.folder_open_outlined,
              s('open'),
              state.store == null ? _openModel : _openFiles,
            ),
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
            IconButton(
              onPressed: _settings.action,
              tooltip: s('settings'),
              icon: const Icon(Icons.settings_outlined, size: 19),
            ),
            if (widget.system != null)
              IconButton(
                onPressed: () => _try(_openManual),
                tooltip: s('manual'),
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
            Expanded(
              child: d.table && d.kind == FileKind.xls
                  ? XlsView(key: ObjectKey(d), state: state, document: d)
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
                        strings: s,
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
    padding: const EdgeInsets.symmetric(horizontal: 14),
    child: Row(
      children: [
        Expanded(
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
        ?right,
      ],
    ),
  );

  Widget _welcome() => Center(
    child: SizedBox(
      width: 460,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            spacing: 14,
            children: [
              Logo(48),
              Text(
                appName,
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            s(state.store == null ? 'welcome' : 'web.welcome'),
            style: TextStyle(color: Ui.textSecondary),
          ),
          const SizedBox(height: 18),
          Row(
            spacing: 10,
            children: state.store != null
                ? [
                    FilledButton(
                      onPressed: _openFiles,
                      child: Text(s('web.open')),
                    ),
                    OutlinedButton(
                      onPressed: _openFolderFiles,
                      child: Text(s('web.openFolder')),
                    ),
                    OutlinedButton(
                      onPressed: _newProject,
                      child: Text(s('web.new')),
                    ),
                    OutlinedButton(
                      onPressed: _openExample,
                      child: Text(s('web.example')),
                    ),
                  ]
                : [
                    FilledButton(
                      onPressed: _openFolder,
                      child: Text(s('project.openFolder')),
                    ),
                    OutlinedButton(
                      onPressed: _openModel,
                      child: Text(s('project.openModel')),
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

/// line between two areas that can be moved
class _Splitter extends StatelessWidget {
  final Axis axis;
  final ValueChanged<double> onMove;
  const _Splitter(this.axis, this.onMove);

  @override
  Widget build(BuildContext context) {
    final v = axis == Axis.vertical;
    return MouseRegion(
      cursor: v
          ? SystemMouseCursors.resizeColumn
          : SystemMouseCursors.resizeRow,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanUpdate: (d) => onMove(v ? d.delta.dx : d.delta.dy),
        child: SizedBox(
          width: v ? 5 : null,
          height: v ? null : 5,
          child: Center(
            child: Container(
              width: v ? 1 : null,
              height: v ? null : 1,
              color: Ui.border,
            ),
          ),
        ),
      ),
    );
  }
}
