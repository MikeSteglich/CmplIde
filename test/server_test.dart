/// Computing on a CMPL server. With the environment variables CMPL_TEST_SERVER and CMPL_TEST_KEY for a real one.
library;

import 'dart:async';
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
import 'package:cmpl_ide/backend/versions.dart';
import 'package:cmpl_ide/model/cmpl_model.dart';
import 'package:cmpl_ide/i18n/strings.dart';
import 'package:cmpl_ide/ui/settings_dialog.dart';
import 'package:flutter/material.dart';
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

  /// [info] are the answers about the server, the last one stays; an older server names only its cmpl
  RemoteBackend answers(
    List<(int, Object)> list, [
    List<http.Request>? log,
    List<Map<String, Object>>? info,
  ]) => RemoteBackend(
    'https://example.org/',
    'key',
    LocalFiles(),
    client: MockClient((r) async {
      log?.add(r);
      final i =
          info ??
          [
            {
              'cmpl': '3.0.0',
              'resultFormats': ['xml', 'json'],
            },
          ];
      final (code, body) = r.url.path == '/v1/info'
          ? (200, i.length > 1 ? i.removeAt(0) : i.first)
          : list.removeAt(0);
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

  test('address as typed or pasted', () {
    for (final (typed, url) in [
      ('https://a.org', 'https://a.org'),
      (' https://a.org\n', 'https://a.org'),
      ('\u200Bhttps://a.org\uFEFF', 'https://a.org'),
      ('a.org', 'https://a.org'),
      ('a.org:8080/v1', 'https://a.org:8080/v1'),
      ('localhost:8008', 'http://localhost:8008'),
      ('http://a.org', 'http://a.org'),
      ('https:/a.org', 'https:/a.org'),
      (' ', ''),
    ]) {
      expect(RemoteBackend.typedUrl(typed), url);
    }
  });

  testWidgets('server in the settings of the desktop app', (t) async {
    SharedPreferences.setMockInitialValues({'language': 'en'});
    final state = (await t.runAsync(
      () => AppState.create(backend: LocalBackend(null), files: LocalFiles()),
    ))!;
    await t.pumpWidget(const MaterialApp(home: Scaffold()));
    unawaited(showSettings(t.element(find.byType(Scaffold)), state));
    await t.pumpAndSettle();
    final url = find.byType(TextField).first, key = find.byType(TextField).last;
    Future<void> check() async {
      await t.runAsync(() async {
        await t.tap(find.text('Test connection'));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await t.pumpAndSettle();
      // Windows takes seconds to say that nobody answers
      final button = find.widgetWithText(OutlinedButton, 'Test connection');
      for (var i = 0; i < 100; i++) {
        if (t.widget<OutlinedButton>(button).enabled) return;
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await t.pumpAndSettle();
      }
      fail('no answer');
    }

    final bad = find.textContaining('has to start with');
    await t.enterText(url, 'ftp://a.org');
    await check();
    expect(bad, findsOneWidget);
    // without https://, with blanks
    await t.enterText(url, ' 127.0.0.1:1 ');
    await check();
    expect(bad, findsNothing);
    expect(find.textContaining('127.0.0.1:1'), findsWidgets);
    // the address shown in the empty field; nothing is sent in a test
    await t.enterText(url, '');
    await t.enterText(key, 'a-key');
    await check();
    expect(bad, findsNothing);
    expect(t.widget<TextField>(url).controller!.text, 'https://cmplstudio.de');
    expect(t.widget<TextField>(key).controller!.text, 'a-key');
    await t.runAsync(() => t.tap(find.text('OK')));
    await t.pumpAndSettle();
    expect((state.serverUrl, state.apiKey), ('https://cmplstudio.de', 'a-key'));
  });

  test('each server has its own key', () async {
    SharedPreferences.setMockInitialValues({
      'language': 'en',
      'server.url': 'https://a.org',
      'server.apiKey': 'old',
    });
    // the key of a version that knew only one server
    final desktop = await AppState.create(
      backend: LocalBackend(null),
      files: LocalFiles(),
    );
    expect(desktop.apiKey, 'old');
    expect(desktop.prefs.containsKey('server.apiKey'), isFalse);
    await desktop.setServer('https://b.org', '');
    expect(desktop.apiKey, '');
    await desktop.setServer('https://b.org', 'b');
    expect(desktop.apiKeyOf('https://A.org:443/v1/'), 'old');
    expect(desktop.apiKeyOf('http://a.org'), '');

    // in the browser: always the server of the page, an address of an older version does not count
    final web = AppState(
      desktop.prefs,
      null,
      LocalFiles(),
      desktop.strings,
      pageServer: 'https://page.org',
    );
    expect((web.serverUrl, web.apiKey), ('https://page.org', ''));
    await web.setServer(web.serverUrl, 'p');
    expect((web.serverUrl, web.apiKey), ('https://page.org', 'p'));
    expect(web.apiKeyOf('https://b.org'), 'b');
  });

  test('a redirection does not take the key along', () async {
    final keys = <String?>[];
    final other = await HttpServer.bind('127.0.0.1', 0);
    other.listen((r) {
      keys.add(r.headers.value('X-API-Key'));
      r.response.close();
    });
    final server = await HttpServer.bind('127.0.0.1', 0);
    server.listen(
      (r) => r.response.redirect(Uri.parse('http://127.0.0.1:${other.port}/')),
    );
    await expectLater(
      RemoteBackend(
        'http://127.0.0.1:${server.port}',
        'key',
        LocalFiles(),
      ).info(),
      throwsA(
        isA<BackendException>().having((e) => e.key, 'key', 'server.noAnswer'),
      ),
    );
    expect(keys, isEmpty);
    await server.close(force: true);
    await other.close(force: true);
  });

  testWidgets('server in the settings of the web version', (t) async {
    SharedPreferences.setMockInitialValues({
      'server.apiKey:https://page.org/v1/': 'page-key',
      // set in an older version
      'server.url': 'https://b.org',
      'server.apiKey:https://b.org/v1/': 'b-key',
    });
    final state = (await t.runAsync(
      () async => AppState(
        await SharedPreferences.getInstance(),
        null,
        LocalFiles(),
        await Strings.load('en'),
        pageServer: 'https://page.org',
      ),
    ))!;
    late BuildContext context;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    showSettings(context, state);
    await t.pumpAndSettle();
    // only the key: the server is the one of the page
    final key = find.byType(TextField);
    expect(key, findsOneWidget);
    expect(t.widget<TextField>(key).controller!.text, 'page-key');
    for (final x in ['Address', 'On this computer', 'CMPL SERVER']) {
      expect(find.text(x), findsNothing);
    }
    expect(find.text('Test connection'), findsOneWidget);
    await t.enterText(key, 'new-key');
    await t.runAsync(() => t.tap(find.text('OK')));
    await t.pumpAndSettle();
    expect((state.serverUrl, state.apiKey), ('https://page.org', 'new-key'));
    expect(state.apiKeyOf('https://b.org'), 'b-key');
  });

  test('server in the output', () async {
    Future<String> output(String url, {bool checkOnly = false}) async {
      final server = RemoteBackend(
        url,
        'secret-key',
        LocalFiles(),
        client: MockClient(
          (r) async => http.Response(
            jsonEncode(switch (r.url.path.split('/').last) {
              'info' => {
                'cmpl': '3.0.0',
                'resultFormats': ['json'],
              },
              'solve' => {'id': 'a'},
              _ => {'status': 'finished', 'output': ''},
            }),
            200,
          ),
        ),
      );
      final run = await server.solve(
        SolveRequest(
          directory: dir.path,
          modelName: 'm.cmpl',
          modelText: '',
          checkOnly: checkOnly,
        ),
      );
      return (await run.output.toList()).join();
    }

    const line = 'CMPL: Solving on CMPL server';
    expect(await output('https://a.org/v1/'), '$line https://a.org\n');
    expect(
      await output('http://u:pw@a.org:8008/cmpl'),
      '$line http://a.org:8008/cmpl\n',
    );
    expect(await output('https://a.org', checkOnly: true), '');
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
    expect(await run.output.toList(), [
      'CMPL: Solving on CMPL server https://example.org\n',
      'one\n',
      'two a.xdat\n',
      'end\n',
    ]);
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

  test('versions', () {
    expect(isOlder('3.0.0', '3.1'), isTrue);
    expect(isOlder('3.9.0 (abc)', '3.10.0'), isTrue);
    expect(isOlder('3.1.0', '3.1'), isFalse);
    expect(isOlder('null', '3.1'), isFalse);
    expect(isOlderOrOther('3.0.0 (a)', '3.0.0 (b)'), isTrue);
    expect(isOlderOrOther('3.0.0 (a)', '3.0.0 (a)'), isFalse);
    expect(isOlderOrOther('3.0.0', '3.0.0 (b)'), isFalse);
    expect(isOlderOrOther('3.1.0 (a)', '3.0.0 (b)'), isFalse);
  });

  test('app and server have to fit together', () async {
    const refused = (
      426,
      {'message': 'x', 'reason': 'clientVersion', 'status': 'error'},
    );
    const accepted = (200, {'id': '1', 'status': 'finished'});
    Map<String, Object> server(String cmpl, String studio) => {
      'cmpl': cmpl,
      'cmplBuild': 'abc',
      'resultFormats': ['xml', 'json'],
      'minClientVersions': {'cmpl': '9.0.0', 'cmplStudio': studio},
    };
    Future<(String?, List<String>)> solve(
      List<Map<String, Object>> info, {
      (int, Object) answer = accepted,
      bool asked = false,
    }) async {
      final log = <http.Request>[];
      final b = answers([answer, accepted], log, info);
      if (asked) await b.info();
      String? error;
      try {
        await (await b.solve(request('var:'))).result;
      } on BackendException catch (e) {
        error = '${e.key} ${e.args['needed']} ${e.args['version']}';
      }
      expect(
        log.every(
          (r) => r.headers['X-CMPL-Client'] == 'cmplStudio/$appVersion',
        ),
        isTrue,
      );
      return (error, [for (final r in log) r.url.pathSegments.last]);
    }

    final good = server('3.0.0', appVersion);
    final newer = server('3.0.0', '99.0.0'), old = server('2.9.0', appVersion);
    expect((await solve([good])).$1, isNull);
    // nothing is sent
    var (error, calls) = await solve([newer]);
    expect(error, 'server.appTooOld 99.0.0 $appVersion');
    expect(calls, ['info']);
    (error, calls) = await solve([old]);
    expect(error, 'server.tooOld $minServerCmpl 2.9.0 (abc)');
    expect(calls, ['info']);
    (error, calls) = await solve([
      {...good}..remove('resultFormats'),
    ]);
    expect(error, 'server.noJson null 3.0.0 (abc)');
    expect(calls, ['info']);
    // updated since the server was asked last
    expect((await solve([old, good], asked: true)).$1, isNull);
    expect(
      (await solve([good, newer], asked: true, answer: refused)).$1,
      'server.appTooOld 99.0.0 $appVersion',
    );
  });

  test('error on a server with another cmpl', () async {
    SharedPreferences.setMockInitialValues({'language': 'en'});
    write('m.cmpl', 'var:');
    Future<List<String>> solve(String build, Object messages) async {
      final state = await AppState.create(
        backend: _Cmpl('3.0.0 (own)'),
        files: LocalFiles(),
      );
      await state.openProject(dir.path);
      state.backend = answers(
        [
          (200, {'id': '1'}),
          (200, {'status': 'error', 'reason': 'cmpl', 'messages': messages}),
        ],
        null,
        [
          {
            'cmpl': '3.0.0',
            'cmplBuild': build,
            'resultFormats': ['xml', 'json'],
          },
        ],
      );
      await state.solve();
      expect(state.status, RunStatus.failed);
      return [for (final m in state.messages) '${m.type} ${m.description}'];
    }

    const error = {
      'format': 'CmplMessages',
      'status': 'error',
      'messages': [
        {
          'type': 'error',
          'text': 'bad',
          'location': {'file': 'm.cmpl', 'line': 1, 'column': 1},
        },
      ],
    };
    expect(await solve('own', error), ['error bad']);
    final list = await solve('other', error);
    expect(list, hasLength(2));
    expect(
      list.last,
      allOf(
        startsWith('warning'),
        contains('3.0.0 (other)'),
        contains('3.0.0 (own)'),
      ),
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
    for (final bad in [
      '../x',
      'a/../../x',
      r'..\x',
      '/x',
      r'\x',
      r'\\server\x',
      'C:/x',
      r'C:\x',
      'C:x',
      'a/C:/x',
      'm.cmpl:x',
    ]) {
      expect(
        () => unzip(zip({'m.cmpl': utf8.encode('var:'), bad: utf8.encode('')})),
        throwsA(
          isA<BackendException>().having((e) => e.key, 'key', 'bundle.outside'),
        ),
        reason: bad,
      );
    }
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
      expect(
        state.output.text,
        startsWith('CMPL: Solving on CMPL server http'),
      );
      expect(state.output.text, isNot(contains(state.apiKey)));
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

/// a cmpl of this computer that only knows its version
class _Cmpl extends LocalBackend {
  final String _version;
  _Cmpl(this._version) : super(null);

  @override
  Future<String?> version() async => _version;
}
