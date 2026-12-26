import 'dart:io';

import 'package:cmpl_ide/app_state.dart';
import 'package:cmpl_ide/backend/backend_local_io.dart';
import 'package:cmpl_ide/backend/files_io.dart';
import 'package:cmpl_ide/model/cmpl_model.dart';
import 'package:cmpl_ide/ui/main_screen.dart';
import 'package:cmpl_ide/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Shows every file of existing projects and solves their models: PROJECTS=folder:folder, needs CMPLHOME.
/// The app must not throw, whatever cmpl says about the model. Works on copies.
void main() {
  final folders = (Platform.environment['PROJECTS'] ?? '')
      .split(':')
      .where((s) => s.isNotEmpty);
  // PART=0/4: the first of four parts of the models
  final [part, parts] = (Platform.environment['PART'] ?? '0/1')
      .split('/')
      .map(int.parse)
      .toList();
  for (final folder in folders) {
    testWidgets(
      folder,
      (t) async {
        final dir = Directory.systemTemp.createTempSync('project');
        addTearDown(() => dir.deleteSync(recursive: true));
        for (final f in Directory(folder).listSync().whereType<File>()) {
          if (f.lengthSync() < 5000000)
            f.copySync('${dir.path}/${f.uri.pathSegments.last}');
        }
        SharedPreferences.setMockInitialValues({'language': 'de'});
        t.view.physicalSize = const Size(1280, 820);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        late AppState state;
        await t.runAsync(() async {
          state = await AppState.create(
            backend: LocalBackend(Platform.environment['CMPLHOME']),
            files: LocalFiles(),
          );
          await state.openProject(dir.path);
        });
        await t.pumpWidget(
          MaterialApp(
            theme: buildTheme(),
            home: MainScreen(state: state),
          ),
        );
        final names = {
          for (final m in state.models) ...m.files,
          ...state.otherFiles,
        }.difference(state.missing);
        for (final n in names) {
          await t.runAsync(() => state.open(n));
          await t.pump();
          if (state.currentBook != null) {
            expect(t.takeException(), isNull, reason: n);
            continue;
          }
          final d = state.current!;
          if (d.kind == FileKind.data) {
            for (final e in d.data.elements) {
              d
                ..element = e.name
                ..setTable(true);
              await t.pump();
            }
            d.setTable(false);
            await t.pump();
          }
          expect(t.takeException(), isNull, reason: n);
          expect(d.dirty, isFalse, reason: n);
        }
        for (final (i, m) in state.models.toList().indexed) {
          if (i % parts != part) continue;
          await t.runAsync(() async {
            await state.open(m.name);
            final run = state.solve();
            await run.timeout(
              const Duration(seconds: 3),
              onTimeout: state.cancel,
            );
            await run;
          });
          for (final tab in ResultTab.values) {
            state.showTab(tab);
            await t.pump(const Duration(milliseconds: 100));
          }
          for (final f in m.files.where(state.bookOf.containsKey)) {
            await t.runAsync(() => state.open(f));
            await t.pump();
          }
          expect(t.takeException(), isNull, reason: m.name);
          for (final b in state.workbooks.values.where((b) => b.dirty)) {
            await t.runAsync(() => state.save(b));
            expect(b.dirty, isFalse);
          }
          final first =
              state.failure ?? state.messages.firstOrNull?.description ?? '';
          debugPrint(
            '${m.name}: ${state.status.name} ${state.solutions?.solutions.firstOrNull?.value ?? ''} $first',
          );
        }
        await t.pump(const Duration(seconds: 1));
      },
      timeout: const Timeout(Duration(minutes: 8)),
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );
  }
}
