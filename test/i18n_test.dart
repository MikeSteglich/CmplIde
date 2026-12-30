/// Texts of all languages: every key of English with the same placeholders. The app shows every language, the choice is
/// offered in the menu and the settings.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cmpl_ide/app_state.dart';
import 'package:cmpl_ide/backend/backend_local_io.dart';
import 'package:cmpl_ide/backend/files_io.dart';
import 'package:cmpl_ide/i18n/strings.dart';
import 'package:cmpl_ide/ui/main_screen.dart';
import 'package:cmpl_ide/ui/settings_dialog.dart';
import 'package:cmpl_ide/ui/studio_app.dart';
import 'package:cmpl_ide/xls/formula.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, String> texts(String l) =>
    (jsonDecode(File('assets/i18n/$l.json').readAsStringSync()) as Map)
        .cast<String, String>();

Set<String> placeholders(String s) => {
  for (final m in RegExp(r'\{(\w+)\}').allMatches(s)) m[1]!,
};

void main() {
  final en = texts('en');

  test('every language is complete', () {
    expect(localeOfLanguage.keys, supportedLanguages);
    expect(languageNames.keys, supportedLanguages);
    for (final l in supportedLanguages) {
      final t = texts(l);
      expect(t.keys.toSet().difference(en.keys.toSet()), isEmpty, reason: l);
      expect(en.keys.toSet().difference(t.keys.toSet()), isEmpty, reason: l);
      for (final k in en.keys) {
        expect(t[k]!.trim(), isNotEmpty, reason: '$l $k');
        expect(placeholders(t[k]!), placeholders(en[k]!), reason: '$l $k');
      }
      expect(FormulaLanguage.of(l) == null, l == 'en');
    }
  });

  for (final l in supportedLanguages) {
    testWidgets('window and settings: $l', (t) async {
      // narrow, and with the wide letters of the test font: nothing may overflow
      t.view.physicalSize = const Size(1280, 820);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      SharedPreferences.setMockInitialValues({'language': l});
      final s = texts(l), dir = Directory.systemTemp.createTempSync('i18n');
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}/m.cmpl').writeAsStringSync('par: a := 1;\n');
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
      expect(state.strings.language, l);
      expect(find.text(s['solve']!), findsWidgets);
      expect(find.text(s['tab.messages']!), findsWidgets);
      expect(find.text(s['solution.none']!), findsOneWidget);

      // the fields for new elements
      Future<void> show(String name, String text) async {
        await t.runAsync(() async {
          File('${dir.path}/$name').writeAsStringSync(text);
          await state.refresh();
          await state.open(name);
        });
        for (var i = 0; i < 8; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await t.pump();
        }
      }

      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.pump();
        await t.tap(f);
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
      }

      await show('d.cdat', 'S set < 1..3 >\nD set < 1..4 >\n');
      await tap(find.byTooltip(s['data.new']!));
      await t.enterText(find.byKey(const ValueKey('data.name')), 'c[S,D]');
      await t.pump();
      expect(find.text(s['data.sparse']!), findsOneWidget);
      await tap(find.text(s['element.set']!).first);
      expect(find.text(s['set.rank']!), findsOneWidget);
      await tap(find.text(s['cancel']!));

      await show('e.xdat', 'source\nfile < e.xlsx >\ninput\nS set < A1:A3 >\n');
      await tap(find.byTooltip(s['xls.add']!).last);
      await t.enterText(find.byKey(const ValueKey('xls.name')), 'x');
      await t.enterText(find.byKey(const ValueKey('xls.cells')), 'B1:B3');
      await t.pump();
      expect(find.text('S'), findsOneWidget, reason: 'the set that fits');
      expect(find.text('activity'), findsOneWidget);
      expect(
        find.text(s['xls.notThere']!.replaceAll('{name}', 'e.xlsx')),
        findsOneWidget,
      );
      await tap(find.byKey(const ValueKey('xls.attribute')));
      expect(find.text(s['xls.attr.marginal']!), findsOneWidget);
      await tap(find.text('marginal'));
      await tap(find.text(s['xls.info']!));
      await tap(find.byKey(const ValueKey('xls.info')));
      expect(find.text(s['xls.info.nrOfCons']!), findsOneWidget);
      await tap(find.text('solver'));
      await tap(find.text(s['cancel']!));

      unawaited(showSettings(t.element(find.byType(MainScreen)), state));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text(s['settings.look']!), findsOneWidget);
      expect(find.text(languageNames[l]!), findsWidgets);
      await t.runAsync(() => state.setLanguage(l == 'fr' ? 'it' : 'fr'));
      await t.pump();
      expect(
        find.text(texts(l == 'fr' ? 'it' : 'fr')['settings.look']!),
        findsOneWidget,
      );
    });
  }
}
