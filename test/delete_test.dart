/// Deleting models and files: what is proposed, the trash, bundles and new models.
library;

import 'dart:io';

import 'package:cmpl_ide/app_state.dart';
import 'package:cmpl_ide/backend/archive.dart';
import 'package:cmpl_ide/backend/backend_local_io.dart';
import 'package:cmpl_ide/backend/files_io.dart';
import 'package:cmpl_ide/backend/trash_io.dart';
import 'package:cmpl_ide/ui/main_screen.dart';
import 'package:cmpl_ide/ui/sidebar.dart';
import 'package:cmpl_ide/ui/studio_app.dart';
import 'package:cmpl_ide/xls/new_book.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

/// the system lists a folder in any order
class _Unsorted extends LocalFiles {
  _Unsorted({required super.trash});
  @override
  Future<List<String>> list(String dir) async =>
      (await super.list(dir))..sort((a, b) => b.compareTo(a));
}

void main() {
  late Directory dir, trash;
  late AppState state;
  var hasTrash = true;
  final screen = GlobalKey<MainScreenState>();

  void write(String name, String text) =>
      File(p.join(dir.path, name)).writeAsStringSync(text);
  List<String> names(Directory d) =>
      [for (final f in d.listSync()) p.basename(f.path)]..sort();

  setUp(() {
    hasTrash = true;
    dir = Directory.systemTemp.createTempSync('delete');
    trash = Directory.systemTemp.createTempSync('trash');
    write(
      'a.cmpl',
      '%data\n%data both.cdat\n%xlsdata a.xdat\n%include inc.cmpl\n',
    );
    write('a.cdat', '%n < 5 >\n');
    write('both.cdat', '%m < 1 >\n');
    write('a.xdat', 'source\nfile < book.xlsx >\ninput\nS set < A1:A3 >\n');
    File(p.join(dir.path, 'book.xlsx')).writeAsBytesSync(newWorkbook(['x']));
    write('inc.cmpl', '%data deep.cdat\n');
    write('deep.cdat', '%k < 2 >\n');
    write('b.cmpl', '%data both.cdat\n');
  });
  tearDown(() {
    for (final d in [dir, trash]) {
      d.deleteSync(recursive: true);
    }
  });

  LocalFiles files() => _Unsorted(
    trash: (path) async {
      if (!hasTrash) return false;
      await File(path).rename(p.join(trash.path, p.basename(path)));
      return true;
    },
  );

  Future<void> settle(WidgetTester t, {int turns = 40}) async {
    for (var i = 0; i < turns; i++) {
      await t.runAsync(
        () => Future<void>.delayed(
          Duration(milliseconds: Platform.isWindows ? 15 : 5),
        ),
      );
      await t.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> start(WidgetTester t, String path) async {
    t.view.physicalSize = const Size(1280, 820);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({'language': 'de'});
    await t.runAsync(() async {
      state = await AppState.create(
        backend: LocalBackend(null),
        files: files(),
      );
    });
    await t.pumpWidget(
      StudioApp(
        state: state,
        home: MainScreen(key: screen, state: state),
      ),
    );
    await t.runAsync(() => screen.currentState!.openPath(path));
    await settle(t);
  }

  Finder inList(String name) => find
      .descendant(of: find.byType(Sidebar), matching: find.text(name))
      .first;

  /// the entry of the menu of the file in the list
  Future<void> delete(WidgetTester t, String name) async {
    await t.tap(inList(name), buttons: kSecondaryButton);
    await t.pumpAndSettle();
    await t.tap(find.text('Löschen …'));
    await settle(t);
  }

  Future<void> answer(WidgetTester t, String text) async {
    await t.tap(find.text(text));
    await settle(t, turns: 80);
    expect(t.takeException(), isNull);
  }

  Map<String, bool> ticks(WidgetTester t) => {
    for (final c in t.widgetList<CheckboxListTile>(
      find.byType(CheckboxListTile),
    ))
      (c.title! as Text).data!: c.value!,
  };

  testWidgets('a model with its files, those used elsewhere stay', (t) async {
    await start(t, dir.path);
    await delete(t, 'a.cmpl');
    expect(ticks(t), {
      'a.cmpl': true,
      'a.cdat': true,
      'both.cdat': false,
      'a.xdat': true,
      'inc.cmpl': false,
      'book.xlsx': true,
      'deep.cdat': false,
    });
    expect(find.text('wird auch verwendet von b.cmpl'), findsOneWidget);
    expect(find.text('wird auch verwendet von inc.cmpl'), findsOneWidget);
    await answer(t, 'Abbrechen');
    expect(names(dir), hasLength(8));

    await delete(t, 'a.cmpl');
    await t.tap(find.text('a.cdat').last); // stays on request
    await answer(t, 'Löschen');
    expect(names(trash), ['a.cmpl', 'a.xdat', 'book.xlsx']);
    expect(names(dir), [
      ...['a.cdat', 'b.cmpl', 'both.cdat', 'deep.cdat', 'inc.cmpl'],
    ]);
    expect([for (final m in state.models) m.name], ['b.cmpl', 'inc.cmpl']);
    expect(state.currentFile!.name, 'b.cmpl');
    expect(state.recentFiles.any((f) => f.name == 'a.cmpl'), isFalse);
  });

  testWidgets('a model shown alone knows the others of the folder', (t) async {
    await start(t, p.join(dir.path, 'a.cmpl'));
    await delete(t, 'a.cmpl');
    expect(ticks(t)['both.cdat'], isFalse);
    await answer(t, 'Löschen');
    expect(state.directory, isNull); // start page
    expect(find.text('Cmpl Studio'), findsWidgets);
    expect(await t.runAsync(state.lastOpened), isNot(contains('a.cmpl')));
    expect(File(p.join(dir.path, 'both.cdat')).existsSync(), isTrue);
  });

  testWidgets('single files', (t) async {
    await start(t, p.join(dir.path, 'a.cmpl'));
    if (!state.expanded.contains('a.cmpl')) state.toggleExpanded('a.cmpl');
    await settle(t);
    // the Excel file shown beside its XlsData file
    await t.tap(inList('a.xdat'));
    await settle(t);
    await delete(t, 'book.xlsx');
    expect(find.textContaining('verwendet von: a.xdat'), findsOneWidget);
    await answer(t, 'Löschen');
    expect(names(trash), ['book.xlsx']);
    expect(state.missing, {'book.xlsx'});
    expect(state.currentFile!.name, 'a.xdat');

    await delete(t, 'both.cdat');
    expect(find.textContaining('a.cmpl, b.cmpl'), findsOneWidget);
    await answer(t, 'Löschen');
    expect(names(trash), ['book.xlsx', 'both.cdat']);

    // the current file, with changes
    await delete(t, 'a.xdat');
    await answer(t, 'Löschen');
    expect(state.currentFile!.name, 'a.cmpl');
    // a file that is not there has no menu
    await t.tap(inList('a.xdat'), buttons: kSecondaryButton);
    await t.pumpAndSettle();
    expect(find.text('Löschen …'), findsNothing);
  });

  testWidgets('long press, and no trash', (t) async {
    hasTrash = false;
    await start(t, dir.path);
    await t.longPress(inList('b.cmpl'));
    await t.pumpAndSettle();
    await t.tap(find.text('Löschen …'));
    await settle(t);
    await answer(t, 'Löschen');
    expect(find.text('Endgültig löschen?'), findsOneWidget);
    await answer(t, 'Abbrechen');
    expect(names(dir), contains('b.cmpl'));
    await delete(t, 'b.cmpl');
    await answer(t, 'Löschen');
    await answer(t, 'Löschen');
    expect(names(dir), isNot(contains('b.cmpl')));
    expect(names(dir), contains('both.cdat'));
  });

  testWidgets('bundles', (t) async {
    final bundle = File(p.join(dir.path, 'x.cmplz'));
    bundle.writeAsBytesSync(
      zip({
        for (final n in ['b.cmpl', 'both.cdat', 'inc.cmpl', 'deep.cdat'])
          n: File(p.join(dir.path, n)).readAsBytesSync(),
      }),
    );
    List<String> inside() =>
        unzip(bundle.readAsBytesSync()).keys.toList()..sort();
    await start(t, bundle.path);
    await delete(t, 'inc.cmpl');
    await answer(t, 'Löschen');
    expect(names(trash), isEmpty);
    expect(inside(), hasLength(4));
    expect(state.pending, {'inc.cmpl', 'deep.cdat'});
    await t.tap(find.text('Ablage'));
    await t.pumpAndSettle();
    await t.tap(find.text('Alles speichern'));
    await settle(t, turns: 80);
    expect(inside(), ['b.cmpl', 'both.cdat']);
    expect(state.pending, isEmpty);

    // the last model is the whole bundle
    await delete(t, 'b.cmpl');
    expect(find.text('x.cmplz löschen?'), findsOneWidget);
    await answer(t, 'Löschen');
    expect(names(trash), ['x.cmplz']);
    expect(state.directory, isNull);
    expect(names(dir), contains('b.cmpl')); // the file of the folder
  });

  testWidgets('a new model is discarded', (t) async {
    await start(t, dir.path);
    await t.runAsync(() => state.newModel('par: a := 1;\n'));
    await settle(t);
    final place = state.directory!;
    await delete(t, 'Unbenannt.cmpl');
    await answer(t, 'Löschen');
    expect(state.directory, isNull);
    expect(Directory(place).existsSync(), isFalse);
    expect(names(trash), isEmpty);
  });

  test('trash of the system', () async {
    final f = File(p.join(dir.path, 'Zum Löschen é.txt'))
      ..writeAsStringSync('x');
    expect(await moveToTrash(f.path), !f.existsSync());
    if (Platform.isWindows) expect(f.existsSync(), isFalse);
  });
}
