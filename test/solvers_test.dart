/// Solvers of the user in ~/.cmpl3/solvers, in a home folder of the test.
library;

import 'dart:io';

import 'package:cmpl_ide/app_state.dart';
import 'package:cmpl_ide/backend/backend.dart';
import 'package:cmpl_ide/backend/backend_local_io.dart';
import 'package:cmpl_ide/backend/files_io.dart';
import 'package:cmpl_ide/backend/solver_paths.dart';
import 'package:cmpl_ide/ui/solver_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('solvers test'));
  tearDown(() => dir.deleteSync(recursive: true));

  String program(String name, [String text = '#!/bin/sh\n']) {
    final f = File(p.normalize(p.join(dir.path, name)))
      ..createSync(recursive: true);
    f.writeAsStringSync(text);
    if (!Platform.isWindows) Process.runSync('chmod', ['+x', f.path]);
    return f.path;
  }

  test('lines', () {
    const text =
        '# mine\r\ncbc  /a b/cbc \r\n\r\nGLPK ~/x\r\nCBC /c/cbc\r\n?\r\n';
    expect(readSolvers(text), {'CBC': '/c/cbc', 'GLPK': '~/x'});
    expect(
      withSolver(text, 'CBC', '/d d/cbc'),
      '# mine\r\n\r\nGLPK ~/x\r\nCBC /d d/cbc\r\n?\r\n',
    );
    expect(withSolver(text, 'CBC', null), '# mine\r\n\r\nGLPK ~/x\r\n?\r\n');
    expect(withSolver('', 'CPLEX', '/x'), 'CPLEX /x\n');
    expect(withSolver('# a', 'CPLEX', '/x'), '# a\nCPLEX /x\n');
    expect(withSolver('CPLEX /x\n', 'CPLEX', null), '');
  });

  test('entries go before cmpl.opt', () async {
    final highs = program('home/highs'), cbc = program('u/my cbc');
    final old = program('cplex'), glpk = program('u/bin/glpsol');
    program('home/bin/gurobiCmpl');
    File(p.join(dir.path, 'home/bin/cmpl.opt')).writeAsStringSync(
      '# x\nHIGHS ../highs\nSCIP ../scip\nCPLEX $old\nGUROBI gurobiCmpl\n',
    );
    final s = SolverPaths(
      p.join(dir.path, 'home/bin'),
      home: p.join(dir.path, 'u'),
    );
    expect(await s.own(), isEmpty);
    expect(await s.usable(), {'HIGHS': highs, 'CPLEX': old});
    await s.set('CBC', cbc);
    await s.set('GLPK', '~/bin/glpsol');
    await s.set('CPLEX', p.join(dir.path, 'missing'));
    expect(await s.usable(), {
      'HIGHS': highs,
      'CBC': cbc,
      'GLPK': p.normalize(glpk),
    });
    final file = File(p.join(dir.path, 'u/.cmpl3/solvers'));
    if (!Platform.isWindows) {
      expect(file.parent.statSync().modeString(), 'rwx------');
    }
    await s.set('CPLEX', null);
    expect((await s.usable())['CPLEX'], old);
    expect(await s.own(), {'CBC': cbc, 'GLPK': '~/bin/glpsol'});
  });

  test('a file in place of the folder stays', () async {
    final old = File(p.join(dir.path, '.cmpl3'))..writeAsStringSync('old');
    final s = SolverPaths(dir.path, home: dir.path);
    expect(await s.own(), isEmpty);
    await expectLater(
      s.set('CBC', '/x/cbc'),
      throwsA(
        isA<BackendException>().having(
          (e) => e.key,
          'key',
          'solvers.fileInTheWay',
        ),
      ),
    );
    expect(old.readAsStringSync(), 'old');
  });

  test('the newest version is found', () async {
    program('u/gurobi950/linux64/bin/gurobi_cl');
    final last = program('u/gurobi1201/linux64/bin/gurobi_cl');
    program('u/gurobi1100/linux64/bin/gurobi_cl');
    final s = SolverPaths(dir.path, home: p.join(dir.path, 'u'));
    final found = await s.find('GUROBI');
    // a Gurobi of this computer comes first
    if (found?.startsWith(dir.path) ?? true) expect(found, last);
  }, skip: Platform.isWindows);

  final home = Platform.environment['CMPLHOME'];
  test('a small model tests the solver', () async {
    final s = LocalBackend(home, userHome: dir.path).solverSettings!;
    expect(await s.test('HIGHS'), isNull);
    // not there: a reason, not a result of another solver
    expect(await s.test('CPLEX'), isNotNull);
  }, skip: home == null ? 'CMPLHOME is not set' : false);

  testWidgets('settings: choose, test and remove', (t) async {
    SharedPreferences.setMockInitialValues({'language': 'en'});
    final fake = _Fake();
    final state = (await t.runAsync(
      () => AppState.create(backend: LocalBackend(null), files: LocalFiles()),
    ))!;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SolverSection(state, fake, choose: () async => '/my/cbc'),
        ),
      ),
    );
    await t.pumpAndSettle();
    Finder of(String name, String text) => find.descendant(
      of: find.byKey(ValueKey('solver-$name')),
      matching: find.text(text),
    );
    expect(find.text('not set up'), findsNWidgets(2));
    await t.tap(of('CBC', 'Choose …'));
    await t.pumpAndSettle();
    expect(of('CBC', '/my/cbc'), findsOneWidget);
    expect(of('CBC', 'The solver works.'), findsOneWidget);
    await t.tap(find.text('Find solvers'));
    await t.pumpAndSettle();
    expect(of('GUROBI', '/found/gurobi_cl'), findsOneWidget);
    expect(of('GUROBI', 'The test has failed: no license'), findsOneWidget);
    await t.tap(
      find.descendant(
        of: find.byKey(const ValueKey('solver-CBC')),
        matching: find.byTooltip('Remove entry'),
      ),
    );
    await t.pumpAndSettle();
    expect(of('CBC', 'not set up'), findsOneWidget);
    expect(fake.entries.keys, ['GUROBI']);
  });
}

class _Fake implements SolverSettings {
  final entries = <String, String>{};
  @override
  List<String> get names => ['CBC', 'GUROBI'];
  @override
  Future<Map<String, String>> own() async => {...entries};
  @override
  Future<Map<String, String>> usable() async => {...entries};
  @override
  Future<void> set(String name, String? path) async =>
      path == null ? entries.remove(name) : entries[name] = path;
  @override
  Future<String?> find(String name) async => '/found/gurobi_cl';
  @override
  Future<String?> test(String name) async =>
      name == 'CBC' ? null : 'no license';
}
