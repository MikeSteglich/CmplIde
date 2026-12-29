/// Computing on a CMPL server (REST, see docs/api.md of CmplServer), for the desktop and the browser.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../model/cmpl_model.dart';
import '../model/cmpl_result.dart';
import 'backend.dart';
import 'browser.dart';
import 'files.dart';
import 'versions.dart';

class RemoteBackend extends Backend {
  /// address with /v1/ at the end
  final Uri url;
  final String apiKey;
  final ProjectFiles files;
  final http.Client _client;

  RemoteBackend(String url, this.apiKey, this.files, {http.Client? client})
    : url = apiUrl(url),
      _client = client ?? http.Client();

  /// https://server and https://server/v1/ mean the same
  /// The address as typed or pasted: without blanks and invisible characters, https:// if nothing else is said.
  static String typedUrl(String text) {
    final url = text.replaceAll(
      RegExp('[\\s\u00AD\u200B-\u200F\u202A-\u202E\u2060-\u2069\uFEFF]'),
      '',
    );
    if (url.isEmpty || RegExp(r'^https?:|://').hasMatch(url)) return url;
    final own = RegExp(r'^(localhost|127\.0\.0\.1)(?=[:/]|$)').hasMatch(url);
    return '${own ? 'http' : 'https'}://$url';
  }

  static Uri apiUrl(String url) {
    var s = url.trim();
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    return Uri.parse(s.endsWith('/v1') ? '$s/' : '$s/v1/');
  }

  Future<Map<String, dynamic>> _call(
    String endpoint, [
    Map<String, Object?>? body,
  ]) async {
    final headers = {
      'X-API-Key': apiKey,
      'X-CMPL-Client': 'cmplStudio/$appVersion',
      if (body != null) 'Content-Type': 'application/json',
    };
    final u = url.resolve(endpoint);
    // a redirection would take the key to another address
    final request = http.Request(body == null ? 'GET' : 'POST', u)
      ..followRedirects = false
      ..headers.addAll(headers);
    if (body != null) request.body = jsonEncode(body);
    final http.Response r;
    try {
      r = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 60));
    } catch (_) {
      // a browser does not tell whether a server is missing or does not allow the page
      throw BackendException(
        kIsWeb && url.origin != pageOrigin
            ? 'server.notAllowed'
            : 'server.unreachable',
        {'url': url.origin, 'page': kIsWeb ? pageOrigin : ''},
      );
    }
    Object? json;
    try {
      json = jsonDecode(utf8.decode(r.bodyBytes));
    } on FormatException {
      // an answer of a proxy
    }
    if (r.statusCode == 401) throw const BackendException('server.badKey');
    if (json is! Map<String, dynamic>) {
      throw r.statusCode == 502 || r.statusCode == 504
          ? BackendException('server.unreachable', {'url': url.origin})
          : BackendException('server.noAnswer', {
              'url': url.origin,
              'code': r.statusCode,
            });
    }
    if (r.statusCode != 200) {
      throw BackendException('server.refused', {
        'message': '${json['message'] ?? r.statusCode}',
        if (json['reason'] is String) 'reason': json['reason'] as String,
      });
    }
    return json;
  }

  /// address for the output, without /v1/ and without a user name and password it may contain
  String get _shownUrl =>
      '${url.replace(userInfo: '')}'.replaceFirst(RegExp(r'/v1/$'), '');

  Map<String, dynamic>? _info;
  Future<Map<String, dynamic>> info({bool fresh = false}) async =>
      _info = (fresh ? null : _info) ?? await _call('info');

  /// Whether this app and the server fit together, else a BackendException. The server may have been updated since it was
  /// asked last, therefore only a new answer counts as a refusal.
  Future<void> _checkVersions({bool fresh = false}) async {
    final known = !fresh && _info != null;
    final i = await info(fresh: fresh);
    final min = i['minClientVersions'];
    final needed = min is Map ? min['cmplStudio'] : null;
    final BackendException e;
    if (needed is String && isOlder(appVersion, needed)) {
      e = BackendException(kIsWeb ? 'server.reload' : 'server.appTooOld', {
        'needed': needed,
        'version': appVersion,
      });
    } else if (isOlder('${i['cmpl']}', minServerCmpl)) {
      e = BackendException('server.tooOld', {
        'needed': minServerCmpl,
        'version': _cmplOf(i),
      });
    } else if ((i['resultFormats'] as List?)?.contains('json') != true) {
      e = BackendException('server.noJson', {'version': _cmplOf(i)});
    } else {
      return;
    }
    if (!known) throw e;
    await _checkVersions(fresh: true);
  }

  /// 3.0.0 (6ef5ea8), older servers name no commit
  static String _cmplOf(Map<String, dynamic> i) {
    final build = i['cmplBuild'];
    return '${i['cmpl']}${build is String && build.isNotEmpty ? ' ($build)' : ''}';
  }

  @override
  Future<List<String>> solvers() async => [
    for (final s in (await info())['solvers'] as List? ?? const []) '$s',
  ];

  @override
  Future<String?> version({bool fresh = false}) async =>
      _cmplOf(await info(fresh: fresh));

  @override
  Future<SolveRun> solve(SolveRequest r) async {
    if (apiKey.isEmpty) throw const BackendException('server.badKey');
    await _checkVersions();
    final Map<String, dynamic> a;
    try {
      a = await _call('solve', {
        'model': r.modelName,
        'files': await collect(r),
        if (r.solver != null) 'options': ['-solver', r.solver!],
        'mode': r.checkOnly ? 'check' : 'solve',
        'resultFormat': 'json',
      });
    } on BackendException catch (e) {
      // updated in the meantime
      if (e.args['reason'] == 'clientVersion') {
        await _checkVersions(fresh: true);
      }
      rethrow;
    }
    return _RemoteRun(this, a['id'] as String, [
      // the same line as cmpl writes with -onServer and -url, the output of the server does not have it
      if (!r.checkOnly) 'CMPL: Solving on CMPL server $_shownUrl\n',
    ]);
  }

  /// The server knows data files by their ending. The CmplData made from an XlsData file gets it for the way there.
  static String _sent(String name) =>
      kindOfFile(name) == FileKind.xls ? '$name.cdat' : name;
  static String _names(String text) =>
      text.replaceAllMapped(_sentName, (m) => m[1]!);
  static final _sentName = RegExp(r'(\.xdat)\.cdat\b', caseSensitive: false);

  /// The model with all files it names, also those of its included files. A file that cannot be read is left out, cmpl
  /// reports it.
  Future<Map<String, String>> collect(SolveRequest r) async {
    final result = {r.modelName: renameData(r.modelText, _sent)};
    Future<void> add(String owner, String text) async {
      for (var name in filesOfModel(r.modelName, text)) {
        final include = kindOfFile(name) == FileKind.model;
        // names in an included file belong to its own folder
        final folder = p.dirname(owner);
        if (folder != '.' && !p.isAbsolute(name)) {
          name = '${folder.replaceAll(r'\', '/')}/$name';
        }
        if (result.containsKey(_sent(name))) continue;
        try {
          final t =
              r.unsaved[name] ?? (await files.read(r.directory, name)).text;
          result[_sent(name)] = t;
          if (include || kindOfFile(name) == FileKind.other) await add(name, t);
        } catch (_) {
          // reported by cmpl
        }
      }
    }

    await add(r.modelName, r.modelText);
    return result;
  }
}

class _RemoteRun implements SolveRun {
  final RemoteBackend _server;
  final String _id;
  final _output = StreamController<String>();
  final _result = Completer<SolveResult>();
  bool _cancelled = false;

  /// [head] are lines before the output of the server
  _RemoteRun(this._server, this._id, List<String> head) {
    head.forEach(_output.add);
    _run();
  }

  @override
  Stream<String> get output => _output.stream;

  @override
  Future<SolveResult> get result => _result.future;

  Future<void> _run() async {
    var offset = 0, failed = 0;
    var rest = ''; // last line, not yet complete
    try {
      while (true) {
        final Map<String, dynamic> a;
        try {
          a = await _server._call('results', {
            'id': _id,
            'outputOffset': offset,
            'wait': 10,
          });
          failed = 0;
        } on BackendException catch (e) {
          // a short break of the connection does not matter, the server keeps the results
          if (!{'server.unreachable', 'server.notAllowed'}.contains(e.key) ||
              ++failed > 5) {
            rethrow;
          }
          await Future<void>.delayed(Duration(seconds: failed));
          continue;
        }
        offset = a['outputOffset'] as int? ?? offset;
        final text = rest + RemoteBackend._names(a['output'] as String? ?? '');
        final end = text.lastIndexOf('\n') + 1;
        if (end > 0) _output.add(text.substring(0, end));
        rest = text.substring(end);
        final status = a['status'] as String;
        if (status == 'waiting' || status == 'running') continue;
        if (rest.isNotEmpty) _output.add('$rest\n');
        _result.complete(_finished(status, a));
        return;
      }
    } catch (e, s) {
      _result.completeError(e, s);
    } finally {
      unawaited(_output.close());
    }
  }

  SolveResult _finished(String status, Map<String, dynamic> a) {
    if (status == 'cancelled') {
      if (_cancelled) return const SolveResult(cancelled: true);
      throw BackendException('server.stopped', {'message': '${a['message']}'});
    }
    final messages = a['messages'] as Map<String, dynamic>?;
    final solution = a['solution'] as Map<String, dynamic>?;
    final text = RemoteBackend._names('${a['message'] ?? ''}');
    if (status == 'error' && (a['reason'] != 'cmpl' || messages == null)) {
      throw BackendException('server.stopped', {'message': text});
    }
    return SolveResult(
      // the documents are only there if they have content
      messages: messages == null
          ? const CmplMessages('ok', [])
          : CmplMessages.fromJson(
              jsonDecode(RemoteBackend._names(jsonEncode(messages)))
                  as Map<String, dynamic>,
            ),
      solutions: solution == null ? null : CmplSolutions.fromJson(solution),
    );
  }

  @override
  Future<void> cancel() async {
    if (_result.isCompleted || _cancelled) return;
    _cancelled = true;
    try {
      await _server._call('cancel', {'id': _id});
    } on BackendException {
      // the server ends the problem itself when nobody asks for it any more
      if (!_result.isCompleted) {
        _result.complete(const SolveResult(cancelled: true));
      }
      return;
    }
    await _result.future.then<void>((_) {}, onError: (_) {});
  }
}
