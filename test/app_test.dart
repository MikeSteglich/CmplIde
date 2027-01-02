import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cmpl_ide/app_state.dart';
import 'package:cmpl_ide/backend/backend_local_io.dart';
import 'package:cmpl_ide/backend/files_io.dart';
import 'package:cmpl_ide/ui/element_fields.dart';
import 'package:cmpl_ide/ui/grid.dart';
import 'package:cmpl_ide/ui/about.dart';
import 'package:cmpl_ide/ui/main_screen.dart';
import 'package:cmpl_ide/ui/sheet_view.dart';
import 'package:cmpl_ide/ui/results_panel.dart';
import 'package:cmpl_ide/ui/sidebar.dart';
import 'package:cmpl_ide/ui/studio_app.dart';
import 'package:cmpl_ide/ui/theme.dart';
import 'package:cmpl_ide/xls/workbook.dart';
import 'package:cmpl_ide/xls/xlsdata.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_editor/re_editor.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The whole app with cmpl. Needs CMPLHOME; SHOTS=folder writes pictures of the window.
void main() {
  final home = Platform.environment['CMPLHOME'],
      shots = Platform.environment['SHOTS'];
  late Directory dir;
  late AppState state;
  final screen = GlobalKey<MainScreenState>();

  setUpAll(() async {
    // real fonts: the letters of the test font are much wider
    final flutter = Platform.environment['FLUTTER_ROOT']!;
    Future<void> font(String family, List<String> files) async {
      final l = FontLoader(family);
      for (final f in files) {
        l.addFont(File(f).readAsBytes().then((b) => ByteData.sublistView(b)));
      }
      await l.load();
    }

    final fonts = '$flutter/bin/cache/artifacts/material_fonts';
    for (final f in ['Roboto', '.AppleSystemUIFont', 'CupertinoSystemText']) {
      await font(f, [
        '$fonts/Roboto-Regular.ttf',
        '$fonts/Roboto-Medium.ttf',
        '$fonts/Roboto-Bold.ttf',
      ]);
    }
    await font('MaterialIcons', ['$fonts/MaterialIcons-Regular.otf']);
    if (Platform.isMacOS) {
      for (final f in ['Menlo', 'monospace']) {
        await font(f, ['/System/Library/Fonts/Menlo.ttc']);
      }
    }
  });

  setUp(() {
    dir = Directory.systemTemp.createTempSync('studio');
    for (final f in Directory(
      'test/data/transport',
    ).listSync().whereType<File>()) {
      f.copySync('${dir.path}/${f.uri.pathSegments.last}');
    }
  });
  tearDown(() async {
    // on Windows a virus scanner may hold a new file for a moment, a file the app left open stays locked
    for (var i = 0; ; i++) {
      try {
        return dir.deleteSync(recursive: true);
      } on FileSystemException catch (e) {
        if (!Platform.isWindows || i == 20) {
          fail(
            '$e, left: ${dir.listSync(recursive: true).map((f) => f.path).join(', ')}',
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }
  });

  /// time passes for the files and cmpl until [done]
  Future<void> until(
    WidgetTester t,
    bool Function() done, [
    String reason = '',
  ]) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await t.pump(const Duration(milliseconds: 25));
    }
    expect(done(), isTrue, reason: reason);
    await t.pump(const Duration(milliseconds: 700));
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await t.pump();
  }

  /// The files are read again some time after a change. A read begun in the last pump would never end and keep its
  /// file open, which Windows then does not delete.
  Future<void> finish(WidgetTester t) async {
    await t.pump(const Duration(seconds: 1));
    for (var i = 0; i < 20; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump();
    }
  }

  Future<void> shot(WidgetTester t, String name) async {
    if (shots == null) return;
    final b = t.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('window')),
    );
    await t.runAsync(
      () => precacheImage(
        const AssetImage('assets/icon/cmpl_studio.png'),
        t.element(find.byKey(const ValueKey('window'))),
      ),
    );
    await t.pump(const Duration(milliseconds: 500));
    await t.runAsync(() async {
      final image = await b.toImage(pixelRatio: 1.5);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$shots/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  Future<void> start(WidgetTester t) async {
    t.view.physicalSize = const Size(1280, 820);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({'language': 'de'});
    await t.runAsync(() async {
      state = await AppState.create(
        backend: LocalBackend(home),
        files: LocalFiles(),
      );
      await state.openProject(dir.path);
    });
    await t.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('window'),
        child: StudioApp(
          state: state,
          home: MainScreen(key: screen, state: state),
        ),
      ),
    );
    await t.pump();
  }

  // git gives the test data Windows line endings on Windows, the app keeps them
  String file(String name) =>
      File('${dir.path}/$name').readAsStringSync().replaceAll('\r\n', '\n');

  testWidgets('areas are resized by their dividers', (t) async {
    await start(t);
    Finder divider(MouseCursor c) =>
        find.byWidgetPredicate((w) => w is MouseRegion && w.cursor == c);
    final column = divider(SystemMouseCursors.resizeColumn).first;
    final row = divider(SystemMouseCursors.resizeRow).first;
    double side() => t.getSize(find.byType(Sidebar)).width;
    double low() => t.getSize(find.byType(ResultsPanel)).height;
    expect((t.getSize(column).width, t.getSize(row).height), (12, 12));
    final a = side(), b = low();
    // at the edge of the divider, not only at its line
    await t.dragFrom(
      t.getTopLeft(column) + const Offset(1, 40),
      const Offset(60, 0),
    );
    await t.pump();
    expect(side(), a + 60);
    await t.dragFrom(
      t.getTopLeft(row) + const Offset(40, 11),
      const Offset(0, -50),
    );
    await t.pump();
    expect(low(), b + 50);
    // beyond the limit and back again: the line stays under the pointer
    final g = await t.startGesture(
      t.getCenter(column),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(-280, 0));
    await t.pump();
    expect(side(), 140);
    await g.moveBy(const Offset(280, 0));
    await g.up();
    await t.pump();
    expect(side(), a + 60);
    for (final (d, size) in [(column, side), (row, low)]) {
      await t.tap(d);
      await t.pump(const Duration(milliseconds: 80));
      await t.tap(d);
      await t.pumpAndSettle();
      expect(size(), d == column ? 230 : 280);
    }
    await shot(t, 'dividers');
    await finish(t);
  });

  testWidgets('names of a closed data file are coloured, in both looks', (
    t,
  ) async {
    await start(t);
    final d = state.current!;
    Color? colour(String line, String word) {
      final i = d.text.split('\n').indexWhere((l) => l.contains(line));
      final code = d.editor.codeLines[i];
      final span = d.colours!.span(
        context: t.element(find.byType(MainScreen)),
        index: i,
        codeLine: code,
        textSpan: const TextSpan(),
        style: const TextStyle(),
      );
      return span.children!
          .cast<TextSpan>()
          .firstWhere((s) => s.text == word)
          .style
          ?.color;
    }

    await until(t, () => state.namesFrom('transport.cmpl').containsKey('c'));
    expect(state.documents.keys, ['transport.cmpl']);
    final c = colour('costs:', 'c');
    expect(c, isNotNull);
    expect(colour('costs:', 'x'), isNot(c));
    expect(colour('costs:', 'sum'), colour('costs:', 'in'));
    await shot(t, 'colours-light');
    state.setLook(ThemeMode.dark);
    await until(t, () => Ui.dark);
    expect(colour('costs:', 'c'), isNot(c));
    await shot(t, 'colours-dark');
    await t.runAsync(() => state.open('transport.cdat'));
    await t.pump();
    await t.tap(find.text('Text'));
    await until(t, () => true);
    await until(t, () => true);
    await shot(t, 'colours-cdat');
    state.setLook(ThemeMode.light);
    await until(t, () => !Ui.dark);
    await finish(t);
  });

  testWidgets(
    'from the model over an error to the solution and back to the data',
    (t) async {
      await start(t);
      expect(find.text('transport.cmpl'), findsWidgets);
      expect(state.missing, isEmpty);
      await shot(t, '1-model');

      // an error in the text: place and message
      final original = state.current!.text;
      final at = original.indexOf('c[i,j]');
      state.current!.replace(at, at + 1, 'cost');
      await t.pump();
      expect(state.current!.dirty, isTrue);
      await t.tap(find.text('Lösen'));
      await until(t, () => state.running || state.status != RunStatus.none);
      await until(t, () => !state.running);
      expect(state.status, RunStatus.failed);
      expect(
        state.messages.first.line,
        '\n'.allMatches(original.substring(0, at)).length + 1,
      );
      expect(find.textContaining('cost'), findsWidgets);
      await shot(t, '2-error');
      expect(file('transport.cmpl'), original, reason: 'solving does not save');

      state.current!.editor.undo();
      await t.pump();
      expect(state.current!.dirty, isFalse);
      await t.tap(find.text('Lösen'));
      await until(t, () => state.running);
      await until(t, () => !state.running);
      expect(state.status, RunStatus.solved, reason: state.output.text);
      expect(state.isOutdated(), isFalse);
      final before = state.solutions!.solutions.single.value;
      await shot(t, '3-solution');
      // the views are in a list, on this width there is no room for them side by side
      await t.tap(find.text('Tabelle'));
      await t.pumpAndSettle();
      await t.tap(find.textContaining('Nebenbedingungen ('));
      await t.pumpAndSettle();
      await shot(t, '4-constraints');
      await t.tap(find.textContaining('Nebenbedingungen ('));
      await t.pumpAndSettle();
      await t.tap(find.text('Zielfunktion und Statistik'));
      await t.pumpAndSettle();
      for (final text in [
        'costs',
        'Minimieren',
        '1.020',
        '12 (12 stetig)',
        '7 (3 ≤, 4 =)',
        'HIGHS',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      await shot(t, '16-statistics');

      // the data as table: a value with a decimal comma
      state.toggleExpanded('transport.cmpl');
      await t.pump();
      await t.tap(
        find.descendant(
          of: find.byType(Sidebar),
          matching: find.text('transport.cdat'),
        ),
      );
      await until(t, () => state.current!.name == 'transport.cdat');
      final d = state.current!;
      await t.tap(find.text('c[S,D]'));
      await t.pump();
      await shot(t, '5-data');
      final data = d.text;
      final grid = find.byType(DataGrid).first;
      t.state<DataGridState>(grid).select(0, 1);
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      final input = find.descendant(of: grid, matching: find.byType(TextField));
      await t.enterText(input, '0,5');
      await shot(t, '6-edit');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      expect(d.data['c']!.tokens.first.value, 0.5);
      expect(t.state<DataGridState>(grid).row, 1, reason: 'enter goes down');
      expect(state.isOutdated(), isTrue);

      // changed but unsaved data are used
      await t.tap(find.text('Lösen'));
      await until(t, () => state.running);
      await until(t, () => !state.running);
      expect(state.solutions!.solutions.single.value, lessThan(before));
      expect(file('transport.cdat'), data);
      d.editor.undo();
      await t.pump();
      expect(d.text, data);

      // new entry of a set, the table over it gets a column
      await t.tap(find.text('D set'));
      await t.pump();
      await t.tap(find.text('Eintrag hinzufügen'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).last, 'Bad Belzig');
      await t.pump();
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(d.data.errors, isEmpty);
      expect(d.data['D']!.tuples.last, ['Bad Belzig']);
      await shot(t, '7-set');
      await t.tap(find.text('Text'));
      await t.pump(const Duration(milliseconds: 100));
      await shot(t, '8-text');
      await t.runAsync(state.saveAll);
      await t.pump();
      expect(file('transport.cdat'), d.text);
      expect(state.unsaved, isEmpty);
      await finish(t);
    },
    skip: home == null,
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets(
    'cancel in the window',
    (t) async {
      await t.runAsync(
        () async => File(
          '${dir.path}/hard.cmpl',
        ).writeAsStringSync(File('test/data/hard.cmpl').readAsStringSync()),
      );
      await start(t);
      await t.tap(
        find.descendant(
          of: find.byType(Sidebar),
          matching: find.text('hard.cmpl'),
        ),
      );
      await until(t, () => state.model == 'hard.cmpl');
      await t.tap(find.text('Lösen'));
      await until(t, () => state.output.text.contains('B&B'));
      await shot(t, '9-running');
      await t.tap(find.text('Abbrechen'));
      await until(t, () => !state.running);
      expect(state.status, RunStatus.cancelled);
      expect(find.textContaining('Abgebrochen'), findsOneWidget);
      await finish(t);
    },
    skip: home == null,
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets('dark look and files opened last', (t) async {
    for (final f in Directory('test/data/excel').listSync().whereType<File>()) {
      f.copySync('${dir.path}/${f.uri.pathSegments.last}');
    }
    final other = Directory.systemTemp.createTempSync('other');
    addTearDown(() => other.deleteSync(recursive: true));
    File('${other.path}/small.cmpl').writeAsStringSync('var:\n x: real;\n');
    await start(t);
    Color back() =>
        t.widget<Material>(find.byType(Material).first).color ??
        Theme.of(t.element(find.byType(MainScreen))).colorScheme.surface;
    final light = Theme.of(t.element(find.byType(MainScreen))).brightness;
    expect(light, Brightness.light);
    final before = back();

    // as the system, then fixed
    t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(t.platformDispatcher.clearAllTestValues);
    await t.pump();
    expect(Ui.dark, isTrue);
    expect(back(), isNot(before));
    state.setLook(ThemeMode.light);
    await t.pump();
    expect(Ui.dark, isFalse);
    state.setLook(ThemeMode.dark);
    await t.pump();
    expect(Ui.dark, isTrue);
    await shot(t, 'dark-model');
    for (final f in ['transport.cdat', 'transport.xdat', 'transport.xlsx']) {
      state.open(
        f,
      ); // not in runAsync: the view may already be reading the file
      await until(t, () => state.currentFile!.name == f);
      await shot(t, 'dark-$f');
    }

    // settings: a wrong address is refused, the entries are saved
    await t.tap(find.byTooltip('Einstellungen'));
    await t.pumpAndSettle();
    final fields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await t.enterText(fields.first, 'ftp://server');
    await t.enterText(fields.last, 'key-1');
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    expect(find.textContaining('http://'), findsOneWidget);
    expect(state.apiKey, '');
    await t.enterText(fields.first, 'https://cmpl.example.org/v1');
    await t.pumpAndSettle();
    await shot(t, 'dark-settings');
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(state.serverUrl, 'https://cmpl.example.org/v1');
    expect(state.apiKey, 'key-1');

    state.setLook(ThemeMode.system);
    t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await t.pump();
    expect(Ui.dark, isFalse);

    // the last file first, each one once
    await t.runAsync(() => state.open('transport.cdat'));
    expect(state.recentFiles.map((f) => f.name).take(3), [
      'transport.cdat',
      'transport.xlsx',
      'transport.xdat',
    ]);
    expect(state.recentFiles.toSet().length, state.recentFiles.length);
    await t.runAsync(() => state.openProject(other.path));
    await t.pump();
    expect(state.recentFiles.first.name, 'small.cmpl');
    expect(state.recent, [other.path, dir.path]);

    // the list below the project name has a heading
    await t.tap(find.byIcon(Icons.folder_outlined));
    await t.pumpAndSettle();
    expect(find.text('ZULETZT GEÖFFNETE ORDNER'), findsOneWidget);
    await shot(t, 'recent-projects');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();

    // from the menu into the other project
    await t.tap(find.text('Ablage'));
    await t.pumpAndSettle();
    await t.tap(find.text('Zuletzt geöffnet'));
    await t.pumpAndSettle();
    await shot(t, 'recent-menu');
    await t.tap(find.textContaining('transport.xlsx –'));
    await until(t, () => state.currentFile?.name == 'transport.xlsx');
    expect(state.directory, dir.path);

    // a file that is gone leaves the list
    File('${other.path}/small.cmpl').deleteSync();
    final gone = state.recentFiles.firstWhere((f) => f.name == 'small.cmpl');
    expect(await t.runAsync(() => state.recentExists(gone)), isFalse);
    expect(state.recentFiles, isNot(contains(gone)));
    await t.runAsync(state.clearRecent);
    await t.pump();
    expect(state.recentFiles, isEmpty);
    expect(state.recent, [dir.path]);
    await finish(t);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('version of the app and of cmpl', (t) async {
    expect(
      File('pubspec.yaml').readAsStringSync(),
      contains('version: $appVersion+'),
    );
    await start(t);
    final context = t.element(find.byType(MainScreen));
    await t.runAsync(() async {
      unawaited(showAbout(context, state));
      await state.backend.version();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pumpAndSettle();
    expect(find.text('Cmpl Studio $appVersion'), findsOneWidget);
    if (home != null) {
      expect(find.textContaining('Enthält CMPL '), findsOneWidget);
    }
    for (final url in ['CmplIde', 'Cmpl2', 'pyCmpl', 'CmplServer']) {
      expect(find.text('github.com/MikeSteglich/$url'), findsOneWidget);
    }
    expect(find.textContaining('Coliop'), findsNothing);
    expect(find.text('Claude (Anthropic)'), findsNWidgets(2));
    expect(find.textContaining('Katrin Kampe'), findsOneWidget);
    await shot(t, 'about');
    await finish(t);
  });

  testWidgets('results over the full height', (t) async {
    await start(t);
    if (home != null) await t.runAsync(state.solve);
    await finish(t);
    state.showTab(ResultTab.solution);
    await t.pump();
    double low() => t.getSize(find.byType(ResultsPanel)).height;
    final editor = find.byType(CodeEditor);
    final height = low();
    await t.tap(editor);
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.byTooltip('Ergebnisse groß anzeigen'));
    await t.pump();
    expect(low(), greaterThan(height + 200));
    expect(editor, findsNothing);
    expect(
      find.byTooltip('Modell wieder anzeigen').hitTestable(),
      findsOneWidget,
    );
    await shot(t, 'results-full');
    // keys do not reach the hidden text, those of the menus still work
    final text = state.current!.text;
    await t.sendKeyEvent(LogicalKeyboardKey.backspace);
    await t.pump();
    expect(state.current!.text, text);
    Future<void> press() async {
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyE);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pump();
    }

    if (!Platform.isMacOS) {
      await press();
      expect((low(), state.fullResults), (height, false));
      await press();
      expect(state.fullResults, isTrue);
    }
    // the place of a message is in the model
    await t.runAsync(() => state.open(state.model!));
    await t.pump();
    expect((low(), editor.evaluate().length), (height, 1));
    for (final width in [640.0, 900.0, 1100.0, 1366.0, 1700.0]) {
      t.view.physicalSize = Size(width, 700);
      for (final tab in ResultTab.values) {
        state.showTab(tab);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: '$tab, width $width');
        if (tab == ResultTab.solution)
          await shot(t, 'results-${width.toInt()}');
      }
    }
    await finish(t);
  });

  testWidgets('model and data over the full height', (t) async {
    await start(t);
    final editor = find.byType(CodeEditor), panel = find.byType(ResultsPanel);
    double high() => t.getSize(editor).height;
    final height = high();
    await t.tap(find.byTooltip('Modell und Daten groß anzeigen'));
    await t.pump();
    expect(high(), greaterThan(height + 200));
    expect(panel, findsNothing);
    await shot(t, 'model-full');
    // also for the data
    await t.runAsync(() => state.open('transport.cdat'));
    await t.pump();
    expect(panel, findsNothing);
    await shot(t, 'data-full');
    await t.tap(find.byTooltip('Ergebnisse wieder anzeigen'));
    await t.pump();
    expect(panel, findsOneWidget);
    // only one of them is enlarged
    state.toggleDocument();
    state.toggleResults();
    expect((state.fullDocument, state.fullResults), (false, true));
    state.toggleDocument();
    expect((state.fullDocument, state.fullResults), (true, false));
    // the results come back with the next computation
    await t.runAsync(() => state.open('transport.cmpl'));
    await t.runAsync(state.solve);
    await finish(t);
    expect((panel.evaluate().length, high()), (1, height));
    await finish(t);
  });

  testWidgets('toolbar', (t) async {
    await start(t);
    expect(find.widgetWithText(TextButton, 'Öffnen'), findsOneWidget);
    TextButton save() => t.widget(find.widgetWithText(TextButton, 'Speichern'));
    expect(save().onPressed, isNull);
    state.current!.editor.text += '\n# changed';
    await t.pump();
    await t.tap(find.widgetWithText(TextButton, 'Speichern'));
    await until(t, () => state.unsaved.isEmpty);
    await t.pump();
    expect(save().onPressed, isNull);
    await t.tap(find.byTooltip('Weitere Funktionen'));
    await t.pumpAndSettle();
    expect(
      find.widgetWithText(MenuItemButton, 'Über Cmpl Studio'),
      findsOneWidget,
    );
    await shot(t, 'toolbar-more');
    await t.tapAt(const Offset(700, 600));
    await t.pumpAndSettle();
    t.view.physicalSize = const Size(800, 700);
    await t.pumpAndSettle();
    expect(find.byTooltip('Öffnen'), findsOneWidget);
    await shot(t, 'toolbar-narrow');
    for (final width in [640.0, 700.0, 780.0, 1109.0, 1110.0, 1180.0]) {
      t.view.physicalSize = Size(width, 700);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: 'width $width');
    }
    await finish(t);
  });

  testWidgets('language in the toolbar and on the start page', (t) async {
    await start(t);
    Future<void> choose(String now, String next) async {
      await t.tap(find.text(now));
      await t.pumpAndSettle();
      await shot(t, 'language-$next');
      await t.tap(find.widgetWithText(MenuItemButton, next));
      await until(t, () => state.strings.language != now.toLowerCase());
      await t.pumpAndSettle();
    }

    await choose('DE', 'Français');
    expect(state.strings.language, 'fr');
    t.view.physicalSize = const Size(1110, 700);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await shot(t, 'language-toolbar-fr');
    await t.pumpWidget(const SizedBox());
    state.directory = null;
    await t.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('window'),
        child: StudioApp(
          state: state,
          home: MainScreen(state: state),
        ),
      ),
    );
    await t.pumpAndSettle();
    await choose('FR', 'Italiano');
    expect(state.strings.language, 'it');
    await finish(t);
  });

  testWidgets('files of a model hidden in the list', (t) async {
    for (final n in ['transport.xdat', 'other.cdat', 'transport.txt']) {
      File('${dir.path}/$n').writeAsStringSync('');
    }
    await start(t);
    Finder side(String name) =>
        find.descendant(of: find.byType(Sidebar), matching: find.text(name));
    // a project just opened shows only its models
    expect(side('transport.cmpl'), findsOneWidget);
    expect(side('transport.cdat'), findsNothing);
    expect(side('transport.xdat'), findsNothing);
    expect(find.byIcon(Icons.add), findsNothing);
    await shot(t, 'sidebar-start');
    await t.tap(find.byTooltip('Zugehörige Dateien anzeigen').first);
    await t.pump();
    // named in the model, only with its name, neither of them
    expect(side('transport.cdat'), findsOneWidget);
    expect(side('transport.xdat'), findsNothing);
    expect(side('other.cdat'), findsNothing);
    expect(side('transport.txt'), findsNothing);
    await shot(t, 'sidebar-open');
    await t.tap(side('transport.cdat'));
    await until(t, () => state.currentFile!.name == 'transport.cdat');
    await t.tap(find.byTooltip('Zugehörige Dateien ausblenden').first);
    await t.pump();
    expect(side('transport.cdat'), findsNothing);
    expect(side('transport.cmpl'), findsOneWidget);
    expect(state.currentFile!.name, 'transport.cdat', reason: 'stays open');
    await shot(t, 'sidebar-collapsed');

    // the whole list hidden and shown again
    await t.tap(find.byTooltip('Seitenleiste ausblenden'));
    await t.pumpAndSettle();
    expect(find.byType(Sidebar), findsNothing);
    expect(state.prefs.getBool('showSidebar'), isFalse);
    await shot(t, 'sidebar-hidden');
    await t.tap(find.byTooltip('Seitenleiste einblenden'));
    await t.pumpAndSettle();
    expect(find.byType(Sidebar), findsOneWidget);

    // shown until the project is opened again
    await t.tap(find.byTooltip('Zugehörige Dateien anzeigen').first);
    await t.pump();
    expect(side('transport.cdat'), findsOneWidget);
    await t.runAsync(state.refresh);
    await t.pump();
    expect(side('transport.cdat'), findsOneWidget);
    await t.runAsync(() => state.openProject(dir.path));
    await t.pump();
    expect(side('transport.cdat'), findsNothing);

    // a file the model names is in the list at once, a click creates it
    await t.runAsync(() => state.open('transport.cmpl'));
    state.current!.replace(0, 0, '%data more.cdat\n');
    state.expanded.add('transport.cmpl');
    await until(t, () => state.missing.contains('more.cdat'));
    expect(find.text('fehlt'), findsOneWidget);
    await t.tap(side('more.cdat'));
    await t.pumpAndSettle();
    await shot(t, 'missing-file');
    await t.tap(find.text('Neu erzeugen'));
    await until(t, () => state.currentFile?.name == 'more.cdat');
    expect(state.missing, isEmpty);
    await t.pump(const Duration(seconds: 5));
    await finish(t);
  });

  testWidgets('changes by another program', (t) async {
    await start(t);
    await t.runAsync(() => state.open('transport.cdat'));
    final f = File('${dir.path}/transport.cdat');
    final later = DateTime.now().add(const Duration(seconds: 5));
    f
      ..writeAsStringSync('${f.readAsStringSync()}# one\n')
      ..setLastModifiedSync(later);
    expect(await t.runAsync(state.refresh), isEmpty);
    expect(state.current!.text, endsWith('# one\n'));
    expect(state.current!.dirty, isFalse);
    state.current!.replace(0, 0, '# mine\n');
    f
      ..writeAsStringSync('${f.readAsStringSync()}# two\n')
      ..setLastModifiedSync(later.add(const Duration(seconds: 5)));
    expect(await t.runAsync(state.refresh), ['transport.cdat']);
    expect(state.current!.text, startsWith('# mine\n'));
    await finish(t);
  });

  testWidgets(
    'XlsData with its Excel file',
    (t) async {
      for (final f in Directory(
        'test/data/excel',
      ).listSync().whereType<File>()) {
        f.copySync('${dir.path}/${f.uri.pathSegments.last}');
      }
      await start(t);
      Finder side(String name) =>
          find.descendant(of: find.byType(Sidebar), matching: find.text(name));
      Finder sheet(String text) => find.descendant(
        of: find.byType(SheetView),
        matching: find.text(text),
      );
      final field = find.byKey(const ValueKey('formula'));
      Future<void> key(
        LogicalKeyboardKey k, {
        bool command = false,
        bool shift = false,
      }) async {
        if (command) await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await t.sendKeyEvent(k);
        if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        if (command) await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await t.pump();
        await t.pump();
      }

      await t.tap(side('transport-excel.cmpl'));
      await until(t, () => state.model == 'transport-excel.cmpl');
      state.toggleExpanded('transport-excel.cmpl');
      await t.pump();
      await t.tap(side('transport.xdat'));
      await until(t, () => state.workbooks.isNotEmpty);
      final book = state.workbooks['transport.xlsx']!, w = book.workbook;
      await shot(t, '12-excel');
      await t.tap(find.text('c[S,D]'));
      await t.pump();
      await t.pump();
      expect((book.cell, book.end), (('Transport', 4, 2), ('Transport', 6, 5)));
      await shot(t, '13-range');

      // solving writes into the workbook, not into the file
      Future<void> solve() async {
        await t.tap(find.text('Lösen'));
        await until(t, () => state.running);
        await until(t, () => !state.running);
      }

      await solve();
      expect(
        state.status,
        RunStatus.solved,
        reason:
            '${state.messages.map((m) => m.description)} ${state.output.text}',
      );
      final value = state.solutions!.solutions.single.value;
      expect(double.parse(w.raw(('Transport', 15, 2))), closeTo(value, 1e-6));
      expect((book.dirty, state.isOutdated()), (true, false));
      await shot(t, '14-solved');

      // a changed value, typed over the cell
      await t.tap(sheet('6').first);
      await t.pump();
      await t.pump();
      final cell = book.cell!, old = w.raw(cell);
      await t.enterText(field, '0,5');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pump();
      await t.pump();
      expect((w.raw(cell), book.cell!.$2), ('0.5', cell.$2 + 1));
      expect(state.isOutdated(), isTrue);
      await solve();
      expect(state.solutions!.solutions.single.value, lessThanOrEqualTo(value));
      await t.tap(sheet('0,5').first);
      await t.pump();
      await t.pump();
      await key(LogicalKeyboardKey.keyZ, command: true);
      await key(LogicalKeyboardKey.keyZ, command: true);
      expect(w.raw(cell), old);

      // a formula with a reference by mouse, copied with moved references
      book.select(('Transport', 20, 2));
      await t.pump();
      await t.pump();
      await t.tap(sheet('').first, warnIfMissed: false);
      book.select(('Transport', 10, 7));
      await t.pump();
      await t.pump();
      await t.tap(field);
      await t.pump();
      await t.enterText(field, '=SUMME(');
      await t.pump();
      final a = t.getCenter(sheet(w.text(('Transport', 4, 6))).last);
      expect(w.formula(('Transport', 10, 7)), isNull);
      await t.tapAt(a);
      await t.pump();
      final typed = t.widget<TextField>(field).controller!.text;
      expect(typed, matches(r'^=SUMME\([A-Z]+\d+$'));
      await t.enterText(field, '=SUMME(B4:C4)');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pump();
      await t.pump();
      expect(w.formula(('Transport', 10, 7)), 'SUM(B4:C4)');
      String? clip;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (c) async {
          if (c.method == 'Clipboard.setData')
            clip = (c.arguments as Map)['text'] as String;
          return c.method == 'Clipboard.getData' ? {'text': clip} : null;
        },
      );
      await key(LogicalKeyboardKey.arrowUp);
      await key(LogicalKeyboardKey.keyC, command: true);
      await key(LogicalKeyboardKey.arrowDown);
      await key(LogicalKeyboardKey.keyV, command: true);
      expect(w.formula(('Transport', 11, 7)), 'SUM(B5:C5)');
      await key(LogicalKeyboardKey.delete);
      expect(w.formula(('Transport', 11, 7)), isNull);
      clip = 'x\t1,5\n=A4\t2\n';
      book.select(('Transport', 20, 2));
      await t.pump();
      await t.pump();
      await key(LogicalKeyboardKey.keyV, command: true);
      expect(
        [
          for (final k in [(20, 2), (20, 3), (21, 2), (21, 3)])
            w.raw(('Transport', k.$1, k.$2)),
        ],
        ['x', '1.5', 'S1', '2'],
      );

      // a wrong formula stays in the field
      await t.enterText(field, '=SUMME(B4,C4)');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pump();
      expect(find.textContaining('ist nicht lesbar'), findsOneWidget);
      await key(LogicalKeyboardKey.escape);
      expect(find.textContaining('ist nicht lesbar'), findsNothing);

      // another range for a parameter and back
      final d = state.current!, xdat = d.text;
      await t.tap(find.text('a[S]'));
      await t.pump();
      await t.pump();
      await key(LogicalKeyboardKey.arrowDown, shift: true);
      await t.pump();
      await t.tap(find.text('F4:F7').last);
      await t.pump();
      expect(d.text, xdat.replaceFirst('F4:F6', 'F4:F7'));
      await solve();
      expect((state.status, state.messages.single.line), (RunStatus.failed, 9));
      expect(d.table, isFalse, reason: 'the place is shown in the text');
      await t.tap(find.text('Formular'));
      await t.pump(const Duration(milliseconds: 200));
      book.undo();
      await t.pump();
      expect(d.text, xdat);

      // save, read again
      File('${dir.path}/~\$transport.xlsx').writeAsStringSync('');
      expect(await t.runAsync(() => state.openInExcel(state.unsaved)), [
        'transport.xlsx',
      ]);
      await t.runAsync(state.saveAll);
      expect(state.unsaved, isEmpty);
      final again = Workbook(
        File('${dir.path}/transport.xlsx').readAsBytesSync(),
      );
      for (var r = 1; r < 25; r++) {
        for (var c = 1; c < 9; c++) {
          expect(
            again.raw(('Transport', r, c)),
            w.raw(('Transport', r, c)),
            reason: '$r $c',
          );
        }
      }
      await t.tap(side('transport.xlsx'));
      await until(t, () => state.currentBook != null);
      await shot(t, '15-book');
      await finish(t);
    },
    skip: home == null,
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets('cells of an XlsData element with the mouse', (t) async {
    File('test/data/excel/sheets.xlsx').copySync('${dir.path}/sheets.xlsx');
    final text = File('test/data/excel/transport.xdat')
        .readAsStringSync()
        .replaceAll('\r\n', '\n')
        .replaceFirst('transport.xlsx', 'sheets.xlsx');
    File('${dir.path}/sheets.xdat').writeAsStringSync(text);
    await start(t);
    await t.runAsync(() => state.open('sheets.xdat'));
    await until(t, () => state.workbooks.isNotEmpty);
    final book = state.workbooks['sheets.xlsx']!, d = state.current!;
    final name = find.byKey(const ValueKey('xls.name'));
    final cells = find.byKey(const ValueKey('xls.cells'));
    String value(Finder f) => t.widget<TextField>(f).controller!.text;
    Finder cell(String text) =>
        find.descendant(of: find.byType(SheetView), matching: find.text(text));
    Future<void> drag(Offset from, Offset to) async {
      final g = await t.startGesture(from, kind: PointerDeviceKind.mouse);
      await t.pump();
      await g.moveTo(Offset.lerp(from, to, 0.5)!);
      await t.pump();
      await g.moveTo(to);
      await t.pump();
      await g.up();
      await g.removePointer();
      await t.pumpAndSettle();
    }

    book.select(('Transport', 1, 1));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Bereich hinzufügen').first);
    await t.pumpAndSettle();
    expect((value(name), value(cells)), ('', ''));
    final s1 = t.getCenter(cell('S1').first),
        s3 = t.getCenter(cell('S3').first);
    await drag(s1, s3);
    final a = value(cells);
    expect(parseReference(a, 'Transport'), isNotNull);
    expect(a, matches(RegExp(r'^[A-Z]\d+:[A-Z]\d+$')));
    expect(book.cell, ('Transport', 1, 1), reason: 'selection stays');
    await drag(s3, s1);
    expect(value(cells), a, reason: 'backwards');
    await shot(t, '19-pick');

    // cells of another sheet
    await t.tap(cell('Variante 2'));
    await t.pumpAndSettle();
    await drag(s1, s3);
    expect(value(cells), "'Variante 2'!$a");
    await t.enterText(name, 'T set');
    await t.pumpAndSettle();
    await t.enterText(cells, 'Quatsch!A1');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.textContaining('Das Blatt Quatsch'), findsOneWidget);
    await t.enterText(cells, 'A1:');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect((name, d.text), (name, text), reason: 'unreadable');
    await drag(s1, s3);
    await t.ensureVisible(find.text('OK'));
    await t.pumpAndSettle();
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    expect(name, findsNothing);
    expect(book.pick, isNull);
    final line = d.text.split('\n').firstWhere((l) => l.contains('T set'));
    expect(line.trim(), endsWith("T set < 'Variante 2'!$a >"));
    expect(
      XlsDataPlan.read(await state.lib, d.text).ranges.map((r) => r.sheet),
      contains('Variante 2'),
    );

    // change it, then cancel another change
    await t.ensureVisible(find.byTooltip('Bereich ändern'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Bereich ändern'));
    await t.pumpAndSettle();
    expect(value(name), 'T');
    await t.tapAt(s1);
    await t.pumpAndSettle();
    final one = value(cells);
    expect(one, "'Variante 2'!${a.split(':').first}");
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.tapAt(s3);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.pumpAndSettle();
    expect(value(cells), "'Variante 2'!$a");
    await t.tapAt(s1);
    await t.pumpAndSettle();
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(d.text, contains('T set < $one >'));
    final before = d.text;
    await t.ensureVisible(find.byTooltip('Bereich ändern'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Bereich ändern'));
    await t.pumpAndSettle();
    await t.tapAt(s3);
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect((name, d.text, book.pick), (name, before, null));
    expect(name, findsNothing);

    // open fields do not survive undoing their element
    await t.ensureVisible(find.byTooltip('Bereich ändern'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Bereich ändern'));
    await t.pumpAndSettle();
    book.undo();
    await t.pumpAndSettle();
    expect(name, findsNothing);
    book.undo();
    await t.pumpAndSettle();
    expect((d.text, book.pick), (text, null));
    await finish(t);
  });

  testWidgets('sets, parameters and outputs of an XlsData file', (t) async {
    File('test/data/excel/transport.xlsx').copySync('${dir.path}/t.xlsx');
    File(
      '${dir.path}/t.xdat',
    ).writeAsStringSync('source\nfile < t.xlsx >\nsheet < Transport >\n');
    File('${dir.path}/t.cmpl').writeAsStringSync(
      File(
        'test/data/excel/transport-excel.cmpl',
      ).readAsStringSync().replaceFirst('transport.xdat', 't.xdat'),
    );
    await start(t);
    t.view.physicalSize = const Size(1280, 1200);
    await t.runAsync(() => state.open('t.xdat'));
    await until(t, () => state.workbooks.isNotEmpty);
    final d = state.current!;
    final name = find.byKey(const ValueKey('xls.name'));
    final cells = find.byKey(const ValueKey('xls.cells'));
    // what is chosen in the form
    String line() => [
      for (final h in t.widgetList<Halves>(find.byType(Halves)))
        h.value ? h.first : h.second,
      for (final x in t.widgetList<Pill>(find.byType(Pill)))
        if (x.chosen) x.text,
      for (final k in t.widgetList<KeyField>(find.byType(KeyField))) k.value,
    ].join(' ');
    Future<void> tap(Finder f) async {
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    Future<void> add(int section, String n, String c) async {
      await tap(find.byTooltip('Bereich hinzufügen').at(section));
      if (n.isNotEmpty) await t.enterText(name, n);
      await t.enterText(cells, c);
      await t.pumpAndSettle();
    }

    // the area of the form gets another width, which is kept
    final splitter = find.byKey(const ValueKey('form.splitter'));
    final x = t.getCenter(splitter).dx;
    await t.drag(splitter, const Offset(60, 0), kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    expect(t.getCenter(splitter).dx, greaterThan(x + 30));
    expect(state.size('form', 0), greaterThan(280));
    state.setSize('form', 10);
    await t.pumpAndSettle();
    expect(t.getCenter(splitter).dx, lessThan(x), reason: 'not too narrow');
    expect(t.takeException(), isNull);
    state.setSize('form', 250);
    await t.pumpAndSettle();

    // the first one is a set, in a single row its cells or one entry
    await add(0, 'S', 'A4:A6');
    expect(line(), 'Menge');
    await tap(find.text('OK'));
    await add(0, 'D', 'B3:E3');
    expect(line(), 'Parameter', reason: 'now a parameter, no set fits');
    expect(find.textContaining('Keine Mengen passen zu 1 × 4'), findsOneWidget);
    await tap(find.text('Menge'));
    expect(line(), 'Menge 4 Einträge');
    await tap(find.text('1 Eintrag mit 4 Teilen'));
    expect(line(), 'Menge 1 Eintrag mit 4 Teilen');
    await tap(find.text('4 Einträge'));
    await t.enterText(cells, 'A4:B6');
    await t.pumpAndSettle();
    expect(line(), 'Menge');
    await t.enterText(cells, 'B3:E3');
    await tap(find.text('OK'));

    // parameters
    await add(0, 'c', 'B4:E6');
    expect(line(), 'Parameter S D');
    expect(
      find.byTooltip('Passt: Zeilen (3) = S, Spalten (4) = D'),
      findsOneWidget,
    );
    await shot(t, '20-parameter');
    await tap(find.byIcon(Icons.close).last);
    expect(line(), 'Parameter S');
    expect(find.textContaining('S passt nicht'), findsOneWidget);
    await tap(find.byTooltip('Menge hinzufügen'));
    await tap(find.text('D').last);
    await tap(find.text('OK'));
    await add(0, 'a[S]', 'F4:F6'); // typed as in the file
    expect(t.widget<TextField>(name).controller!.text, 'a');
    await tap(find.text('OK'));
    await add(0, 'b', 'B7:E7');
    await tap(find.text('OK'));

    // outputs
    await add(1, 'x', 'B10:E12');
    expect(line(), 'Werte S D activity');
    await tap(find.byKey(const ValueKey('xls.attribute')));
    await shot(t, '21-attributes');
    await tap(find.text('marginal'));
    expect(line(), 'Werte S D marginal');
    await tap(find.byKey(const ValueKey('xls.attribute')));
    await tap(find.text('activity').last);
    await tap(find.text('OK'));
    await tap(find.byTooltip('Bereich hinzufügen').at(1));
    await tap(find.text('Info zur Lösung'));
    expect(name, findsNothing);
    await t.enterText(cells, 'B16');
    expect(
      t.getCenter(find.byKey(const ValueKey('xls.info'))).dy,
      lessThan(t.getCenter(cells).dy),
      reason: 'what is written comes before the cell',
    );
    await tap(find.byKey(const ValueKey('xls.info')));
    await shot(t, '22-info');
    await tap(find.text('objStatus'));
    expect(line(), 'Info zur Lösung objStatus');
    await tap(find.text('OK'));
    expect(d.text, '''
source
file < t.xlsx >
sheet < Transport >

input
S set < A4:A6 >
D set < B3:E3 >
c[S,D] < B4:E6 >
a[S] < F4:F6 >
b[D] < B7:E7 >

output
x[S,D].activity < B10:E12 >
objStatus < B16 >
''');

    // opened and taken over again nothing changes
    final text = d.text;
    for (final n in ['D set', 'c[S,D]', 'x[S,D].activity', 'objStatus']) {
      await tap(find.text(n));
      await tap(find.byTooltip('Bereich ändern'));
      await tap(find.text('OK'));
      expect(d.text, text, reason: n);
    }
    await tap(find.text('Lösen'));
    await until(t, () => state.running);
    await until(t, () => !state.running);
    expect(state.messages, isEmpty);
    expect(state.status, RunStatus.solved);
    await finish(t);
  }, skip: home == null);

  testWidgets('new sets and parameters of a CmplData file', (t) async {
    File('${dir.path}/n.cdat').writeAsStringSync('');
    await start(t);
    t.view.physicalSize = const Size(1280, 1200);
    await t.runAsync(() => state.open('n.cdat'));
    await t.pumpAndSettle();
    final d = state.current!;
    final name = find.byKey(const ValueKey('data.name'));
    final paste = find.byKey(const ValueKey('data.paste'));
    // what is chosen in the form
    String line() => [
      for (final h in t.widgetList<Halves>(find.byType(Halves)))
        h.value ? h.first : h.second,
      for (final x in t.widgetList<Pill>(find.byType(Pill)))
        if (x.chosen) x.text,
      for (final k in t.widgetList<KeyField>(find.byType(KeyField))) k.value,
    ].join(' ');
    DataGridState grid() => t.state(find.byType(DataGrid));
    Future<void> tap(Finder f) async {
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    Future<void> add(String n, [String? values]) async {
      await tap(find.byTooltip('Neues Element'));
      await t.enterText(name, n);
      if (values != null) await t.enterText(paste, values);
      await t.pumpAndSettle();
    }

    await add('S', 'Berlin\nHamburg\nBad Doberan\n');
    expect(line(), 'Menge');
    await tap(find.text('OK'));
    await add('D');
    await tap(find.text('Menge'));
    await t.enterText(paste, 'Nord\tOst\tSüd\tWest\n');
    await t.pumpAndSettle();
    expect(line(), 'Menge 4 Einträge');
    await tap(find.text('1 Eintrag mit 4 Teilen'));
    expect(line(), 'Menge 1 Eintrag mit 4 Teilen');
    await tap(find.text('4 Einträge'));
    await tap(find.text('OK'));
    await add('E');
    await tap(find.text('Menge'));
    await tap(find.text('2'));
    expect(line(), 'Menge 2');
    await t.enterText(paste, 'P1\tW1\nP1\tW2\nP2\tW1');
    await tap(find.text('OK'));

    // values pasted, the sets follow
    await add('c', '8\t6\t10\t9\n9\t12\t13\t7,5\n1.014,5\t9\t16\t5\n');
    expect(line(), 'Parameter S,D');
    await shot(t, '23-pasted');
    await tap(find.text('OK'));
    expect(d.text, '''
S set < Berlin Hamburg "Bad Doberan" >
D set < Nord Ost Süd West >
E set[2] <
  P1 W1
  P1 W2
  P2 W1
>
c[S,D] <
  8 6 10 9
  9 12 13 7.5
  1014.5 9 16 5
>
''');

    // the sets chosen, the values changed in the table before it is taken over
    await add('S');
    expect(find.text('Den Namen S gibt es schon.'), findsOneWidget);
    await t.enterText(name, 'f');
    await t.pumpAndSettle();
    expect(line(), 'Parameter');
    for (final n in ['S', 'D']) {
      await tap(find.byTooltip('Menge hinzufügen'));
      await tap(find.text(n).last);
    }
    expect(line(), 'Parameter S D');
    expect(grid().widget.rowCount, 3);
    await shot(t, '24-preview');
    grid().widget.onEdit!([const CellEdit(1, 2, '4,5')]);
    await t.pumpAndSettle();
    await t.enterText(name, 'g');
    await t.pumpAndSettle();
    expect(grid().widget.text(1, 2), '4.5', reason: 'values stay');
    expect(d.text, isNot(contains('g[S')));
    await tap(find.text('OK'));
    expect(
      d.text,
      endsWith('g[S,D] <\n  0 0 0 0\n  0 4.5 0 0\n  0 0 0 0\n>\n'),
    );

    // only some values, and nothing of a cancelled one
    await add('h[E]');
    await tap(find.text('Nur einzelne Werte angeben, sonst'));
    await t.enterText(find.byKey(const ValueKey('data.other')), '1,5');
    await t.pumpAndSettle();
    expect(line(), 'Parameter E');
    await tap(find.text('OK'));
    expect(d.text, endsWith('h[E] = 1.5 indices <\n>\n'));
    final text = d.text;
    await add('z');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect((d.text, name.evaluate().length), (text, 0));

    // a single value, then as cmpl reads the file
    await add('n', '12');
    await tap(find.text('OK'));
    expect(d.text, endsWith('n < 12 >\n'));
    d.editor.undo();
    await t.pumpAndSettle();
    expect(d.text, text, reason: 'one step');
    if (home != null) {
      final file = Directory.systemTemp.createTempSync('cdat');
      addTearDown(() => file.deleteSync(recursive: true));
      File('${file.path}/n.cdat').writeAsStringSync(d.text);
      File('${file.path}/n.cmpl').writeAsStringSync(
        '%data n.cdat\npar:\n echo(c["Bad Doberan","Nord"]+g["Hamburg","Ost"]);\n'
        ' echo(h["P2","W1"]);\n',
      );
      final r = await t.runAsync(
        () => Process.run('$home/bin/cmpl', [
          'n.cmpl',
        ], workingDirectory: file.path),
      );
      expect(
        '${r!.stdout}${r.stderr}',
        allOf(contains('1019'), contains('1.5')),
      );
    }
    await finish(t);
  });

  testWidgets('sheet of the XlsData file', (t) async {
    File('test/data/excel/sheets.xlsx').copySync('${dir.path}/sheets.xlsx');
    final text = File('test/data/excel/transport.xdat')
        .readAsStringSync()
        .replaceAll('\r\n', '\n')
        .replaceFirst('transport.xlsx', 'sheets.xlsx');
    File('${dir.path}/sheets.xdat').writeAsStringSync(text);
    File('${dir.path}/sheets.cmpl').writeAsStringSync(
      File(
        'test/data/excel/transport-excel.cmpl',
      ).readAsStringSync().replaceFirst('transport.xdat', 'sheets.xdat'),
    );
    await start(t);
    Finder cell(String text) =>
        find.descendant(of: find.byType(SheetView), matching: find.text(text));
    await t.runAsync(() => state.open('sheets.xdat'));
    await until(t, () => state.workbooks.isNotEmpty);
    final book = state.workbooks['sheets.xlsx']!, d = state.current!;
    expect(book.workbook.sheets, ['Hinweise', 'Transport', 'Variante 2']);
    expect(book.sheet, 'Transport', reason: 'not the first sheet');
    expect(cell('Transportplanung'), findsOneWidget);

    // chosen in the form
    await t.tap(find.byTooltip('Blatt wählen'));
    await t.pumpAndSettle();
    await shot(t, '17-sheets');
    await t.tap(find.text('Variante 2').last);
    await t.pumpAndSettle();
    expect(d.text, text.replaceFirst('< Transport >', '< Variante 2 >'));
    expect(book.sheet, 'Variante 2');
    await t.tap(find.text('c[S,D]'));
    await t.pumpAndSettle();
    expect(book.cell, ('Variante 2', 4, 2));
    await shot(t, '18-sheet');
    book.undo();
    await t.pumpAndSettle();
    expect((d.text, book.sheet), (text, 'Transport'));

    // another sheet looked at stays until the file is opened again
    await t.tap(cell('Hinweise'));
    await t.pumpAndSettle();
    expect(cell('Hinweise zum Modell'), findsOneWidget);
    await t.runAsync(() => state.open('sheets.cmpl'));
    await t.pumpAndSettle();
    await t.runAsync(() => state.open('sheets.xdat'));
    await t.pumpAndSettle();
    expect(book.sheet, 'Transport');

    // without %sheet the choice adds the line
    d.replace(
      0,
      d.text.length,
      text.replaceFirst('%sheet < Transport >\n', ''),
    );
    await t.pumpAndSettle();
    expect(book.sheet, 'Hinweise');
    await t.tap(find.byTooltip('Blatt wählen'));
    await t.pumpAndSettle();
    await t.tap(find.text('Transport').last);
    await t.pumpAndSettle();
    expect(d.text, text);
    expect(book.sheet, 'Transport');

    // the same in a file without % and @
    final plain = text.replaceAll(RegExp('[%@]'), '');
    d.replace(
      0,
      d.text.length,
      plain.replaceFirst('sheet < Transport >\n', ''),
    );
    await t.pumpAndSettle();
    expect(book.sheet, 'Hinweise');
    await t.tap(find.byTooltip('Blatt wählen'));
    await t.pumpAndSettle();
    await t.tap(find.text('Transport').last);
    await t.pumpAndSettle();
    expect(d.text, plain);
    expect(book.sheet, 'Transport');
    await t.tap(find.text('Lösen'));
    await until(t, () => state.running);
    await until(t, () => !state.running);
    expect(state.messages, isEmpty);
    expect(state.status, RunStatus.solved);
    await finish(t);
  });

  testWidgets('no solution, no objective, Excel data', (t) async {
    await start(t);
    Future<RunStatus> solve(String name, String text) async {
      await t.runAsync(() => state.createFile(name, text));
      await t.runAsync(state.solve);
      await finish(t);
      return state.status;
    }

    const infeasible =
        'var:\n x: integer[0..5];\nobj:\n x -> max;\ncon:\n x >= 7;\n';
    expect(await solve('a.cmpl', infeasible), RunStatus.noSolution);
    state.showTab(ResultTab.solution);
    await t.pump();
    expect(find.text('Zielfunktion'), findsOneWidget);
    expect(
      await solve('b.cmpl', infeasible.replaceFirst('integer', 'real')),
      RunStatus.noSolution,
    );
    expect(await solve('c.cmpl', 'par:\n echo("Hallo");\n'), RunStatus.done);
    expect(state.output.text, contains('Hallo'));
    expect(await solve('d.cmpl', '%xlsdata\n'), RunStatus.failed);
    expect(state.messages.single.description, 'Die Datei d.xdat fehlt.');
  }, skip: home == null);

  testWidgets('Ctrl+S in the editor saves', (t) async {
    await start(t);
    final d = state.current!;
    await t.tap(find.byType(CodeEditor));
    await t.pump(const Duration(milliseconds: 400));
    d.editor.text = '# saved\n${d.text}';
    await t.pump();
    expect(d.dirty, isTrue);
    await t.runAsync(() async {
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyS);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      for (var i = 0; i < 100 && d.dirty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    });
    expect(d.dirty, isFalse);
    expect(file(d.name), startsWith('# saved'));
    await t.pump(const Duration(seconds: 1));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  for (final platform in [TargetPlatform.windows, TargetPlatform.macOS]) {
    testWidgets('zoom with the keyboard', (t) async {
      await start(t);
      final mac = platform == TargetPlatform.macOS;
      final command = mac
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      Future<double> press(LogicalKeyboardKey k) async {
        await t.sendKeyDownEvent(command);
        await t.sendKeyEvent(k);
        await t.sendKeyUpEvent(command);
        await t.pump();
        return state.zoom;
      }

      final text = find.text('Lösen');
      final width = t.getRect(text).width;
      // the main keys belong to the menu bar of the system on macOS
      final (plus, minus) = mac
          ? (LogicalKeyboardKey.numpadAdd, LogicalKeyboardKey.numpadSubtract)
          : (LogicalKeyboardKey.equal, LogicalKeyboardKey.minus);
      // + of a German keyboard cannot be simulated: it has to be bound
      bool isPlus(ShortcutActivator? a) =>
          a is SingleActivator &&
          a.trigger == LogicalKeyboardKey.add &&
          (mac ? a.meta : a.control) &&
          !a.shift;
      if (mac) {
        final bar = t.widget<PlatformMenuBar>(find.byType(PlatformMenuBar));
        final items = bar.menus
            .expand((m) => m.descendants)
            .expand((i) => [i, ...i.members]);
        final item = items.singleWhere((i) => isPlus(i.shortcut));
        expect(item.label, 'Vergrößern');
      } else {
        final keys = t
            .widgetList<CallbackShortcuts>(find.byType(CallbackShortcuts))
            .expand((c) => c.bindings.keys);
        expect(keys.where(isPlus), hasLength(1));
      }
      expect(await press(plus), 1.1);
      expect(await press(LogicalKeyboardKey.equal), 1.25);
      expect(await press(plus), 1.5);
      expect(t.getRect(text).width, closeTo(width * 1.5, 0.1));
      expect(t.takeException(), isNull);
      await shot(t, mac ? '10-zoom' : '11-zoom');

      // clicks are still at their place
      state.setSize('results', 120);
      state.toggleExpanded('transport.cmpl');
      await t.pump();
      await t.tap(
        find.descendant(
          of: find.byType(Sidebar),
          matching: find.text('transport.cdat'),
        ),
      );
      await until(t, () => state.current!.name == 'transport.cdat');
      await t.tap(find.text('c[S,D]'));
      await t.pump();
      await t.tap(find.text('13'));
      await t.pump();
      expect(t.state<DataGridState>(find.byType(DataGrid).first).row, 1);
      expect(state.current!.element, 'c');
      expect(await press(minus), 1.25);
      for (var i = 0; i < 9; i++) {
        await press(plus);
      }
      expect(state.zoom, AppState.zooms.last);
      expect(t.takeException(), isNull);
      for (var i = 0; i < 14; i++) {
        await press(minus);
      }
      expect(state.zoom, AppState.zooms.first);
      expect(t.takeException(), isNull);
      expect(
        await press(
          mac ? LogicalKeyboardKey.numpad0 : LogicalKeyboardKey.digit0,
        ),
        1,
      );
      expect(state.current!.dirty, isFalse);
      await finish(t);
    }, variant: TargetPlatformVariant.only(platform));
  }

  testWidgets('missing cmpl is reported', (t) async {
    await start(t);
    final s = AppState(
      state.prefs,
      LocalBackend(null),
      state.files,
      state.strings,
    );
    await t.runAsync(() => s.openProject(dir.path));
    await t.runAsync(s.solve);
    expect((s.status, s.failure), (RunStatus.failed, 'cmplNotFound'));
    await finish(t);
  });
}
