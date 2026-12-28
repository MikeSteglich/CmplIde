import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:re_editor/re_editor.dart';
import 'package:re_highlight/re_highlight.dart';

import '../model/cmpl_syntax.dart';

/// Colours of a model in the editor, which depend on what its names stand for.
class ModelColours {
  late final CodeLineEditingController editor;

  /// by the names of [Meaning]
  Map<String, TextStyle> styles = const {};

  Map<String, Meaning> _names = const {};

  /// names of the data and included files
  set names(Map<String, Meaning> v) {
    if (mapEquals(v, _names)) return;
    _names = v;
    _of = null;
    mode = Mode(name: 'CMPL');
  }

  /// The editor paints its lines again when it gets a new one. It has no rules, the colours come from [span].
  Mode mode = Mode(name: 'CMPL');

  CodeLines? _of;
  List<List<Word>> _lines = const [];

  /// words by lines, with their places in the line
  void _read() {
    if (identical(_of, editor.codeLines)) return;
    _of = editor.codeLines;
    final text = _of!.asString(TextLineBreak.lf, false);
    final starts = [0];
    for (var i = text.indexOf('\n'); i >= 0; i = text.indexOf('\n', i + 1)) {
      starts.add(i + 1);
    }
    _lines = [for (final _ in starts) []];
    var line = 0;
    for (final w in ModelSyntax(text, _names).words) {
      while (line + 1 < starts.length && starts[line + 1] <= w.start) {
        line++;
      }
      // a comment may go over several lines
      for (var l = line; l < starts.length && starts[l] < w.end; l++) {
        final end = l + 1 < starts.length ? starts[l + 1] - 1 : text.length;
        final from = max(w.start, starts[l]) - starts[l];
        final to = min(w.end, end) - starts[l];
        if (to > from) _lines[l].add(Word(from, to, w.meaning));
      }
    }
  }

  TextSpan span({
    required BuildContext context,
    required int index,
    required CodeLine codeLine,
    required TextSpan textSpan,
    required TextStyle style,
  }) {
    _read();
    if (index >= _lines.length) return textSpan;
    final text = codeLine.text, parts = <TextSpan>[];
    var pos = 0;
    for (final w in _lines[index]) {
      if (w.start < pos || w.end > text.length) continue;
      if (w.start > pos)
        parts.add(TextSpan(text: text.substring(pos, w.start)));
      parts.add(
        TextSpan(
          text: text.substring(w.start, w.end),
          style: styles[w.meaning.name],
        ),
      );
      pos = w.end;
    }
    if (pos < text.length) parts.add(TextSpan(text: text.substring(pos)));
    return TextSpan(style: style, children: parts);
  }
}
