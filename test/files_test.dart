import 'dart:io';

import 'package:cmpl_ide/app_state.dart';
import 'package:cmpl_ide/backend/archive.dart';
import 'package:cmpl_ide/backend/backend_local_io.dart';
import 'package:cmpl_ide/backend/files_io.dart';
import 'package:cmpl_ide/model/cmpl_model.dart';
import 'package:cmpl_ide/ui/main_screen.dart';
import 'package:cmpl_ide/ui/studio_app.dart';
import 'package:cmpl_ide/xls/new_book.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

/// answers in place of the panels of the system
class Panels extends FileSelectorPlatform {
  String? open, folder, save;
  SaveDialogOptions? asked;

  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => open == null ? null : XFile(open!);

  @override
  Future<String?> getDirectoryPathWithOptions(
    FileDialogOptions options,
  ) async => folder;

  @override
  Future<String?> getDirectoryPath({
    String? initialDirectory,
    String? confirmButtonText,
  }) async => folder;

  @override
  Future<FileSaveLocation?> getSaveLocation({
    List<XTypeGroup>? acceptedTypeGroups,
    SaveDialogOptions options = const SaveDialogOptions(),
  }) async {
    asked = options;
    return save == null ? null : FileSaveLocation(save!);
  }
}

/// Opening, creating and copying models in the window.
void main() {
  late Directory dir, other;
  late AppState state;
  final panels = Panels();
  final screen = GlobalKey<MainScreenState>();

  const model = 'var:\n x: real[0..n];\nobj:\n x -> max;\n';
  String read(Directory d, String name) =>
      File(p.join(d.path, name)).readAsStringSync();
  void write(Directory d, String name, String text) =>
      File(p.join(d.path, name)).writeAsStringSync(text);
  List<String> names(Directory d) =>
      [for (final f in d.listSync()) p.basename(f.path)]..sort();
  List<String> shown() => [
    for (final m in state.models) ...[m.name, ...m.shown],
  ];

  setUp(() {
    FileSelectorPlatform.instance = panels;
    panels
      ..open = null
      ..folder = null
      ..save = null;
    dir = Directory.systemTemp.createTempSync('files');
    other = Directory.systemTemp.createTempSync('other');
    write(dir, 'a.cmpl', '%data\n%data rest.cdat\n%include "inc.cmpl"\n$model');
    write(dir, 'a.cdat', '%n < 5 >\n');
    write(dir, 'rest.cdat', '%m < 1 >\n');
    write(dir, 'inc.cmpl', '%data deep.cdat\n');
    write(dir, 'deep.cdat', '%k < 2 >\n');
    write(dir, 'b.cmpl', '%data b.cdat\n$model');
    write(dir, 'b.cdat', '%n < 7 >\n');
  });
  tearDown(() {
    for (final d in [dir, other]) {
      d.deleteSync(recursive: true);
    }
  });

  /// Nearly each step with a file needs a turn. Saving as a bundle takes about 100 of them, more on a slow disk.
  Future<void> settle(WidgetTester t, {int turns = 120}) async {
    for (var i = 0; i < turns; i++) {
      await t.runAsync(
        // files take longer on Windows, above all with a virus scanner
        () => Future<void>.delayed(
          Duration(milliseconds: Platform.isWindows ? 15 : 5),
        ),
      );
      await t.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> start(WidgetTester t, {String? path}) async {
    t.view.physicalSize = const Size(1280, 820);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({'language': 'de'});
    await t.runAsync(() async {
      state = await AppState.create(
        backend: LocalBackend(Platform.environment['CMPLHOME']),
        files: LocalFiles(),
      );
    });
    await t.pumpWidget(
      StudioApp(
        state: state,
        home: MainScreen(key: screen, state: state),
      ),
    );
    await settle(t);
    if (path != null) {
      await t.runAsync(() => screen.currentState!.openPath(path));
      await settle(t);
    }
  }

  Future<void> menu(WidgetTester t, String entry) async {
    await t.tap(find.text('Ablage'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(MenuItemButton, entry));
    await settle(t);
  }

  Future<void> saveAs(WidgetTester t, String kind) async {
    await menu(t, 'Speichern unter …');
    await t.tap(find.textContaining(kind));
    await settle(t, turns: kind == 'CMPL-Mappe' ? 400 : 120);
  }

  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  testWidgets('Open shows one model, Open folder all', (t) async {
    await start(t);
    panels.open = p.join(dir.path, 'a.cmpl');
    await t.tap(find.widgetWithText(FilledButton, 'Öffnen …'));
    await settle(t);
    expect(state.only, 'a.cmpl');
    expect(shown(), ['a.cmpl', 'a.cdat', 'rest.cdat', 'inc.cmpl', 'deep.cdat']);
    expect(await t.runAsync(state.lastOpened), p.join(dir.path, 'a.cmpl'));
    expect(state.recent, isEmpty);

    panels.folder = dir.path;
    await menu(t, 'Ordner öffnen …');
    expect(state.only, isNull);
    expect(state.models.map((m) => m.name), ['a.cmpl', 'b.cmpl', 'inc.cmpl']);
    expect(await t.runAsync(state.lastOpened), dir.path);
    expect(state.recent, [dir.path]);
  }, variant: windows);

  testWidgets('new model with a data file, saved for the first time', (
    t,
  ) async {
    await start(t);
    await t.tap(find.widgetWithText(OutlinedButton, 'Neues Modell'));
    await settle(t);
    final place = state.directory!;
    expect(state.untitled, isTrue);
    expect(shown(), ['Unbenannt.cmpl']);
    expect(state.recentFiles, isEmpty);

    // a data file comes by its entry in the model
    state.current!.editor.text = '%data Unbenannt.cdat\n$model';
    await settle(t);
    expect(find.text('fehlt'), findsNothing); // the list is closed
    state.toggleExpanded('Unbenannt.cmpl');
    await t.pump();
    expect(find.text('fehlt'), findsOneWidget);
    await t.tap(find.text('Unbenannt.cdat'));
    await settle(t);
    await t.tap(find.text('Neu erzeugen').last);
    await settle(t);
    expect(shown(), ['Unbenannt.cmpl', 'Unbenannt.cdat']);
    state.current!.editor.text = '%n < 3 >\n';
    await t.pump();

    // nothing chosen: the model stays as it is
    await menu(t, 'Speichern');
    expect(state.untitled, isTrue);

    panels.save = p.join(other.path, 'plan'); // without the ending
    await menu(t, 'Speichern');
    expect(panels.asked!.suggestedName, 'Unbenannt.cmpl');
    expect(names(other), ['plan.cdat', 'plan.cmpl']);
    expect(read(other, 'plan.cmpl'), startsWith('%data plan.cdat\n'));
    expect(read(other, 'plan.cdat'), '%n < 3 >\n');
    expect(state.untitled, isFalse);
    expect(state.only, 'plan.cmpl');
    expect(state.unsaved, isEmpty);
    expect(Directory(place).existsSync(), isFalse);
    await t.pump(const Duration(seconds: 5));
  }, variant: windows);

  testWidgets('a new model is not lost without a question', (t) async {
    await start(t);
    await menu(t, 'Neues Modell');
    state.current!.editor.text = model;
    await t.pump();
    final place = state.directory!;
    panels.open = p.join(dir.path, 'b.cmpl');
    await menu(t, 'Öffnen …');
    expect(find.text('Änderungen speichern?'), findsOneWidget);
    await t.tap(find.text('Nicht speichern'));
    await settle(t);
    expect(state.only, 'b.cmpl');
    expect(Directory(place).existsSync(), isFalse);
  }, variant: windows);

  testWidgets('Save as in the same folder', (t) async {
    await start(t, path: p.join(dir.path, 'a.cmpl'));
    final before = read(dir, 'a.cmpl');
    state.current!.editor.text = '${state.current!.text}# changed\n';
    await t.pump();
    panels.save = p.join(dir.path, 'c.cmpl');
    await saveAs(t, 'CMPL-Modell');
    expect(find.byType(AlertDialog), findsNothing);
    expect(read(dir, 'a.cmpl'), before);
    expect(read(dir, 'c.cmpl'), '$before# changed\n');
    // %data without a name means c.cdat now
    expect(read(dir, 'c.cdat'), read(dir, 'a.cdat'));
    expect(state.only, 'c.cmpl');
    expect(state.currentFile!.name, 'c.cmpl');
    expect(state.missing, isEmpty);
    expect(state.unsaved, isEmpty);
    expect(shown().take(3), ['c.cmpl', 'c.cdat', 'rest.cdat']);
    await t.pump(const Duration(seconds: 5));
  }, variant: windows);

  testWidgets('Save as in another folder with the files', (t) async {
    await start(t, path: p.join(dir.path, 'a.cmpl'));
    write(other, 'rest.cdat', 'mine');
    panels.save = p.join(other.path, 'c.cmpl');
    await saveAs(t, 'CMPL-Modell');
    await t.tap(find.text('Mitkopieren'));
    await settle(t);
    // an existing file only after a question
    expect(find.textContaining('mit anderem Inhalt'), findsOneWidget);
    expect(read(other, 'rest.cdat'), 'mine');
    await t.tap(find.text('Vorhandene behalten'));
    await settle(t);
    expect(names(other), [
      'c.cdat',
      'c.cmpl',
      'deep.cdat',
      'inc.cmpl',
      'rest.cdat',
    ]);
    expect(read(other, 'rest.cdat'), 'mine');
    expect(state.directory, other.path);
    expect(state.only, 'c.cmpl');
    await t.pump(const Duration(seconds: 5));

    // only the model
    panels.save = p.join(dir.path, 'd.cmpl');
    await saveAs(t, 'CMPL-Modell');
    await t.tap(find.text('Nur das Modell'));
    await settle(t);
    expect(names(dir), contains('d.cmpl'));
    expect(names(dir), isNot(contains('d.cdat')));
    await t.pump(const Duration(seconds: 5));
  }, variant: windows);

  testWidgets('Save as of a data file that the model uses then', (t) async {
    await start(t, path: p.join(dir.path, 'b.cmpl'));
    await t.runAsync(() => state.open('b.cdat'));
    await t.pump();
    panels.save = p.join(dir.path, 'neu.cdat');
    await saveAs(t, 'Nur b.cdat');
    await t.tap(find.text('Neue Datei verwenden'));
    await settle(t);
    expect(read(dir, 'neu.cdat'), read(dir, 'b.cdat'));
    expect(state.currentFile!.name, 'neu.cdat');
    expect(state.documents['b.cmpl']!.text, startsWith('%data neu.cdat\n'));
    expect(state.isDirty('b.cmpl'), isTrue);
    await t.pump(const Duration(seconds: 5));
  }, variant: windows);

  Map<String, String> inBundle(Directory d, String name) => {
    for (final e in unzip(File(p.join(d.path, name)).readAsBytesSync()).entries)
      e.key: String.fromCharCodes(e.value),
  };

  testWidgets('a bundle: save as, change, save, open again', (t) async {
    await start(t, path: p.join(dir.path, 'a.cmpl'));
    final before = names(dir);
    final path = panels.save = p.join(other.path, 'plan.cmplz');
    await saveAs(t, 'CMPL-Mappe');
    expect(panels.asked!.suggestedName, 'a.cmplz');
    expect(inBundle(other, 'plan.cmplz').keys, {
      'a.cmpl',
      'a.cdat',
      'rest.cdat',
      'inc.cmpl',
      'deep.cdat',
    });
    expect(names(dir), before);
    expect(state.bundle, 'plan.cmplz');
    expect(state.only, isNull); // the included file is a model, too
    expect(state.recentFiles.first.name, 'plan.cmplz');
    expect(state.prefs.getString('last'), path);
    final copy = state.directory!;
    await t.pump(const Duration(seconds: 5));

    await t.runAsync(() => state.open('a.cdat'));
    state.current!.editor.text = '%n < 6 >\n';
    await t.pump();
    await menu(t, 'Speichern');
    expect(inBundle(other, 'plan.cmplz')['a.cdat'], '%n < 6 >\n');
    expect(read(dir, 'a.cdat'), '%n < 5 >\n');
    expect(state.unsaved, isEmpty);
    expect(state.pending, isEmpty);
    await t.pump(const Duration(seconds: 5));

    // changed by another program
    final other2 = zip({
      ...unzip(File(path).readAsBytesSync()),
      'more.txt': File(path).readAsBytesSync(),
    });
    File(path)
      ..writeAsBytesSync(other2)
      ..setLastModifiedSync(DateTime.now().add(const Duration(seconds: 9)));
    state.current!.editor.text = '%n < 8 >\n';
    await t.pump();
    await menu(t, 'Speichern');
    expect(find.textContaining('hat die Mappe geändert'), findsOneWidget);
    await t.tap(find.text('Abbrechen'));
    await settle(t);
    expect(File(path).readAsBytesSync(), other2);
    // not in the bundle yet, so it is not lost
    panels.open = p.join(dir.path, 'b.cmpl');
    await menu(t, 'Öffnen …');
    expect(find.text('Änderungen speichern?'), findsOneWidget);
    await t.tap(find.text('Nicht speichern'));
    await settle(t);
    expect(state.only, 'b.cmpl');
    expect(state.bundle, isNull);
    expect(Directory(copy).existsSync(), isFalse);

    // the files that do not belong to CMPL stay in it
    panels.open = path;
    await menu(t, 'Öffnen …');
    expect(state.bundle, 'plan.cmplz');
    await t.runAsync(() => state.open('a.cdat'));
    expect(state.current!.text, '%n < 6 >\n');
    state.current!.editor.text = '%n < 9 >\n';
    await t.pump();
    await menu(t, 'Speichern');
    final now = inBundle(other, 'plan.cmplz');
    expect(now['a.cdat'], '%n < 9 >\n');
    expect(now.keys, contains('more.txt'));
    await t.pump(const Duration(seconds: 5));
  }, variant: windows);

  testWidgets('a new model as a bundle, and the files out of it', (t) async {
    await start(t);
    await menu(t, 'Neues Modell');
    final place = state.directory!;
    state.current!.editor.text = '%data\n$model';
    await t.runAsync(() => state.createFile('Unbenannt.cdat', '%n < 3 >\n'));
    await t.pump();
    panels.save = p.join(other.path, 'plan'); // without the ending
    await saveAs(t, 'CMPL-Mappe');
    expect(names(other), ['plan.cmplz']);
    expect(inBundle(other, 'plan.cmplz').keys, {'plan.cmpl', 'plan.cdat'});
    expect(state.only, 'plan.cmpl');
    expect(state.untitled, isFalse);
    expect(Directory(place).existsSync(), isFalse);
    await t.pump(const Duration(seconds: 5));

    // as on the screen, and existing files only after a question
    await t.runAsync(() => state.open('plan.cdat'));
    state.current!.editor.text = '%n < 4 >\n';
    await t.pump();
    write(other, 'plan.cdat', 'mine');
    panels.folder = other.path;
    Future<void> export(String entry) async {
      await t.tap(find.text('Ablage'));
      await t.pumpAndSettle();
      await t.tap(find.text('Exportieren'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(MenuItemButton, entry));
      await settle(t);
    }

    await export('Alle Dateien …');
    expect(find.textContaining('mit anderem Inhalt'), findsOneWidget);
    expect(read(other, 'plan.cdat'), 'mine');
    await t.tap(find.text('Ersetzen'));
    await settle(t);
    expect(read(other, 'plan.cdat'), '%n < 4 >\n');
    expect(read(other, 'plan.cmpl'), startsWith('%data\n'));
    expect(state.bundle, 'plan.cmplz');
    await t.pump(const Duration(seconds: 5));
    panels.save = p.join(other.path, 'copy.cdat');
    await export('Aktuelle Datei …');
    expect(read(other, 'copy.cdat'), '%n < 4 >\n');
    expect(state.currentFile!.dirty, isTrue);
    await t.pump(const Duration(seconds: 5));

    // and back
    write(other, 'excel.cdat', '%n < 11 >\n');
    panels.open = p.join(other.path, 'excel.cdat');
    await menu(t, 'Aktuelle Datei ersetzen …');
    await t.tap(find.text('Ersetzen'));
    await settle(t);
    expect(state.current!.text, '%n < 11 >\n');
    await menu(t, 'Speichern');
    expect(inBundle(other, 'plan.cmplz')['plan.cdat'], '%n < 11 >\n');
    await t.pump(const Duration(seconds: 5));
  }, variant: windows);

  testWidgets('another program opens the files: said only once', (t) async {
    await start(t);
    for (final shown in [findsOneWidget, findsNothing]) {
      screen.currentState!.tellOthers(['.cmpl']);
      await settle(t);
      expect(find.textContaining('für .cmpl ein anderes'), shown);
      if (shown == findsOneWidget) await t.tap(find.text('OK'));
      await settle(t);
    }
  }, variant: windows);

  testWidgets('a file that is no bundle', (t) async {
    await start(t, path: p.join(dir.path, 'b.cmpl'));
    write(other, 'bad.cmplz', 'text');
    panels.open = p.join(other.path, 'bad.cmplz');
    await menu(t, 'Öffnen …');
    expect(find.textContaining('keine CMPL-Mappe'), findsOneWidget);
    expect(state.only, 'b.cmpl');
  }, variant: windows);

  testWidgets('files from outside of the folder come into the bundle', (
    t,
  ) async {
    final sub = Directory(p.join(dir.path, 'model'))..createSync();
    write(dir, 'model/x.cmpl', '%data ../b.cdat\n$model');
    await start(t, path: p.join(sub.path, 'x.cmpl'));
    panels.save = p.join(other.path, 'x.cmplz');
    await saveAs(t, 'CMPL-Mappe');
    final now = inBundle(other, 'x.cmplz');
    expect(now.keys, {'x.cmpl', 'b.cdat'});
    expect(now['x.cmpl'], startsWith('%data b.cdat\n'));
    expect(read(dir, 'model/x.cmpl'), startsWith('%data ../b.cdat\n'));
    await t.pump(const Duration(seconds: 5));
  }, variant: windows);

  testWidgets('a file leaves the list with its entry in the model', (t) async {
    write(dir, 'a.xdat', '@source\n%file < a.xlsx >\n');
    write(dir, 'a.xlsx', '');
    for (final whole in [true, false]) {
      await start(t, path: whole ? dir.path : p.join(dir.path, 'a.cmpl'));
      await t.runAsync(() => state.open('a.cmpl'));
      Future<List<String>> files(String head) async {
        state.current!.editor.text = '$head\n$model';
        await settle(t);
        return state.models.firstWhere((m) => m.name == 'a.cmpl').shown;
      }

      expect(await files('%data'), ['a.cdat']);
      expect(await files('# %data'), isEmpty);
      expect(await files('%data'), ['a.cdat']);
      expect(await files('// %data\n/* %xlsdata\n%data\n*/'), isEmpty);
      expect(await files(''), isEmpty);
      expect(await files('%xlsdata'), ['a.xdat']);
      expect(state.bookOf['a.xdat'], 'a.xlsx');
      expect(await files('#%xlsdata'), isEmpty);
      expect(state.isListed('a.xlsx'), isFalse);
      expect(await files('%include "inc.cmpl"'), contains('inc.cmpl'));
      expect(await files('//%include "inc.cmpl"'), isEmpty);
      state.current!.editor.text = read(dir, 'a.cmpl');
      await settle(t);
    }
  }, variant: windows);

  testWidgets('a missing file is loaded into the folder', (t) async {
    File(p.join(dir.path, 'b.cdat')).deleteSync();
    await start(t, path: p.join(dir.path, 'b.cmpl'));
    write(other, 'values.cdat', '%n < 9 >\n');
    // solving asks, too, and does not start without the file
    await t.tap(find.text('Lösen'));
    await settle(t);
    expect(find.textContaining('braucht diese Datei'), findsOneWidget);
    await t.tap(find.text('Abbrechen'));
    await settle(t);
    expect(state.status, RunStatus.none);

    state.toggleExpanded('b.cmpl');
    await t.pump();
    panels.open = p.join(other.path, 'values.cdat');
    await t.tap(find.text('b.cdat'));
    await settle(t);
    await t.tap(find.text('Laden …').last);
    await settle(t);
    expect(read(dir, 'b.cdat'), '%n < 9 >\n');
    expect(state.missing, isEmpty);
    expect(state.currentFile!.name, 'b.cdat');
    expect(state.isDirty('b.cmpl'), isFalse);
  }, variant: windows);

  testWidgets('a new Excel file for an XlsData file', (t) async {
    write(dir, 'x.cmpl', '%xlsdata x.xdat\n$model');
    write(
      dir,
      'x.xdat',
      '@source\n%file < x.xlsx >\n%sheet < Werte & mehr >\n\n@input\n%n < A1 >\n',
    );
    await start(t, path: p.join(dir.path, 'x.cmpl'));
    expect(state.missing, {'x.xlsx'});
    state.toggleExpanded('x.cmpl');
    await t.pump();
    await t.tap(find.text('x.xlsx'));
    await settle(t);
    await t.tap(find.text('Neu erzeugen').last);
    await settle(t);
    expect(state.missing, isEmpty);
    final b = state.currentBook!;
    expect(b.workbook.sheets, ['Werte & mehr']);
    b.workbook.set({('Werte & mehr', 1, 1): ('n', '5')});
    await t.runAsync(() => state.save(b));
    await t.runAsync(() => state.reload('x.xlsx'));
    expect(
      state.workbooks['x.xlsx']!.workbook.text(('Werte & mehr', 1, 1)),
      '5',
    );
    await settle(t);
  }, variant: windows);

  testWidgets('a loaded Excel file keeps its name in a new model', (t) async {
    final bytes = newWorkbook(['Tabelle1']);
    File(p.join(other.path, 'Werte 2026.xlsx')).writeAsBytesSync(bytes);
    await start(t);
    await menu(t, 'Neues Modell');
    state.current!.editor.text = '%xlsdata\n$model';
    await settle(t);
    state.toggleExpanded('Unbenannt.cmpl');
    await t.pump();
    await t.tap(find.text('Unbenannt.xdat').first);
    await settle(t);
    await t.tap(find.text('Neu erzeugen').last);
    await settle(t);
    panels.open = p.join(other.path, 'Werte 2026.xlsx');
    await t.tap(find.text('Unbenannt.xlsx').first);
    await settle(t);
    expect(find.textContaining('behält ihren Namen'), findsOneWidget);
    await t.tap(find.text('Laden …').last);
    await settle(t);
    expect(state.missing, isEmpty);
    expect(state.currentFile!.name, 'Werte 2026.xlsx');
    expect(state.bookOf['Unbenannt.xdat'], 'Werte 2026.xlsx');
    expect(find.text('Unbenannt.xlsx'), findsNothing);
    final to = Directory(p.join(other.path, 'to'))..createSync();
    panels.save = p.join(to.path, 'plan.cmpl');
    await saveAs(t, 'CMPL-Modell');
    expect(names(to), ['Werte 2026.xlsx', 'plan.cmpl', 'plan.xdat']);
    expect(read(to, 'plan.xdat'), contains('file < Werte 2026.xlsx >'));
    expect(state.missing, isEmpty);
    await t.pump(const Duration(seconds: 5));
  }, variant: windows);

  testWidgets('a loaded Excel file does not replace another one unasked', (
    t,
  ) async {
    final mine = newWorkbook(['Mine']), loaded = newWorkbook(['Loaded']);
    final place = File(p.join(dir.path, 'w.xlsx'));
    File(p.join(other.path, 'w.xlsx')).writeAsBytesSync(loaded);
    panels.open = p.join(other.path, 'w.xlsx');
    const xdat = '@source\n%file < x.xlsx >\n';
    write(dir, 'x.cmpl', '%xlsdata x.xdat\n$model');
    write(dir, 'x.xdat', xdat);
    write(dir, 'y.xdat', xdat);
    for (final (answer, content) in [
      ('Abbrechen', mine),
      ('Vorhandene verwenden', mine),
      ('Ersetzen', loaded),
    ]) {
      place.writeAsBytesSync(mine);
      await start(t, path: p.join(dir.path, 'x.cmpl'));
      state.toggleExpanded('x.cmpl');
      await t.pump();
      await t.tap(find.text('x.xlsx'));
      await settle(t);
      await t.tap(find.text('Laden …').last);
      await settle(t);
      await t.tap(find.text(answer));
      await settle(t);
      expect(place.readAsBytesSync(), content, reason: answer);
      if (answer == 'Abbrechen') {
        expect(state.missing, {'x.xlsx'});
        continue;
      }
      expect(state.bookOf['x.xdat'], 'w.xlsx');
      expect(state.missing, isNot(contains('w.xlsx')));
      expect(state.currentFile!.name, 'w.xlsx');
      expect(state.documents['x.xdat']!.text, '@source\n%file < w.xlsx >\n');
      expect(read(dir, 'x.xdat'), xdat, reason: 'changed only in the editor');
      expect(state.documents.containsKey('y.xdat'), isFalse);
    }
  }, variant: windows);

  testWidgets('a new model with an Excel file keeps its names together', (
    t,
  ) async {
    await start(t);
    await menu(t, 'Neues Modell');
    state.current!.editor.text = '%xlsdata Unbenannt.xdat\n$model';
    await settle(t);
    state.toggleExpanded('Unbenannt.cmpl');
    await t.pump();
    for (final name in ['Unbenannt.xdat', 'Unbenannt.xlsx']) {
      await t.tap(find.text(name).first);
      await settle(t);
      await t.tap(find.text('Neu erzeugen').last);
      await settle(t);
    }
    panels.save = p.join(other.path, 'plan.cmpl');
    await saveAs(t, 'CMPL-Modell');
    expect(names(other), ['plan.cmpl', 'plan.xdat', 'plan.xlsx']);
    expect(read(other, 'plan.xdat'), contains('file < plan.xlsx >'));
    expect(state.bookOf['plan.xdat'], 'plan.xlsx');
    expect(read(other, 'plan.cmpl'), startsWith('%xlsdata plan.xdat\n'));
    expect(state.missing, isEmpty);
    await t.pump(const Duration(seconds: 5));
  }, variant: windows);

  testWidgets('an Excel file of the folder is used only if chosen', (t) async {
    final bytes = newWorkbook(['Alt']);
    File(p.join(dir.path, 'a.xlsx')).writeAsBytesSync(bytes);
    File(p.join(dir.path, 'x.xlsx')).writeAsBytesSync(bytes);
    File(p.join(other.path, 'y.xlsx')).writeAsBytesSync(newWorkbook(['Y']));
    write(dir, 'x.cmpl', '%xlsdata x.xdat\n$model');
    await start(t, path: p.join(dir.path, 'x.cmpl'));
    state.toggleExpanded('x.cmpl');
    await t.pump();
    await t.tap(find.text('x.xdat').first);
    await settle(t);
    await t.tap(find.text('Neu erzeugen').last);
    await settle(t);
    expect(state.bookOf['x.xdat'], 'x2.xlsx', reason: 'a free name');
    expect(state.missing, {'x2.xlsx'});
    expect(
      find.text('Die Excel-Datei x2.xlsx gibt es noch nicht.'),
      findsOneWidget,
    );
    expect(find.text('a.xlsx'), findsOneWidget);
    final d = state.current!;

    // created in the form
    await t.tap(find.text('Neu erzeugen').last);
    await settle(t);
    expect(state.missing, isEmpty);
    expect(state.workbooks.keys, contains('x2.xlsx'));
    expect(state.currentFile, d);

    Future<void> choose(String entry) async {
      await t.tap(find.byTooltip('Excel-Datei wählen').first);
      await settle(t);
      await t.tap(find.text(entry).last);
      await settle(t);
    }

    // another new one: a file that is there is never overwritten
    Future<void> create(String name) async {
      await choose('Neue Excel-Datei …');
      await t.enterText(find.byType(TextField).last, name);
      await t.tap(find.text('OK'));
      await settle(t);
    }

    await create('a');
    expect(find.textContaining('wird nicht überschrieben'), findsOneWidget);
    await t.tap(find.text('Abbrechen'));
    await settle(t);
    expect(d.text, contains('file < x2.xlsx >'));
    await create('a');
    await t.tap(find.text('Vorhandene verwenden'));
    await settle(t);
    expect(d.text, contains('file < a.xlsx >'));
    expect(File(p.join(dir.path, 'a.xlsx')).readAsBytesSync(), bytes);
    await create('neu');
    expect(d.text, contains('file < neu.xlsx >'));
    expect(state.workbooks.keys, contains('neu.xlsx'));

    // loaded from another place
    panels.open = p.join(other.path, 'y.xlsx');
    await choose('Excel-Datei laden …');
    expect(d.text, contains('file < y.xlsx >'));
    expect(names(dir), contains('y.xlsx'));
    expect(state.workbooks['y.xlsx']!.workbook.sheets, ['Y']);
  }, variant: windows);

  testWidgets('saving does not find an Excel file by chance', (t) async {
    final to = Directory(p.join(other.path, 'to'))..createSync();
    final old = File(p.join(to.path, 'plan.xlsx'))
      ..writeAsBytesSync(newWorkbook(['Alt']));
    final bytes = old.readAsBytesSync();
    await start(t);
    await menu(t, 'Neues Modell');
    state.current!.editor.text = '%xlsdata Unbenannt.xdat\n$model';
    await settle(t);
    state.toggleExpanded('Unbenannt.cmpl');
    await t.pump();
    await t.tap(find.text('Unbenannt.xdat').first);
    await settle(t);
    await t.tap(find.text('Neu erzeugen').last);
    await settle(t);
    panels.save = p.join(to.path, 'plan.cmpl');
    await saveAs(t, 'CMPL-Modell');
    expect(find.textContaining('gibt es schon plan.xlsx'), findsOneWidget);
    await t.tap(find.text('Abbrechen'));
    await settle(t);
    expect(names(to), ['plan.xlsx']);
    await saveAs(t, 'CMPL-Modell');
    await t.tap(find.text('Anderer Name'));
    await settle(t);
    expect(names(to), ['plan.cmpl', 'plan.xdat', 'plan.xlsx']);
    expect(read(to, 'plan.xdat'), contains('file < plan2.xlsx >'));
    expect(old.readAsBytesSync(), bytes);
    expect(state.missing, {'plan2.xlsx'});
    await t.pump(const Duration(seconds: 5));
  }, variant: windows);

  testWidgets('a new model with an Excel file as a bundle', (t) async {
    await start(t);
    await menu(t, 'Neues Modell');
    state.current!.editor.text = '%xlsdata Unbenannt.xdat\n$model';
    await settle(t);
    state.toggleExpanded('Unbenannt.cmpl');
    await t.pump();
    for (final name in ['Unbenannt.xdat', 'Unbenannt.xlsx']) {
      await t.tap(find.text(name).first);
      await settle(t);
      await t.tap(find.text('Neu erzeugen').last);
      await settle(t);
    }
    panels.save = p.join(other.path, 'plan.cmplz');
    await saveAs(t, 'CMPL-Mappe');
    final now = inBundle(other, 'plan.cmplz');
    expect(now.keys, {'plan.cmpl', 'plan.xdat', 'plan.xlsx'});
    expect(now['plan.cmpl'], startsWith('%xlsdata plan.xdat\n'));
    expect(now['plan.xdat'], contains('file < plan.xlsx >'));
    expect(state.missing, isEmpty);
    await t.pump(const Duration(seconds: 5));
  }, variant: windows);

  testWidgets('files outside of the folder are copied into it', (t) async {
    final sub = Directory(p.join(dir.path, 'model'))..createSync();
    Directory(p.join(dir.path, 'lib')).createSync();
    write(dir, 'lib/more.cmpl', '%data own.cdat\n');
    write(dir, 'lib/own.cdat', '%k < 2 >\n');
    write(sub, 'a.cdat', 'mine');
    const text =
        '%data ../b.cdat : n\n%data "../a.cdat"\n%include "../lib/more.cmpl"\n$model';
    write(sub, 'c.cmpl', text);
    await start(t, path: p.join(sub.path, 'c.cmpl'));
    expect(state.missing, isEmpty);
    expect(find.textContaining('außerhalb seines Ordners'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    await t.tap(find.text('In den Ordner kopieren …'));
    await settle(t);
    expect(names(sub), ['a.cdat', 'c.cmpl'], reason: 'only after the yes');
    await t.tap(find.text('In den Ordner kopieren'));
    await settle(t);
    await t.tap(find.text('Vorhandene behalten'));
    await settle(t);
    expect(names(sub), ['a.cdat', 'b.cdat', 'c.cmpl', 'more.cmpl', 'own.cdat']);
    expect(read(sub, 'a.cdat'), 'mine');
    expect(read(dir, 'b.cdat'), '%n < 7 >\n', reason: 'the original stays');
    expect(
      state.documents['c.cmpl']!.text,
      '%data b.cdat : n\n%data a.cdat\n%include more.cmpl\n$model',
    );
    expect(read(sub, 'c.cmpl'), text, reason: 'changed only in the editor');
    expect(find.textContaining('außerhalb seines Ordners'), findsNothing);
    expect(state.missing, isEmpty);
  }, variant: windows);

  test('names of the data files in a model', () {
    expect(isOutside('../x.cdat'), isTrue);
    expect(isOutside('sub/../../x.cdat'), isTrue);
    expect(isOutside(r'C:\data\x.cdat'), isTrue);
    expect(isOutside('sub/x.cdat'), isFalse);
    expect(isOutside('..x.cdat'), isFalse);
    expect(
      renameWorkbook('%file < ../x.xlsx >\n', 'x.xlsx'),
      '%file < x.xlsx >\n',
    );
    expect(namedByModel('a.cmpl', '%data\n', 'a.cdat'), isTrue);
    expect(namedByModel('a.cmpl', '%data a.cdat\n', 'a.cdat'), isFalse);
    expect(namedByModel('a.cmpl', '# %data\n', 'a.cdat'), isFalse);
    expect(
      renameFile(
        'a.cmpl',
        '%data : n\n# %data a.cdat\nx',
        'a.cdat',
        'b c.cdat',
      ),
      '%data "b c.cdat" : n\n# %data a.cdat\nx',
    );
    expect(renameFile('a.cmpl', '%data', 'a.cdat', 'b.cdat'), '%data b.cdat');
  });
}
