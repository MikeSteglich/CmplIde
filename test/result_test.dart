import 'package:cmpl_ide/model/cmpl_result.dart';
import 'package:flutter_test/flutter_test.dart';

const _solution = '''
{
  "format": "CmplSolution",
  "formatVersion": 2,
  "model": {"name": "m.cmpl", "type": "LP", "variables": 2, "constraints": 1},
  "objective": {"name": "profit", "sense": "max"},
  "solver": {"name": "HIGHS", "message": "OPTIMAL"},
  "status": "optimal",
  "new": {"in": ["a", "later", "version"]},
  "solutions": [
    {
      "status": "optimal",
      "solverStatus": "OPTIMAL",
      "objectiveValue": 1.5,
      "variables": [
        {"name": "x[a,b,1]", "symbol": "x", "index": ["a,b", 1], "type": "C", "activity": 1.5, "lowerBound": 0, "upperBound": null, "marginal": null}
      ],
      "constraints": [
        {"name": "c", "symbol": "c", "index": [], "type": "L", "activity": 2, "lowerBound": null, "upperBound": 2, "marginal": -0.5}
      ]
    }
  ]
}
''';
const _messages = '''
{
  "format": "CmplMessages",
  "formatVersion": 2,
  "status": "error",
  "messages": [
    {"type": "warning", "module": "compile", "text": "a", "location": null, "locationText": ""},
    {"type": "fatal", "module": "compile", "text": "b", "location": {"file": "m.cmpl", "line": 3, "column": 7}, "locationText": "m.cmpl:3.7",
     "related": [
       {"text": "c", "location": {"file": "d.cdat", "line": 9, "column": null}, "locationText": "d.cdat:9"}]}
  ]
}
''';

(OutputSplitter, String) _split(String output) {
  final text = StringBuffer();
  final splitter = OutputSplitter(text.write);
  (output.split('\n')..removeLast()).forEach(splitter.addLine);
  return (splitter, '$text');
}

void main() {
  test('documents between the lines of the output', () {
    final (r, text) = _split(
      'Solver\n{\n}\n'
      'CMPL: Writing solution to CmplSolution file > (stdout)\n$_solution'
      'between\n'
      'CMPL: Writing CmplMessages to file > (stdout)\n$_messages'
      'end\n',
    );
    expect(text, 'Solver\n{\n}\nbetween\nend\n');
    expect(r.oldCmpl, isFalse);

    final s = r.solutions!;
    expect(
      (s.objectiveName, s.objectiveSense, s.nrOfVariables, s.nrOfConstraints),
      ('profit', 'max', 2, 1),
    );
    expect((s.solver, s.solverMessage), ('HIGHS', 'OPTIMAL'));
    final x = s.solutions.single;
    expect((x.status, x.value), ('OPTIMAL', 1.5));
    final v = x.variables.single, c = x.constraints.single;
    expect((v.symbol, v.index.join('|')), ('x', 'a,b|1'));
    expect((v.activity, v.lower, v.upper, v.marginal), (1.5, 0, null, null));
    expect((c.lower, c.upper, c.marginal), (null, 2, -0.5));

    final m = r.messages!;
    expect(m.status, 'error');
    expect(
      [for (final x in m.messages) (x.isError, x.file, x.line, x.description)],
      [(false, '', 0, 'a'), (true, 'm.cmpl', 3, 'b'), (true, 'd.cdat', 9, 'c')],
    );
  });

  test('cmpl before JSON, a run that was stopped', () {
    var (r, _) = _split(
      'CMPL: Writing CmplMessages to file > (stdout)\n<?xml version="1.0"?>\n<CmplMessages>\n',
    );
    expect((r.oldCmpl, r.messages), (true, null));
    (r, _) = _split(
      'CMPL: Writing CmplMessages to file > (stdout)\n${_messages.substring(0, 60)}\n',
    );
    expect((r.oldCmpl, r.messages), (false, null));
  });
}
