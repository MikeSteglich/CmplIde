/// Messages and solution of a run of cmpl, read from the XML documents cmpl writes to stdout
/// (cmpl -cmsg 1 -solution 1), and the separation of these documents from the output for the user.
library;

import 'dart:convert';

import 'package:xml/xml.dart';

class CmplMessage {
  final String type; // error or warning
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

  bool get isError => type.contains('error');

  static final _location = RegExp(r'^(.*?):(\d+)(?:\.(\d+))?');

  factory CmplMessage.fromXml(XmlElement x) {
    final location = (x.getAttribute('location') ?? '')
        .split(', called from:')
        .first;
    final m = _location.firstMatch(location);
    // errors in a data file are reported at the header line of the model, the place is in the text
    final text = x.getAttribute('description') ?? '';
    final d = RegExp(r"in '([^']+)' line (\d+)").firstMatch(text);
    if (d != null) {
      return CmplMessage(
        x.getAttribute('type') ?? '',
        d[1]!,
        int.parse(d[2]!),
        1,
        text,
      );
    }
    return CmplMessage(
      x.getAttribute('type') ?? '',
      m?[1] ?? '',
      int.tryParse(m?[2] ?? '') ?? 0,
      int.tryParse(m?[3] ?? '') ?? 1,
      text,
    );
  }

  CmplMessage inFile(String name) =>
      CmplMessage(type, name, line, column, description);
}

class CmplMessages {
  final String status; // normal, warning, error
  final String text;
  final List<CmplMessage> messages;
  const CmplMessages(this.status, this.text, this.messages);

  factory CmplMessages.parse(String xml) {
    final root = XmlDocument.parse(xml).rootElement;
    final general = root.getElement('general');
    return CmplMessages(
      general?.getElement('generalStatus')?.innerText ?? '',
      general?.getElement('message')?.innerText ?? '',
      [
        ...?root
            .getElement('messages')
            ?.findElements('message')
            .map(CmplMessage.fromXml),
      ],
    );
  }
}

/// Variable or constraint of a solution. The bounds stay text ("inf").
class SolutionLine {
  final String name;
  final String type; // variables: C, I, B - constraints: L, G, E, N
  final double activity;
  final String lower;
  final String upper;
  final String marginal; // empty if there is none
  const SolutionLine(
    this.name,
    this.type,
    this.activity,
    this.lower,
    this.upper,
    this.marginal,
  );

  factory SolutionLine.fromXml(XmlElement x) => SolutionLine(
    x.getAttribute('name') ?? '',
    x.getAttribute('type') ?? '',
    double.tryParse(x.getAttribute('activity') ?? '') ?? 0,
    x.getAttribute('lowerBound') ?? '',
    x.getAttribute('upperBound') ?? '',
    x.getAttribute('marginal') ?? '',
  );
}

class Solution {
  final String status;
  final double value;
  final List<SolutionLine> variables;
  final List<SolutionLine> constraints;
  const Solution(this.status, this.value, this.variables, this.constraints);
}

class CmplSolutions {
  final String objectiveName;
  final String objectiveSense;
  final int nrOfVariables;
  final int nrOfConstraints;
  final String solver;
  final String solverMessage;
  final List<Solution> solutions;
  final String xml; // the whole document
  const CmplSolutions(
    this.objectiveName,
    this.objectiveSense,
    this.nrOfVariables,
    this.nrOfConstraints,
    this.solver,
    this.solverMessage,
    this.solutions,
    this.xml,
  );

  factory CmplSolutions.parse(String xml) {
    final root = XmlDocument.parse(xml).rootElement;
    String g(String name) =>
        root.getElement('general')?.getElement(name)?.innerText ?? '';
    return CmplSolutions(
      g('objectiveName'),
      g('objectiveSense'),
      int.tryParse(g('nrOfVariables')) ?? 0,
      int.tryParse(g('nrOfConstraints')) ?? 0,
      g('solverName'),
      g('solverMsg'),
      [
        for (final s in root.findElements('solution'))
          Solution(
            s.getAttribute('status') ?? '',
            double.tryParse(s.getAttribute('value') ?? '') ?? 0,
            [
              ...?s
                  .getElement('variables')
                  ?.findElements('variable')
                  .map(SolutionLine.fromXml),
            ],
            // linearConstraints and further groups of constraints
            [
              for (final c in s.childElements.where(
                (c) => c.localName != 'variables',
              ))
                ...c.childElements.map(SolutionLine.fromXml),
            ],
          ),
      ],
      xml,
    );
  }
}

/// Separates the XML documents from the lines of the output of cmpl and its solver.
class OutputSplitter {
  final void Function(String text) onText;
  final List<String> documents = [];
  StringBuffer? _xml;

  OutputSplitter(this.onText);

  static const _announced = [
    'CMPL: Writing solution to CmplSolution file > (stdout)',
    'CMPL: Writing CmplMessages to file > (stdout)',
  ];

  void addLine(String line) {
    final xml = _xml;
    if (xml != null) {
      xml.writeln(line);
      if (line.startsWith('</CmplSolutions>') ||
          line.startsWith('</CmplMessages>')) {
        documents.add(xml.toString());
        _xml = null;
      }
    } else if (line.startsWith('<?xml')) {
      _xml = StringBuffer()..writeln(line);
    } else if (!_announced.contains(line)) {
      onText('$line\n');
    }
  }

  CmplMessages? get messages {
    final d = documents.where((d) => d.contains('<CmplMessages')).lastOrNull;
    return d == null ? null : CmplMessages.parse(d);
  }

  CmplSolutions? get solutions {
    final d = documents.where((d) => d.contains('<CmplSolutions')).lastOrNull;
    return d == null ? null : CmplSolutions.parse(d);
  }
}

/// lines of the bytes written by a process
Stream<String> linesOf(Stream<List<int>> bytes) => bytes
    .transform(const Utf8Decoder(allowMalformed: true))
    .transform(const LineSplitter());
