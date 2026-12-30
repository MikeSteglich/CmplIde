import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../model/cmpl_result.dart';
import 'backend.dart';
import 'solver_paths.dart';

const supported = true;

Backend createLocalBackend() => LocalBackend(findCmplHome());

/// Folder of the CMPL runtime (with bin/cmpl): environment variable CMPL_STUDIO_HOME for the development, inside the
/// app on macOS (Contents/Resources/cmpl), in the folder cmpl beside the program on Windows and Linux.
String? findCmplHome() {
  final app = p.dirname(Platform.resolvedExecutable);
  for (final dir in [
    ?Platform.environment['CMPL_STUDIO_HOME'],
    p.join(app, '..', 'Resources', 'cmpl'),
    p.join(app, 'cmpl'),
    p.join(app, '..', '..', '..', '..'),
    p.join(app, '..'),
    app,
  ]) {
    if (File(_binary(dir)).existsSync()) return p.normalize(dir);
  }
  return null;
}

/// normalized, because cmpl takes the folder of its path up to the last / if there is one, also on Windows
String _binary(String home) =>
    p.normalize(p.join(home, 'bin', Platform.isWindows ? 'cmpl.exe' : 'cmpl'));

class LocalBackend extends Backend {
  final String? home;

  /// for tests: in place of the home folder of the user
  final String? userHome;
  LocalBackend(this.home, {this.userHome});

  @override
  Future<SolveRun> solve(SolveRequest r) async {
    final home = this.home;
    if (home == null) throw const BackendException('cmplNotFound');
    Directory? temp;
    final aliases = <String, String>{}; // name in the model -> temporary file
    try {
      // a folder for each run, deleted afterwards whatever has happened
      temp = await Directory.systemTemp.createTemp('cmplStudio');
      for (final e in r.unsaved.entries) {
        final f = File(
          p.join(temp.path, '${aliases.length}${p.extension(e.key)}'),
        );
        await f.writeAsString(e.value);
        aliases[e.key] = f.path;
      }
      final process = await Process.start(
        _binary(home),
        [
          r.modelName,
          ...['-data-stdin', r.modelName, '-cmsg', '1'],
          if (r.checkOnly) ...[
            '-modules',
            'check-only',
            // no solver runs, so options for it in the model are not used
            '-no-warn-unused',
          ] else ...[
            '-solution',
            '1',
            if (r.solver != null) ...['-solver', r.solver!],
          ],
          if (aliases.isNotEmpty) ...[
            '-filealias',
            for (final a in aliases.entries) '${a.key}=${a.value}',
          ],
        ],
        workingDirectory: r.directory,
        environment: {
          'CMPLHOME': '${p.normalize(home)}${p.separator}',
          // cmpl and the solver put their files there
          for (final name in Platform.isWindows ? ['TMP', 'TEMP'] : ['TMPDIR'])
            name: temp.path,
          if (userHome != null)
            'CMPL_SOLVERS': p.join(userHome!, '.cmpl3', 'solvers'),
        },
      );
      return _LocalRun(process, r, temp, aliases);
    } on ProcessException catch (e) {
      await temp?.delete(recursive: true);
      throw BackendException('cmplNotStarted', {'reason': e.message});
    }
  }

  @override
  Future<String?> version() async {
    final home = this.home;
    if (home == null) return null;
    try {
      final r = await Process.run(_binary(home), ['-v']);
      return RegExp(
        r'CMPL version:\s*(\S.*)',
      ).firstMatch('${r.stdout}${r.stderr}')?[1]?.trim();
    } on ProcessException {
      return null;
    }
  }

  @override
  Future<List<String>> solvers() async => [
    ...?(await solverSettings?.usable())?.keys,
  ];

  @override
  late final SolverSettings? solverSettings = home == null
      ? null
      : _Solvers(this, p.join(home!, 'bin'), home: userHome);
}

class _Solvers extends SolverPaths implements SolverSettings {
  final LocalBackend _backend;
  _Solvers(this._backend, super.bin, {super.home});

  @override
  List<String> get names => optionalSolvers;

  @override
  Future<String?> test(String name) async {
    final dir = await Directory.systemTemp.createTemp('cmplStudio');
    try {
      final run = await _backend.solve(
        SolveRequest(
          directory: dir.path,
          modelName: 'test.cmpl',
          modelText:
              'var: x: integer[0..10];\nobj: x -> max;\ncon: 2 * x <= 7;\n',
          solver: name,
        ),
      );
      final lines = <String>[];
      run.output.listen(
        (t) => lines.addAll(t.split('\n').where((l) => l.trim().isNotEmpty)),
      );
      final limit = Timer(const Duration(seconds: 60), run.cancel);
      final r = await run.result;
      limit.cancel();
      final s = r.solutions;
      if (s?.solver.toUpperCase() == name &&
          s!.solutions.firstOrNull?.value == 3) {
        return null;
      }
      return r.messages?.messages.firstOrNull?.description ??
          (lines.isEmpty ? '' : lines.last.trim());
    } finally {
      try {
        await dir.delete(recursive: true);
      } on FileSystemException {
        // still in use, the system clears its folder for temporary files
      }
    }
  }
}

class _LocalRun implements SolveRun {
  final Process _process;
  final SolveRequest _request;
  final Directory _temp;
  final Map<String, String> _aliases;
  final _output = StreamController<String>();
  final _result = Completer<SolveResult>();
  bool _cancelled = false;
  Completer<void>? _stopped; // when cancelled: all programs have ended

  _LocalRun(this._process, this._request, this._temp, this._aliases) {
    _run();
  }

  @override
  Stream<String> get output => _output.stream;

  @override
  Future<SolveResult> get result => _result.future;

  Future<void> _run() async {
    // cmpl may end before it has read all, e.g. when cancelled
    unawaited(_process.stdin.done.catchError((_) {}));
    _process.stdin.add(utf8.encode(_request.modelText));
    unawaited(_process.stdin.close().catchError((_) {}));

    void show(String text) {
      if (!_output.isClosed) _output.add(_names(text));
    }

    final splitter = OutputSplitter(show);
    final out = linesOf(_process.stdout).forEach(splitter.addLine);
    final err = linesOf(_process.stderr).forEach((l) => show('$l\n'));
    try {
      final code = await _process.exitCode;
      await _stopped?.future; // a solver may still write
      await _deleteTemp();
      await Future.wait([
        out,
        err,
      ]).timeout(const Duration(seconds: 5), onTimeout: () => const []);
      CmplMessages? messages;
      CmplSolutions? solutions;
      if (!_cancelled) {
        messages = splitter.messages;
        solutions = splitter.solutions;
      }
      if (splitter.oldCmpl && !_cancelled) {
        throw const BackendException('run.oldCmpl');
      }
      _result.complete(
        SolveResult(
          cancelled: _cancelled,
          exitCode: code,
          messages: messages == null
              ? null
              : CmplMessages(messages.status, [
                  for (final m in messages.messages) m.inFile(_names(m.file)),
                ]),
          solutions: solutions,
        ),
      );
    } catch (e, s) {
      _result.completeError(e, s);
    } finally {
      await _output.close();
    }
  }

  Future<void> _deleteTemp() async {
    // Windows deletes a file only when no program has it open any more
    for (var i = 0; i < 20; i++) {
      try {
        if (await _temp.exists()) await _temp.delete(recursive: true);
        return;
      } on FileSystemException {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  }

  /// the names of the project in place of those of the temporary files
  String _names(String text) {
    _aliases.forEach((name, path) => text = text.replaceAll(path, name));
    return text;
  }

  @override
  Future<void> cancel() async {
    if (_result.isCompleted || _cancelled) return;
    _cancelled = true;
    final stopped = _stopped = Completer();
    try {
      await _stop();
    } finally {
      stopped.complete();
    }
    await _result.future.then<void>((_) {}, onError: (_) {});
  }

  Future<void> _stop() async {
    if (Platform.isWindows) {
      await Process.run('taskkill', ['/T', '/F', '/PID', '${_process.pid}']);
      await _process.exitCode;
      return;
    }
    // cmpl stops the solver, deletes its files and ends. The process tree is read before, to stop what is left of it
    // afterwards.
    final tree = await _descendants(_process.pid);
    _process.kill(ProcessSignal.sigterm);
    final ended = await _process.exitCode
        .then((_) => true)
        .timeout(const Duration(seconds: 5), onTimeout: () => false);
    if (!ended) _process.kill(ProcessSignal.sigkill);
    for (var i = 0; i < 20; i++) {
      final left = await _alive(tree);
      if (left.isEmpty) break;
      if (i >= 10) {
        for (final p in left) {
          Process.killPid(p, ProcessSignal.sigkill);
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    await _process.exitCode;
  }

  /// pid -> (parent, start time) - the start time tells a process from a later one with the same pid
  static Future<Map<int, (int, String)>> _processes() async {
    final r = await Process.run(
      'ps',
      ['-A', '-o', 'pid=,ppid=,lstart='],
      environment: {'LC_ALL': 'C'},
    );
    final result = <int, (int, String)>{};
    for (final line in (r.stdout as String).split('\n')) {
      final f = line.trim().split(RegExp(r'\s+'));
      if (f.length < 3) continue;
      result[int.parse(f[0])] = (int.parse(f[1]), f.skip(2).join(' '));
    }
    return result;
  }

  final _started = <int, String>{};

  Future<List<int>> _descendants(int root) async {
    final all = await _processes();
    final result = <int>[];
    var parents = {root};
    while (parents.isNotEmpty) {
      parents = {
        for (final e in all.entries)
          if (parents.contains(e.value.$1)) e.key,
      }.difference(result.toSet());
      result.addAll(parents);
    }
    for (final p in result) {
      _started[p] = all[p]!.$2;
    }
    return result;
  }

  Future<List<int>> _alive(List<int> pids) async {
    if (pids.isEmpty) return const [];
    final all = await _processes();
    return [
      for (final p in pids)
        if (all[p]?.$2 == _started[p]) p,
    ];
  }
}
