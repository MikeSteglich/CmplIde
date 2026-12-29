import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cmpl_ide/backend/backend.dart';
import 'package:cmpl_ide/backend/backend_local_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _model = '''
%data d.cdat
var:
 x[S]: real[0..5];
obj:
 profit: sum{i in S: c[i]*x[i]} -> max;
con:
 {k in S: cap[k]: x[k] <= 4;}
 lim: sum{i in S: x[i]} <= b;
''';
const _data = '%S set < 1..3 >\n%c[S] < 1 2 3 >\n%b < 7 >\n';

/// a model HiGHS needs a long time for
String _hard() {
  final r = Random(3), n = 45;
  final rows = [
    for (var i = 0; i < 5; i++) List.generate(n, (_) => r.nextInt(100)),
  ];
  return 'var:\n x[1..$n]: binary;\nobj:\n sum{j in 1..$n: x[j]} -> max;\ncon:\n'
      '${[
        for (final (i, a) in rows.indexed) ' c$i: ${[for (final (j, v) in a.indexed) '$v*x[${j + 1}]'].join(' + ')} = ${a.fold(0, (s, v) => s + v) ~/ 2};\n',
      ].join()}';
}

/// processes of the runtime, without those running [before]
Future<List<String>> _processes(
  String text, [
  List<String> before = const [],
]) async {
  final r = Platform.isWindows
      ? await Process.run('powershell', [
          '-NoProfile',
          '-Command',
          r'Get-CimInstance Win32_Process | % { "$($_.ProcessId) $($_.ExecutablePath)" }',
        ])
      : await Process.run('ps', ['-A', '-o', 'pid=,command=']);
  String plain(String s) => s.replaceAll(RegExp(r'[/\\]+'), '/');
  return [
    for (final l in LineSplitter.split(r.stdout as String).map(plain))
      if (l.contains(plain(text)) && !before.contains(l.trim())) l.trim(),
  ];
}

/// what is left of the processes started since [before] - Windows ends them a moment after the exit code
Future<List<String>> _left(String text, List<String> before) async {
  final watch = Stopwatch()..start();
  while (true) {
    final left = await _processes(text, before);
    if (left.isEmpty || watch.elapsed > const Duration(seconds: 10)) {
      return left;
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
}

void main() {
  final home = Platform.environment['CMPLHOME'];
  late Directory dir;
  final backend = LocalBackend(home);
  setUp(() => dir = Directory.systemTemp.createTempSync('cmpl test'));
  tearDown(() async {
    // Windows deletes a folder only when no program uses it any more
    for (var i = 0; ; i++) {
      try {
        dir.deleteSync(recursive: true);
        return;
      } on FileSystemException {
        if (i == 50) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }
  });

  group('with cmpl', () {
    SolveRequest request(
      String text, {
      Map<String, String> unsaved = const {},
      bool check = false,
    }) => SolveRequest(
      directory: dir.path,
      modelName: 'm.cmpl',
      modelText: text,
      unsaved: unsaved,
      checkOnly: check,
    );

    test(
      'the model over stdin, results over stdout, no files written',
      () async {
        File('${dir.path}/d.cdat').writeAsStringSync(_data);
        final run = await backend.solve(request(_model));
        final output = run.output.join();
        final r = await run.result;
        expect(r.messages!.status, 'ok');
        final s = r.solutions!.solutions.single;
        expect(
          (r.solutions!.objectiveName, s.status, s.value),
          ('profit', 'OPTIMAL', 18),
        );
        expect(s.variables.map((v) => (v.name, v.activity)), [
          ('x[1]', 0),
          ('x[2]', 3),
          ('x[3]', 4),
        ]);
        expect(s.constraints.map((v) => v.name), [
          'cap[1]',
          'cap[2]',
          'cap[3]',
          'lim',
        ]);
        final o = await output;
        expect(o, contains('Model status'));
        expect(o, isNot(contains('formatVersion')));
        final left = dir.listSync().map((f) => f.uri.pathSegments.last).toSet();
        expect(left.difference({'Highs.log'}), {'d.cdat'});
      },
    );

    test('data not yet saved, the file stays', () async {
      final f = File('${dir.path}/d.cdat')..writeAsStringSync(_data);
      final run = await backend.solve(
        request(_model, unsaved: {'d.cdat': _data.replaceAll('7', '8')}),
      );
      expect((await run.result).solutions!.solutions.single.value, 20);
      expect(f.readAsStringSync(), _data);
    });

    test(
      'errors with their place, also in an included file not yet saved',
      () async {
        File('${dir.path}/d.cdat').writeAsStringSync(_data);
        var run = await backend.solve(
          request(_model.replaceFirst('<= 4;', '<= ;')),
        );
        var r = await run.result;
        expect(r.messages!.status, 'error');
        expect(
          (r.messages!.messages.first.file, r.messages!.messages.first.line),
          ('m.cmpl', 7),
        );
        expect(r.solutions, isNull);

        run = await backend.solve(
          request(
            '$_model%include i.cmpl\n',
            unsaved: {'i.cmpl': 'var: y: real[0..1;'},
          ),
        );
        final output = run.output.join();
        r = await run.result;
        expect(
          (r.messages!.messages.first.file, r.messages!.messages.first.line),
          ('i.cmpl', 1),
        );
        expect(await output, isNot(contains(Directory.systemTemp.path)));
      },
    );

    test('check without solving', () async {
      File('${dir.path}/d.cdat').writeAsStringSync(_data);
      final run = await backend.solve(request(_model, check: true));
      final r = await run.result;
      expect((r.messages?.status, r.solutions), ('ok', null));
    });

    test('check does not complain about the solver and its options', () async {
      for (final header in ['', '%solver scip\n%display nonzeros\n']) {
        final run = await backend.solve(
          SolveRequest(
            directory: dir.path,
            modelName: 'm.cmpl',
            modelText:
                '${header}var: x: real[0..5];\nobj: x -> max;\ncon: x <= 4;\n',
            solver: 'HIGHS',
            checkOnly: true,
          ),
        );
        final output = run.output.join();
        final r = await run.result;
        expect(r.messages?.status, 'ok');
        expect(r.messages?.messages.map((m) => m.description), isEmpty);
        expect(await output, isNot(contains('warning')));
      }
    });

    test(
      'check knows all functions, needs cmpl from 28 December 2026',
      () async {
        final run = await backend.solve(
          request(
            'par: a := sqrt(4) + exp(1) + sin(0); s := set(1, 2); '
            'f := format("%d", 3); o := class.construct(1);\n'
            'var: x[s]: real[0..10];\n'
            'obj: x[1] -> max;\n'
            'con: ln(x[1]) <= 2; sos.sos1(x[]);\n',
            check: true,
          ),
        );
        final r = await run.result;
        expect(r.messages?.messages.map((m) => m.description), isEmpty);
      },
    );

    test('a broken end is noticed', () async {
      final fake = File('${dir.path}/home/bin/cmpl')
        ..createSync(recursive: true);
      fake.writeAsStringSync('#!/bin/sh\ncat > /dev/null\nkill -SEGV \$\$\n');
      await Process.run('chmod', ['+x', fake.path]);
      final run = await LocalBackend('${dir.path}/home').solve(request(_model));
      expect((await run.result).broken, isTrue);
    }, skip: Platform.isWindows);

    test('error in the data, needs cmpl from 26 December 2026', () async {
      final run = await backend.solve(
        request(_model, unsaved: {'d.cdat': '$_data%z[Q] < 1 >\n'}),
      );
      final r = await run.result;
      expect(r.broken, isFalse);
      expect(
        r.messages!.messages.first.description,
        contains("unknown set 'Q'"),
      );
    });

    test('nonlinear model, needs SCIP', () async {
      final run = await backend.solve(
        request(
          'var: { i in 1..2: x[i]: real[0..10000]; }\n'
          'obj: costs: 10 * x[1] + 20 * x[2] -> min;\n'
          'con: x[1]^0.5 * x[2]^0.5 >= 100;\n',
        ),
      );
      final r = await run.result;
      expect(r.solutions!.solutions.single.value, closeTo(2828.43, 0.1));
    });

    test('version', () async {
      expect(
        await backend.version(),
        matches(r'^\d+\.\d+\.\d+( \([0-9a-f]+\+?\))?$'),
      );
      expect(await LocalBackend(null).version(), isNull);
    });

    test('missing runtime', () {
      expect(
        LocalBackend(null).solve(request(_model)),
        throwsA(isA<BackendException>()),
      );
    });

    test('cancel stops cmpl and the solver', () async {
      final others = await _processes(home!);
      final run = await backend.solve(request(_hard()));
      final output = StringBuffer();
      run.output.listen(output.write);
      for (var i = 0; i < 100 && !output.toString().contains('B&B'); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      final started = await _processes(home, others);
      expect(started.where((l) => l.contains('/highs')), isNotEmpty);
      expect(
        output.toString(),
        contains('B&B'),
        reason: 'the output comes while the solver runs',
      );
      final watch = Stopwatch()..start();
      await run.cancel();
      expect(watch.elapsedMilliseconds, lessThan(10000));
      expect((await run.result).cancelled, isTrue);
      expect(await _left(home, others), isEmpty);
    });

    test('no temporary files are left', () async {
      Set<String> folders() => {
        for (final d in Directory.systemTemp.listSync())
          if (p.basename(d.path).startsWith('cmplStudio') ||
              p.basename(d.path).startsWith('cmpl-run'))
            d.path,
      };
      final before = folders();
      File('${dir.path}/d.cdat').writeAsStringSync(_data);
      await (await backend.solve(request(_model))).result;
      expect(folders().difference(before), isEmpty);
      await (await backend.solve(request('con: x[;'))).result;
      expect(folders().difference(before), isEmpty);
      final run = await backend.solve(request(_hard()));
      final output = StringBuffer();
      run.output.listen(output.write);
      for (var i = 0; i < 100 && !output.toString().contains('B&B'); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      // cmpl uses the folder of this run
      final own = folders().difference(before);
      expect(own, hasLength(1));
      expect(Directory(own.single).listSync(), isNotEmpty);
      await run.cancel();
      expect(folders().difference(before), isEmpty);
    });

    test('cancel at once', () async {
      final others = await _processes(home!);
      final run = await backend.solve(request(_hard()));
      await run.cancel();
      expect((await run.result).cancelled, isTrue);
      expect(await _left(home, others), isEmpty);
    });
  }, skip: home == null ? 'CMPLHOME is not set' : false);
}
