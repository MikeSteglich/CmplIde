import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import '../models/clp_problem.dart';
import '../models/cmpl_message.dart';

/// Dart port of Coliop's CmplRunner: starts the `cmpl` binary as an external
/// process, streams its (merged stdout+stderr) output live, and - once it has
/// finished - reads back the structured `.cmsg` message file and the `.sol`
/// solution file that cmpl writes next to the problem.
class CmplRunner {
  CmplRunner({
    required this.cmplBinary,
    required this.problem,
  });

  final String cmplBinary;
  final ClpProblem problem;

  Process? _process;
  bool _isCanceled = false;
  Timer? _killTimer;

  String generalStatus = '';
  String statusMessage = '';
  String cmplErrorMessage = '';
  int nrOfMessages = 0;
  bool solutionFound = false;
  bool msgFound = false;
  List<CmplMessage> cmplMessages = [];
  String solutionText = '';

  final StreamController<String> _outputController =
      StreamController<String>.broadcast();

  /// Live (merged) process output, equivalent to Coliop's writeCmplOutput().
  Stream<String> get output => _outputController.stream;

  void Function()? onStarted;
  void Function()? onFinished;
  void Function(String message)? onError;

  /// Starts cmpl and waits for it to finish. Mirrors CmplRunner::run().
  Future<void> run() async {
    final fileName = p.basename(problem.problem);
    final args = <String>[fileName];
    args.add('-solutionAscii');
    args.add('-cmsg');

    try {
      final executable = Platform.isMacOS ? '/bin/bash' : cmplBinary;
      final processArgs = Platform.isMacOS ? [cmplBinary, ...args] : args;
      _process = await Process.start(
        executable,
        processArgs,
        workingDirectory: problem.problemPath,
        runInShell: Platform.isWindows,
      );
    } catch (e) {
      generalStatus = 'internalError';
      cmplErrorMessage = 'Cannot execute <$cmplBinary>:\n$e';
      onError?.call(cmplErrorMessage);
      return;
    }

    onStarted?.call();

    final stdoutSub = _process!.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .listen(_outputController.add);
    final stderrSub = _process!.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .listen(_outputController.add);

    await _process!.exitCode;
    await stdoutSub.cancel();
    await stderrSub.cancel();
    _killTimer?.cancel();

    // mirrors getSolutionAndMessages()'s "if (!_isCanceled)" guard: a
    // canceled run never reports a result, matching Coliop's behaviour
    if (_isCanceled) {
      return;
    }

    await _collectResult();
    onFinished?.call();
  }

  /// Cancels the running cmpl process. Sends SIGTERM first (which cmpl - when
  /// built with process-group cleanup - forwards to the solver it started),
  /// then falls back to SIGKILL if it hasn't stopped after a few seconds.
  void cancelProblem() {
    _isCanceled = true;
    _process?.kill(ProcessSignal.sigterm);
    _killTimer = Timer(const Duration(seconds: 3), () {
      _process?.kill(ProcessSignal.sigkill);
    });
  }

  Future<void> _collectResult() async {
    if (problem.asyncMode == AsyncMode.solve ||
        problem.asyncMode == AsyncMode.retrieve) {
      msgFound = await _readCmplMessages();
    } else {
      generalStatus = 'normal';
      statusMessage = '';
      nrOfMessages = 0;
      solutionFound = false;
    }

    if ((problem.asyncMode == AsyncMode.solve ||
            problem.asyncMode == AsyncMode.retrieve) &&
        msgFound) {
      final solFile =
          File(p.join(problem.problemPath, '${problem.problemBaseName}.sol'));
      if (await solFile.exists()) {
        solutionText = await solFile.readAsString();
        await solFile.delete();
        solutionFound = true;
      } else {
        solutionFound = false;
      }
    }
  }

  Future<bool> _readCmplMessages() async {
    final file =
        File(p.join(problem.problemPath, '${problem.problemBaseName}.cmsg'));

    if (!await file.exists()) {
      generalStatus = 'internalError';
      cmplErrorMessage =
          'Something went wrong - CmplMessages cannot be read - Please check outputs';
      return false;
    }

    try {
      final content = await file.readAsString();
      final doc = XmlDocument.parse(content);
      final root = doc.rootElement;

      if (root.localName != 'CmplMessages') {
        generalStatus = 'internalError';
        cmplErrorMessage =
            'CmplMessages cannot be read - File is not a CmplMessages file';
        return false;
      }

      final general = root.getElement('general');
      if (general != null) {
        generalStatus = general.getElement('generalStatus')?.innerText ?? '';
        statusMessage = general.getElement('message')?.innerText ?? '';
      }

      final messagesEl = root.getElement('messages');
      cmplMessages = [];
      if (messagesEl != null) {
        nrOfMessages =
            int.tryParse(messagesEl.getAttribute('numberOfMessages') ?? '') ??
                0;
        for (final m in messagesEl.findElements('message')) {
          cmplMessages.add(_parseMessage(
            m.getAttribute('type') ?? '',
            m.getAttribute('location') ?? '',
            m.getAttribute('description') ?? '',
          ));
        }
      }

      await file.delete();
      return true;
    } catch (_) {
      generalStatus = 'internalError';
      cmplErrorMessage = 'CmplMessages cannot be read - XML errors';
      return false;
    }
  }

  CmplMessage _parseMessage(String type, String loc, String description) {
    int pos1 = loc.indexOf(':');
    if (Platform.isWindows && pos1 == 1) {
      pos1 = loc.indexOf(':', pos1 + 1);
    }

    final file = pos1 >= 0 ? loc.substring(0, pos1) : loc;
    final rest = pos1 >= 0 ? loc.substring(pos1 + 1) : '';
    final pos2 = rest.indexOf('.');
    final lineStr = pos2 >= 0 ? rest.substring(0, pos2) : rest;

    return CmplMessage(
      type: type,
      file: file,
      line: int.tryParse(lineStr) ?? 0,
      description: description,
    );
  }

  void dispose() {
    _killTimer?.cancel();
    _outputController.close();
  }
}
