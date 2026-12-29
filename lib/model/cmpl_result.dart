/// Messages and solution of a run of cmpl, read from the JSON documents cmpl writes to stdout
/// (cmpl -cmsg 1 -solution 1), and the separation of these documents from the output for the user.
/// Unknown fields are ignored, null means that there is no such value.
library;

import 'dart:convert';

class CmplMessage {
  final String type; // warning, error or fatal
  final String file; // empty without a location
  final int line; // from 1, 0 without a location
  final int column;
  final String description;
  const CmplMessage(
    this.type,
    this.file,
    this.line,
    this.column,
    this.description,
  );

  bool get isError => type != 'warning';

  factory CmplMessage.fromJson(String type, Map<String, dynamic> x) {
    final l = x['location'] as Map<String, dynamic>? ?? const {};
    return CmplMessage(
      type,
      l['file'] as String? ?? '',
      (l['line'] as num?)?.toInt() ?? 0,
      (l['column'] as num?)?.toInt() ?? 1,
      x['text'] as String? ?? '',
    );
  }

  CmplMessage inFile(String name) =>
      CmplMessage(type, name, line, column, description);
}

class CmplMessages {
  final String status; // ok, warning, error
  final List<CmplMessage> messages;
  const CmplMessages(this.status, this.messages);

  factory CmplMessages.fromJson(Map<String, dynamic> json) =>
      CmplMessages(json['status'] as String? ?? '', [
        for (final m in _maps(json['messages']))
          // further places of a message stand below it
          for (final x in [m, ..._maps(m['related'])])
            CmplMessage.fromJson(m['type'] as String? ?? 'error', x),
      ]);
}

Iterable<Map<String, dynamic>> _maps(Object? list) =>
    (list as List? ?? const []).cast<Map<String, dynamic>>();

double? _number(Object? x) => (x as num?)?.toDouble();

/// Variable or constraint of a solution.
class SolutionLine {
  final String name;
  final String symbol; // the name without its index
  final List<String> index;
  final String type; // variables: C, I, B - constraints: L, G, E, N
  final double activity;
  final double? lower; // null if there is no bound
  final double? upper;
  final double? marginal; // null if there is none
  const SolutionLine(
    this.name,
    this.symbol,
    this.index,
    this.type,
    this.activity,
    this.lower,
    this.upper,
    this.marginal,
  );

  factory SolutionLine.fromJson(Map<String, dynamic> x) {
    final name = x['name'] as String? ?? '';
    return SolutionLine(
      name,
      x['symbol'] as String? ?? name,
      [for (final i in x['index'] as List? ?? const []) '$i'],
      x['type'] as String? ?? '',
      _number(x['activity']) ?? 0,
      _number(x['lowerBound']),
      _number(x['upperBound']),
      _number(x['marginal']),
    );
  }
}

class Solution {
  final String status; // in the words of the solver
  final double value;
  final List<SolutionLine> variables;
  final List<SolutionLine> constraints;
  const Solution(this.status, this.value, this.variables, this.constraints);

  factory Solution.fromJson(Map<String, dynamic> x) => Solution(
    x['solverStatus'] as String? ?? x['status'] as String? ?? '',
    _number(x['objectiveValue']) ?? 0,
    [for (final v in _maps(x['variables'])) SolutionLine.fromJson(v)],
    [for (final c in _maps(x['constraints'])) SolutionLine.fromJson(c)],
  );
}

class CmplSolutions {
  final String objectiveName;
  final String objectiveSense;
  final int nrOfVariables;
  final int nrOfConstraints;
  final String solver;
  final String solverMessage;
  final List<Solution> solutions;
  final Map<String, dynamic> json; // the whole document
  const CmplSolutions(
    this.objectiveName,
    this.objectiveSense,
    this.nrOfVariables,
    this.nrOfConstraints,
    this.solver,
    this.solverMessage,
    this.solutions,
    this.json,
  );

  factory CmplSolutions.fromJson(Map<String, dynamic> json) {
    Map<String, dynamic> part(String name) =>
        json[name] as Map<String, dynamic>? ?? const {};
    final model = part('model');
    final objective = part('objective');
    final solver = part('solver');
    return CmplSolutions(
      objective['name'] as String? ?? '',
      objective['sense'] as String? ?? '',
      (model['variables'] as num?)?.toInt() ?? 0,
      (model['constraints'] as num?)?.toInt() ?? 0,
      solver['name'] as String? ?? '',
      solver['message'] as String? ?? '',
      [for (final s in _maps(json['solutions'])) Solution.fromJson(s)],
      json,
    );
  }
}

/// Separates the JSON documents from the lines of the output of cmpl and its solver. A document follows the line that
/// announces it, its first and last line are only a brace.
class OutputSplitter {
  final void Function(String text) onText;
  StringBuffer? _json;
  bool _announced = false;

  CmplMessages? messages;
  CmplSolutions? solutions;

  /// cmpl wrote XML, as before it wrote JSON
  bool oldCmpl = false;

  OutputSplitter(this.onText);

  static const _announcements = [
    'CMPL: Writing solution to CmplSolution file > (stdout)',
    'CMPL: Writing CmplMessages to file > (stdout)',
  ];

  void addLine(String line) {
    final json = _json;
    if (json != null) {
      json.writeln(line);
      if (line == '}') {
        _json = null;
        _document(jsonDecode(json.toString()) as Map<String, dynamic>);
      }
    } else if (_announced && line == '{') {
      _json = StringBuffer(line);
      _announced = false;
    } else if (_announcements.contains(line)) {
      _announced = true;
    } else {
      if (_announced && line.startsWith('<?xml')) oldCmpl = true;
      onText('$line\n');
    }
  }

  void _document(Map<String, dynamic> json) {
    switch (json['format']) {
      case 'CmplMessages':
        messages = CmplMessages.fromJson(json);
      case 'CmplSolution':
        solutions = CmplSolutions.fromJson(json);
    }
  }
}

/// lines of the bytes written by a process
Stream<String> linesOf(Stream<List<int>> bytes) => bytes
    .transform(const Utf8Decoder(allowMalformed: true))
    .transform(const LineSplitter());
