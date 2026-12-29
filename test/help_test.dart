/// Short help: the same topics in every language, models that can be solved, the window with search, links and F1.
/// The models are solved with CMPLHOME.
library;

import 'dart:io';

import 'package:cmpl_ide/app_state.dart';
import 'package:cmpl_ide/backend/backend_local_io.dart';
import 'package:cmpl_ide/backend/files_io.dart';
import 'package:cmpl_ide/i18n/strings.dart';
import 'package:cmpl_ide/model/help_text.dart';
import 'package:cmpl_ide/ui/help.dart';
import 'package:cmpl_ide/ui/main_screen.dart';
import 'package:cmpl_ide/ui/studio_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

List<HelpTopic> help(String l) =>
    parseHelp(File('assets/help/$l.md').readAsStringSync());

void main() {
  final home = Platform.environment['CMPLHOME'];
  final en = help('en');

  test('parts of a line', () {
    expect(helpSpans('a `b*` **c `d`** [e](#f).'), [
      (text: 'a ', bold: false, code: false, link: null),
      (text: 'b*', bold: false, code: true, link: null),
      (text: ' ', bold: false, code: false, link: null),
      (text: 'c ', bold: true, code: false, link: null),
      (text: 'd', bold: true, code: true, link: null),
      (text: ' ', bold: false, code: false, link: null),
      (text: 'e', bold: false, code: false, link: 'f'),
      (text: '.', bold: false, code: false, link: null),
    ]);
    expect(helpSpans('[a](https://b.c/d)'), [
      (text: 'a', bold: false, code: false, link: 'https://b.c/d'),
    ]);
    expect(wordAt('  sum{ i in S }', 5), 'sum');
    expect(wordAt('%opt x', 0), '');
    expect(wordAt('', 0), '');
    expect(helpTopicOf('sum'), 'loops');
    expect(helpTopicOf('abc'), isNull);
  });

  test('every language has the same topics', () {
    final ids = [for (final t in en) t.id];
    expect(ids.toSet(), hasLength(ids.length));
    for (final l in supportedLanguages) {
      final topics = help(l);
      expect([for (final t in topics) t.id], ids, reason: l);
      for (final (i, t) in topics.indexed) {
        expect(
          [for (final b in t.blocks) b.kind],
          [for (final b in en[i].blocks) b.kind],
          reason: '$l ${t.id}',
        );
        for (final (j, b) in t.blocks.indexed) {
          final reason = '$l ${t.id}: ${b.texts}';
          // the programs are the same, and so are the words of CMPL
          if (b.kind == HelpKind.code) {
            expect(b.texts, en[i].blocks[j].texts, reason: reason);
          }
          final spans = [for (final x in b.texts) ...helpSpans(x)];
          final original = [
            for (final x in en[i].blocks[j].texts) ...helpSpans(x),
          ];
          Set<String> code(List<HelpSpan> s) => {
            for (final x in s)
              if (x.code) x.text,
          };
          Set<String?> links(List<HelpSpan> s) => {for (final x in s) x.link};
          if (b.kind != HelpKind.code) {
            expect(code(spans), code(original), reason: reason);
            expect(links(spans), links(original), reason: reason);
            expect(
              ids,
              containsAll(
                links(spans).nonNulls.where((x) => !x.startsWith('https://')),
              ),
              reason: reason,
            );
            for (final x in spans.where((x) => !x.code)) {
              expect(x.text, isNot(contains('`')), reason: reason);
              expect(x.text, isNot(contains('**')), reason: reason);
            }
          }
        }
      }
    }
  });

  test('the models can be solved', () {
    final dir = Directory.systemTemp.createTempSync('help');
    addTearDown(() => dir.deleteSync(recursive: true));
    final models = [
      for (final t in en)
        for (final b in t.blocks)
          if (b.result != null) b,
    ];
    expect(models, isNotEmpty);
    for (final b in models) {
      File('${dir.path}/m.cmpl').writeAsStringSync(b.texts[0]);
      final r = Process.runSync('$home/bin/cmpl', [
        'm.cmpl',
      ], workingDirectory: dir.path);
      expect(
        r.stdout,
        matches(RegExp('Objective value +${RegExp.escape(b.result!)} ')),
        reason: b.texts[0],
      );
      expect(r.stdout, isNot(contains('warning (')), reason: b.texts[0]);
    }
  }, skip: home == null ? 'CMPLHOME is not set' : false);

  for (final l in supportedLanguages) {
    testWidgets('all topics are shown: $l', (t) async {
      // narrow, and with the wide letters of the test font: nothing may overflow
      t.view.physicalSize = const Size(900, 600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final s = (await t.runAsync(() => Strings.load(l)))!;
      await t.pumpWidget(const MaterialApp(home: Scaffold()));
      await t.runAsync(() async {
        // ignore: unawaited_futures
        showHelp(t.element(find.byType(Scaffold)), s);
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await t.pumpAndSettle();
      for (final topic in help(l)) {
        await t.scrollUntilVisible(
          find.widgetWithText(InkWell, topic.title),
          40,
          scrollable: find.descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          ),
        );
        await t.tap(find.widgetWithText(InkWell, topic.title));
        await t.pump();
        expect(find.text(topic.title), findsNWidgets(2), reason: topic.id);
      }
    });
  }

  testWidgets('F1, search and links', (t) async {
    t.view.physicalSize = const Size(1280, 820);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({'language': 'en'});
    final dir = Directory.systemTemp.createTempSync('help');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/m.cmpl').writeAsStringSync('par: a := sum(1);\n');
    late AppState state;
    await t.runAsync(() async {
      state = await AppState.create(
        backend: LocalBackend(null),
        files: LocalFiles(),
      );
      await state.openProject(dir.path);
    });
    await t.pumpWidget(
      StudioApp(
        state: state,
        home: MainScreen(state: state),
      ),
    );
    await t.pump();
    Future<void> f1() async {
      await t.runAsync(() async {
        await t.sendKeyEvent(LogicalKeyboardKey.f1);
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
    }

    // the title of the topic shown is there a second time
    Finder shown(String id) =>
        find.text(en.firstWhere((x) => x.id == id).title);
    await f1();
    expect(shown('start'), findsNWidgets(2));

    await t.enterText(find.byType(TextField).last, 'BUNDLE cmplz');
    await t.pump();
    expect(shown('files'), findsNWidgets(2));
    expect(shown('start'), findsNothing);
    await t.enterText(find.byType(TextField).last, 'xyzxyz');
    await t.pump();
    expect(find.text(state.strings('help.none')), findsOneWidget);
    await t.enterText(find.byType(TextField).last, '');
    await t.pump();

    final link = find.textContaining('CmplData', findRichText: true).last;
    expect(link, findsOneWidget);
    await t.tapOnText(find.textRange.ofSubstring('CmplData').last);
    await t.pump();
    expect(shown('cdat'), findsNWidgets(2));
    await t.tap(find.byTooltip(state.strings('close')));
    await t.pumpAndSettle();
    // the call that showed the window ends outside of the test zone
    await t.runAsync(() => Future<void>.delayed(Duration.zero));

    // the word at the cursor
    state.current!.editor.selection = state.current!.editor.selection.copyWith(
      baseIndex: 0,
      baseOffset: 11,
      extentIndex: 0,
      extentOffset: 11,
    );
    await f1();
    expect(shown('loops'), findsNWidgets(2));
  });
}
