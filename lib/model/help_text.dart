/// Text of the short help: one file per language (assets/help/en.md, de.md, ...) with all topics in the same order.
///
/// Only a small part of Markdown is used:
/// # id | Title            a topic
/// ## Heading
/// - entry                 list
/// | term | meaning |      table without a head
/// ``` ... ```             program text; after "run" follows the objective value for the test with cmpl
/// everything else is a paragraph of one line, with **bold**, `code` and [links](#id) to other topics or to a
/// page: [links](https://...)
library;

enum HelpKind { heading, paragraph, entry, row, code }

class HelpBlock {
  final HelpKind kind;

  /// one text, for a row two
  final List<String> texts;

  /// expected objective value of a complete model
  final String? result;
  const HelpBlock(this.kind, this.texts, [this.result]);
}

class HelpTopic {
  final String id, title;
  final List<HelpBlock> blocks;
  HelpTopic(this.id, this.title, this.blocks);

  /// all [words] (in lower case) appear in the topic
  bool contains(Iterable<String> words) => words.every(_plain.contains);
  late final String _plain = [
    title,
    for (final b in blocks)
      for (final t in b.texts)
        b.kind == HelpKind.code ? t : helpSpans(t).map((s) => s.text).join(),
  ].join('\n').toLowerCase();
}

List<HelpTopic> parseHelp(String text) {
  final topics = <HelpTopic>[];
  final lines = text.replaceAll('\r', '').split('\n');
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    if (l.trim().isEmpty) continue;
    if (l.startsWith('# ')) {
      final at = l.indexOf('|');
      topics.add(
        HelpTopic(l.substring(2, at).trim(), l.substring(at + 1).trim(), []),
      );
      continue;
    }
    final blocks = topics.last.blocks;
    if (l.startsWith('```')) {
      final code = <String>[];
      while (!lines[++i].startsWith('```')) {
        code.add(lines[i]);
      }
      final run = l.startsWith('```run ') ? l.substring(7).trim() : null;
      blocks.add(HelpBlock(HelpKind.code, [code.join('\n')], run));
    } else if (l.startsWith('## ')) {
      blocks.add(HelpBlock(HelpKind.heading, [l.substring(3)]));
    } else if (l.startsWith('- ')) {
      blocks.add(HelpBlock(HelpKind.entry, [l.substring(2)]));
    } else if (l.startsWith('| ')) {
      final at = l.indexOf(' | ', 2);
      blocks.add(
        HelpBlock(HelpKind.row, [
          l.substring(2, at),
          l.substring(at + 3, l.lastIndexOf(' |')),
        ]),
      );
    } else {
      blocks.add(HelpBlock(HelpKind.paragraph, [l]));
    }
  }
  return topics;
}

/// part of a line; [link] is the id of a topic or the address of a page (https://...)
typedef HelpSpan = ({String text, bool bold, bool code, String? link});

final _marks = RegExp(
  r'`([^`]+)`|\*\*(.+?)\*\*|\[([^\]]+)\]\((?:#(\w+)|(https://[^)\s]+))\)',
);

List<HelpSpan> helpSpans(String text, {bool bold = false}) {
  final spans = <HelpSpan>[];
  void plain(String t) {
    if (t.isNotEmpty) spans.add((text: t, bold: bold, code: false, link: null));
  }

  var end = 0;
  for (final m in _marks.allMatches(text)) {
    plain(text.substring(end, m.start));
    if (m[1] case final code?) {
      spans.add((text: code, bold: bold, code: true, link: null));
    } else if (m[2] case final inner?) {
      spans.addAll(helpSpans(inner, bold: true));
    } else {
      spans.add((text: m[3]!, bold: bold, code: false, link: m[4] ?? m[5]));
    }
    end = m.end;
  }
  plain(text.substring(end));
  return spans;
}

const _topicOfWord = {
  'model': {
    ...{'par', 'parameters', 'var', 'variables', 'obj', 'objectives'},
    ...{'con', 'constraints', 'real', 'integer', 'int', 'binary', 'bin'},
  },
  'sets': {'set', 'tuple', 'len', 'defset', 'count', 'rank', 'dim'},
  'loops': {
    ...{'sum', 'in', 'of', 'max', 'min', 'default', 'echo', 'format'},
    ...{'break', 'continue', 'repeat', 'ordered'},
  },
  'logic': {
    ...{'and', 'or', 'sqrt', 'exp', 'ln', 'lg', 'ld', 'abs', 'sin', 'cos'},
    ...{'tan', 'asin', 'acos', 'atan', 'sinh', 'cosh', 'tanh'},
  },
  'files': {'include'},
  'cdat': {'data', 'indices'},
  'excel': {'xlsdata', 'sheet', 'activity', 'marginal'},
  'solvers': {'solver', 'opt', 'display', 'onServer'},
};

/// topic for a word of CMPL, null if there is none
String? helpTopicOf(String word) =>
    _topicOfWord.entries.where((e) => e.value.contains(word)).firstOrNull?.key;

/// the word of [line] at the position of the cursor
String wordAt(String line, int offset) =>
    RegExp(r'\w+')
        .allMatches(line)
        .where((m) => m.start <= offset && offset <= m.end)
        .firstOrNull?[0] ??
    '';
