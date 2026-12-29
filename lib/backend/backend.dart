/// Computing of the app: local (cmpl as child process, everything over stdin and stdout) or on a CMPL server
/// (backend_remote.dart).
library;

import '../model/cmpl_result.dart';
import 'backend_local_stub.dart'
    if (dart.library.io) 'backend_local_io.dart'
    as local;

class BackendException implements Exception {
  final String key; // key of the text in assets/i18n
  final Map<String, Object> args;
  const BackendException(this.key, [this.args = const {}]);

  @override
  String toString() => '$key $args';
}

class SolveRequest {
  /// folder of the project, data files are searched there
  final String directory;
  final String modelName;
  final String modelText;

  /// further files with changes not yet saved: name as in the model, text
  final Map<String, String> unsaved;

  /// name of the solver, null: as set in the model or cmpl.opt
  final String? solver;

  /// only check the model
  final bool checkOnly;

  const SolveRequest({
    required this.directory,
    required this.modelName,
    required this.modelText,
    this.unsaved = const {},
    this.solver,
    this.checkOnly = false,
  });
}

class SolveResult {
  final bool cancelled;
  final int exitCode;
  final CmplMessages? messages;
  final CmplSolutions? solutions;
  const SolveResult({
    this.cancelled = false,
    this.exitCode = 0,
    this.messages,
    this.solutions,
  });

  /// cmpl ended without its messages, e.g. after a crash
  bool get broken => !cancelled && messages == null;
}

/// A running computation.
abstract class SolveRun {
  /// output of cmpl and the solver while they run
  Stream<String> get output;
  Future<SolveResult> get result;

  /// stops cmpl with all its child processes, completes when all of them have ended
  Future<void> cancel();
}

/// Programs of the solvers that CMPL can use but does not bring along, on this computer.
abstract class SolverSettings {
  /// names of these solvers
  List<String> get names;

  /// programs that can be used, by name
  Future<Map<String, String>> usable();

  /// programs entered by the user, by name
  Future<Map<String, String>> own();

  /// null: without an entry
  Future<void> set(String name, String? path);

  /// looks at the usual places
  Future<String?> find(String name);

  /// Solves a small model with the solver. Returns null if it works, else what cmpl or the solver says.
  Future<String?> test(String name);
}

abstract class Backend {
  /// null on a server
  SolverSettings? get solverSettings => null;

  Future<SolveRun> solve(SolveRequest request);

  /// solvers that can be chosen
  Future<List<String>> solvers();

  /// version of cmpl with its commit if known, e.g. 3.0.0 (6ef5ea8), null if there is none
  Future<String?> version();
}

const localSupported = local.supported;

Backend createLocalBackend() => local.createLocalBackend();
