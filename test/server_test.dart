/// Computing on a CMPL server. With the environment variables CMPL_TEST_SERVER and CMPL_TEST_KEY for a real one.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cmpl_ide/app_state.dart';
import 'package:cmpl_ide/backend/archive.dart';
import 'package:cmpl_ide/backend/backend.dart';
import 'package:cmpl_ide/backend/backend_local_io.dart';
import 'package:cmpl_ide/backend/backend_remote.dart';
import 'package:cmpl_ide/backend/bundle.dart';
import 'package:cmpl_ide/backend/files_io.dart';
import 'package:cmpl_ide/model/cmpl_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // the binding of the tests answers all requests with 400
  HttpOverrides.global = null;
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('cmpl server'));
  tearDown(() => dir.deleteSync(recursive: true));

  void write(String name, String text) => File('${dir.path}/$name')
    ..createSync(recursive: true)
    ..writeAsStringSync(text);

  SolveRequest request(String text, {Map<String, String> unsaved = const {}}) =>
      SolveRequest(
        directory: dir.path,
        modelName: 'm.cmpl',
        modelText: text,
        unsaved: unsaved,
      );

  RemoteBackend answers(List<(int, Object)> list, [List<http.Request>? log]) =>
      RemoteBackend(
        'https://example.org/',
        'key',
        LocalFiles(),
        client: MockClient((r) async {
          log?.add(r);
          final (code, body) = list.removeAt(0);
          return http.Response.bytes(utf8.encode(jsonEncode(body)), code);
        }),
      );

  test('address', () {
    for (final a in [
      'https://a.org',
      'https://a.org/',
      'https://a.org/v1',
      ' https://a.org/v1/ ',
    ]) {
      expect('${RemoteBackend.apiUrl(a)}', 'https://a.org/v1/');
    }
  });

  test('files sent', () async {
    write('data.cdat', 'old');
    write('sub/part.cmpl', '%include more.cmpl\n');
    write('sub/more.cmpl', 'par: q := 1;');
    write('book.xdat', 'never sent');
    final files = await answers([]).collect(
      request(
        '%data data.cdat\n%data "book.xdat" : S\n%include sub/part.cmpl\n%data gone.cdat\n# %data no.cdat\n',
        unsaved: {'data.cdat': 'new', 'book.xdat': 'made'},
      ),
    );
    expect(files.keys, [
      'm.cmpl',
      'data.cdat',
      'book.xdat.cdat',
      'sub/part.cmpl',
      'sub/more.cmpl',
    ]);
    expect(files['data.cdat'], 'new');
    expect(files['book.xdat.cdat'], 'made');
    expect(files['m.cmpl'], contains('%data "book.xdat.cdat" : S'));
  });

  test('output in parts, names of the files', () async {
    final log = <http.Request>[];
    final run = await answers([
      (200, {'id': '1', 'status': 'waiting'}),
      (200, {'status': 'running', 'output': 'one\ntw', 'outputOffset': 6}),
      (
        200,
        {'status': 'running', 'output': 'o a.xdat.cdat\n', 'outputOffset': 20},
      ),
      (200, {'status': 'finished', 'output': 'end', 'outputOffset': 23}),
    ], log).solve(request('var:'));
    expect(await run.output.toList(), ['one\n', 'two a.xdat\n', 'end\n']);
    final r = await run.result;
    expect(r.broken, isFalse);
    expect(r.messages!.messages, isEmpty);
    expect(jsonDecode(log.last.body)['outputOffset'], 20);
    expect(log.every((r) => r.headers['X-API-Key'] == 'key'), isTrue);
  });

  test('errors', () async {
    Future<Object?> error(List<(int, Object)> list) async {
      try {
        final run = await answers(list).solve(request('var:'));
        run.output.listen((_) {});
        await run.result;
      } catch (e) {
        return e is BackendException ? e.key : e;
      }
      return null;
    }

    expect(
      await error([
        (401, {'message': 'x'}),
      ]),
      'server.badKey',
    );
    expect(
      await error([
        (422, {'message': 'x'}),
      ]),
      'server.refused',
    );
    expect(await error([(404, 'no server')]), 'server.noAnswer');
    expect(
      await error([
        (200, {'id': '1'}),
        (200, {'status': 'error', 'reason': 'timeLimit', 'message': 'x'}),
      ]),
      'server.stopped',
    );
  });

  test('zip', () {
    final a = {
      'p/m.cmpl': utf8.encode('var:'),
      'p/sub/d.cdat': utf8.encode('S < 1 >'),
      'p/.DS_Store': utf8.encode('x'),
      '__MACOSX/p/m.cmpl': utf8.encode('x'),
    };
    final b = unzip(zip(a));
    expect(b.keys, ['m.cmpl', 'sub/d.cdat']);
    expect(utf8.decode(b['m.cmpl']!), 'var:');
  });

  test('files a model lacks', () async {
    Uint8List b(String t) => Uint8List.fromList(utf8.encode(t));
    final model = {
      'm.cmpl': b(
        '%data\n%xlsdata sub/x.xdat\n%include "inc/a.cmpl"\n%data ../out.cdat\n',
      ),
    };
    expect(lackingFiles(model), {'m.cdat', 'sub/x.xdat', 'inc/a.cmpl'});
    final folder = {
      'p/M.cdat': '',
      'p/sub/x.xdat': '@source\n%file < Book.xlsx >\n',
      'p/book.xlsx': '',
      'p/inc/a.cmpl': '%include b.cmpl',
      'b.cmpl': '',
      'p/inc/b.cmpl': 'right',
      'p/other.cdat': '',
    };
    final found = await findLacking(model, [
      for (final e in folder.entries) FolderFile(e.key, () async => b(e.value)),
    ]);
    expect(found.keys.toSet(), {
      'm.cdat',
      'sub/x.xdat',
      'inc/a.cmpl',
      'Book.xlsx',
      'inc/b.cmpl',
    });
    expect(found['inc/b.cmpl']!.name, 'p/inc/b.cmpl');
    expect(
      lackingFiles({
        ...model,
        for (final e in found.entries) e.key: await e.value.read(),
      }),
      isEmpty,
    );
  });

  test('names of the data files', () {
    expect(
      renameData('%data a.dat : S\n%include a.dat\n', (n) => '$n.x'),
      '%data "a.dat.x" : S\n%include a.dat\n',
    );
  });

  final url = Platform.environment['CMPL_TEST_SERVER'];
  group('real server', () {
    late AppState state;
    Future<void> start(String folder, String file) async {
      for (final f in Directory(
        'test/data/$folder',
      ).listSync().whereType<File>()) {
        f.copySync('${dir.path}/${f.uri.pathSegments.last}');
      }
      SharedPreferences.setMockInitialValues({
        'language': 'de',
        'server.use': true,
        'server.url': url!,
        'server.apiKey': Platform.environment['CMPL_TEST_KEY']!,
      });
      state = await AppState.create(
        backend: LocalBackend(null),
        files: LocalFiles(),
      );
      await state.connect();
      await state.openProject(dir.path, file: file);
    }

    test('CmplData', () async {
      await start('transport', 'transport.cmpl');
      expect(state.solvers, contains('HIGHS'));
      await state.solve();
      expect((state.status, state.failure), (RunStatus.solved, null));
      expect(state.output.text, contains('HiGHS'));
      state.solver = 'SCIP';
      await state.solve();
      expect(state.solutions!.solver, 'SCIP');
      await state.solve(checkOnly: true);
      expect((state.status, state.failure), (RunStatus.checked, null));
    });

    test('Excel', () async {
      await start('excel', 'transport-excel.cmpl');
      await state.solve();
      expect((state.status, state.failure), (RunStatus.solved, null));
      expect(state.workbooks['transport.xlsx']!.dirty, isTrue);
      expect(state.messages, isEmpty);
    });

    test('error in the model, no solution, cancel', () async {
      await start('transport', 'transport.cmpl');
      final d = state.current!;
      d.editor.text = 'var:\n x: real[0..5];\nobj:\n y -> max;\n';
      await state.solve();
      expect(state.status, RunStatus.failed);
      expect(state.messages.first.line, 4);
      d.editor.text =
          'var:\n x: integer[0..5];\nobj:\n x -> max;\ncon:\n x >= 7;\n';
      await state.solve();
      expect((state.status, state.failure), (RunStatus.noSolution, null));
      d.editor.text = File('test/data/hard.cmpl').readAsStringSync();
      final run = state.solve();
      await Future<void>.delayed(const Duration(seconds: 3));
      final watch = Stopwatch()..start();
      await state.cancel();
      await run;
      expect(state.status, RunStatus.cancelled);
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
    });
  }, skip: url == null ? 'CMPL_TEST_SERVER is not set' : false);
}
