/// Solvers of the user: ~/.cmpl3/solvers has a line with name and path for each, which goes before cmpl.opt of CMPL.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'backend.dart';

/// solvers CMPL can use but does not bring along
const optionalSolvers = ['CBC', 'GLPK', 'CPLEX', 'GUROBI'];

final _entry = RegExp(r'^\s*([A-Za-z]\w*)\s+(\S.*?)\s*$');

/// name in capital letters -> path; of several lines for a solver the last one counts
Map<String, String> readSolvers(String text) => {
  for (final line in const LineSplitter().convert(text))
    if (_entry.firstMatch(line) case final m?) m[1]!.toUpperCase(): m[2]!,
};

/// [text] with [path] for the solver [name], null: without it. Comments and other lines stay as they are.
String withSolver(String text, String name, String? path) {
  final end = text.contains('\r\n') ? '\r\n' : '\n';
  final lines = const LineSplitter().convert(text);
  final places = [
    for (final (i, line) in lines.indexed)
      if (_entry.firstMatch(line)?[1]?.toUpperCase() == name) i,
  ];
  if (path != null) {
    final line = '$name $path';
    places.isEmpty ? lines.add(line) : lines[places.removeLast()] = line;
  }
  for (final i in places.reversed) {
    lines.removeAt(i);
  }
  return lines.isEmpty ? '' : '${lines.join(end)}$end';
}

/// numbers by their value: gurobi1200 after gurobi950
int _byVersion(String a, String b) {
  final parts = RegExp(r'\d+|\D+');
  final x = parts.allMatches(a).toList(), y = parts.allMatches(b).toList();
  for (var i = 0; i < x.length && i < y.length; i++) {
    final m = x[i][0]!, n = y[i][0]!;
    final u = int.tryParse(m), v = int.tryParse(n);
    final c = u != null && v != null ? u.compareTo(v) : m.compareTo(n);
    if (c != 0) return c;
  }
  return x.length.compareTo(y.length);
}

class SolverPaths {
  /// folder of cmpl and cmpl.opt
  final String bin;

  /// home folder of the user
  final String? home;
  SolverPaths(this.bin, {String? home})
    : home =
          home ??
          Platform.environment[Platform.isWindows ? 'USERPROFILE' : 'HOME'];

  File? get _file =>
      home == null ? null : File(p.join(home!, '.cmpl3/solvers'));

  Future<String> _text(File? f) async {
    try {
      return f == null
          ? ''
          : utf8.decode(await f.readAsBytes(), allowMalformed: true);
    } on FileSystemException {
      return '';
    }
  }

  /// entries of the user
  Future<Map<String, String>> own() async => readSolvers(await _text(_file));

  /// program of every solver that can be used, in the order of cmpl.opt
  Future<Map<String, String>> usable() async {
    final standard = readSolvers(await _text(File(p.join(bin, 'cmpl.opt'))));
    final result = <String, String>{};
    final all = {
      ...standard,
      // cmpl does not take other paths from there
      for (final e in (await own()).entries)
        if (p.isAbsolute(e.value) || RegExp(r'^~[/\\]').hasMatch(e.value))
          e.key: e.value,
    };
    for (final MapEntry(key: name, value: path) in all.entries) {
      // the script needs Python and packages, it says nothing about Gurobi
      if (p.basename(path).startsWith('gurobiCmpl')) continue;
      final full = _full(path);
      for (final f in [full, if (Platform.isWindows) '$full.exe']) {
        if (isProgram(f)) {
          result[name] = f;
          break;
        }
      }
    }
    return result;
  }

  String _full(String path) => p.normalize(
    home != null && RegExp(r'^~[/\\]').hasMatch(path)
        ? p.join(home!, path.substring(2))
        : p.join(bin, path),
  );

  static bool isProgram(String path) {
    final s = File(path).statSync();
    return s.type == FileSystemEntityType.file &&
        (Platform.isWindows || s.mode & 0x49 != 0);
  }

  Future<void> set(String name, String? path) async {
    final f = _file;
    if (f == null) throw const FileSystemException('no home folder');
    final old = await _text(f), text = withSolver(old, name, path);
    if (text == old) return;
    // a file with this name is not touched
    if (await FileSystemEntity.isFile(f.parent.path)) {
      throw BackendException('solvers.fileInTheWay', {'path': f.parent.path});
    }
    if (!await f.parent.exists()) {
      await f.parent.create(recursive: true);
      if (!Platform.isWindows) {
        await Process.run('chmod', ['700', f.parent.path]);
      }
    }
    await f.writeAsString(text);
  }

  /// program of the solver [name] at the usual places, the newest version
  Future<String?> find(String name) async {
    final program = switch (name) {
      'CBC' => 'cbc',
      'GLPK' => 'glpsol',
      'CPLEX' => 'cplex',
      _ => 'gurobi_cl',
    };
    final file = Platform.isWindows ? '$program.exe' : program;
    for (final place in _places(name)) {
      final found = _folders(
        place,
      ).map((d) => p.join(d, file)).where(isProgram).toList()..sort(_byVersion);
      if (found.isNotEmpty) return found.last;
    }
    return null;
  }

  List<String> _places(String name) {
    final env = Platform.environment;
    final h = home ?? '';
    final all = [
      ...?env['PATH']?.split(Platform.isWindows ? ';' : ':'),
      if (name == 'GUROBI' && env['GUROBI_HOME'] != null)
        '${env['GUROBI_HOME']}/bin',
      for (final conda in ['anaconda3', 'miniconda3', 'miniforge3']) ...[
        '$h/$conda/${Platform.isWindows ? 'Library/bin' : 'bin'}',
        if (!Platform.isWindows) '/opt/$conda/bin',
      ],
    ];
    if (Platform.isWindows) {
      final drives = {env['SystemDrive'] ?? 'C:', 'C:', 'D:'};
      final programs = {
        ?env['ProgramFiles'],
        ?env['ProgramFiles(x86)'],
        r'C:\Program Files',
      };
      return [
        ...switch (name) {
          'CPLEX' => [
            for (final d in programs)
              '$d/IBM/ILOG/CPLEX_Studio*/cplex/bin/x64_win64',
          ],
          'GUROBI' => [for (final d in drives) '$d/gurobi*/win64/bin'],
          'CBC' => [
            for (final d in {...programs, for (final x in drives) '$x/'}) ...[
              '$d/cbc*/bin',
              '$d/coin-or*/bin',
            ],
          ],
          _ => [
            for (final d in {...programs, for (final x in drives) '$x/'}) ...[
              '$d/glpk*/w64',
              '$d/winglpk*/w64',
              '$d/winglpk*/glpk*/w64',
              '$d/GnuWin32/bin',
            ],
          ],
        },
        'C:/ProgramData/chocolatey/bin',
        ...all,
      ];
    }
    return [
      if (name == 'CPLEX')
        for (final d in [
          if (Platform.isMacOS) ...[
            '/Applications',
            '$h/Applications',
            '$h/Applications/IBM/ILOG',
          ],
          '/opt/ibm/ILOG',
          '/opt/IBM/ILOG',
          '$h/ibm/ILOG',
          h,
        ]) ...[
          if (Platform.isMacOS) '$d/CPLEX_Studio*/cplex/bin/arm64_osx',
          '$d/CPLEX_Studio*/cplex/bin/*',
        ],
      if (name == 'GUROBI')
        for (final d in ['/Library', '/opt', h]) ...[
          '$d/gurobi*/macos_universal2/bin',
          '$d/gurobi*/*/bin',
        ],
      '/opt/homebrew/bin',
      '/usr/local/bin',
      '/usr/bin',
      '$h/.local/bin',
      ...all,
    ];
  }

  /// folders for a path whose parts may contain *
  static List<String> _folders(String pattern) {
    final parts = p.split(pattern);
    var result = [parts.first];
    for (final part in parts.skip(1)) {
      if (!part.contains('*')) {
        result = [for (final d in result) p.join(d, part)];
        continue;
      }
      final name = RegExp(
        '^${part.split('*').map(RegExp.escape).join('.*')}\$',
        caseSensitive: false,
      );
      result = [
        for (final d in result)
          for (final e in _list(d))
            if (name.hasMatch(p.basename(e.path))) e.path,
      ];
    }
    return result;
  }

  static List<FileSystemEntity> _list(String dir) {
    try {
      return Directory(dir).listSync();
    } on FileSystemException {
      return const [];
    }
  }
}
