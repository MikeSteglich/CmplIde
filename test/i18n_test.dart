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
