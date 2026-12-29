/// Short help: the topics at the left, their text at the right.
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:url_launcher/url_launcher.dart';

import '../i18n/strings.dart';
import '../model/help_text.dart';
import 'theme.dart';

/// [topic]: id of the one shown first; [manual] opens the manual, null: there is none
Future<void> showHelp(
  BuildContext context,
  Strings strings, {
  String? topic,
  VoidCallback? manual,
}) async {
  final text = await rootBundle.loadString(
    'assets/help/${strings.language}.md',
  );
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (_) => _Help(strings, parseHelp(text), topic, manual),
  );
}

class _Help extends StatefulWidget {
  final Strings strings;
  final List<HelpTopic> topics;
  final String? first;
  final VoidCallback? manual;
  const _Help(this.strings, this.topics, this.first, this.manual);

  @override
  State<_Help> createState() => _HelpState();
}

class _HelpState extends State<_Help> {
  Strings get s => widget.strings;
  late HelpTopic _topic = _find(widget.first) ?? widget.topics.first;
  List<String> _words = const [];
  final _scroll = ScrollController();
  final _links = <TapGestureRecognizer>[];

  HelpTopic? _find(String? id) =>
      widget.topics.where((t) => t.id == id).firstOrNull;

  @override
  void dispose() {
    _scroll.dispose();
    _clearLinks();
    super.dispose();
  }

  void _clearLinks() {
    for (final l in _links) {
      l.dispose();
    }
    _links.clear();
  }

  void _show(HelpTopic t) {
    setState(() => _topic = t);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _search(String text) {
    _words = text.toLowerCase().split(RegExp(r'\s+'))..remove('');
    final found = _found;
    if (found.isEmpty || found.contains(_topic)) {
      setState(() {});
    } else {
      _show(found.first);
    }
  }

  List<HelpTopic> get _found => [
    for (final t in widget.topics)
      if (t.contains(_words)) t,
  ];

  //*********** text ************

  /// [text] with the words searched for marked
  List<InlineSpan> _marked(String text, TextStyle style, [String? link]) {
    TapGestureRecognizer? tap;
    if (link != null) {
      tap = TapGestureRecognizer()
        ..onTap = () {
          if (link.startsWith('https://')) {
            launchUrl(Uri.parse(link), webOnlyWindowName: '_blank');
          } else if (_find(link) case final t?) {
            _show(t);
          }
        };
      _links.add(tap);
    }
    TextSpan span(String t, TextStyle style) => TextSpan(
      text: t,
      style: style,
      recognizer: tap,
      mouseCursor: tap == null ? null : SystemMouseCursors.click,
    );
    if (_words.isEmpty) return [span(text, style)];
    final spans = <InlineSpan>[];
    var end = 0;
    for (final m in RegExp(
      _words.map(RegExp.escape).join('|'),
      caseSensitive: false,
    ).allMatches(text)) {
      if (m.start > end) spans.add(span(text.substring(end, m.start), style));
      spans.add(span(m[0]!, style.copyWith(backgroundColor: Ui.selection)));
      end = m.end;
    }
    if (end < text.length) spans.add(span(text.substring(end), style));
    return spans;
  }

  static TextStyle get _body =>
      TextStyle(fontSize: 13.5, height: 1.5, color: Ui.text);
  static TextStyle get _code =>
      _body.copyWith(fontFamily: Ui.monospace, fontSize: 12.5);

  Widget _line(String text) => Text.rich(
    TextSpan(
      children: [
        for (final x in helpSpans(text))
          ..._marked(
            x.text,
            (x.code ? _code : _body).copyWith(
              fontWeight: x.bold ? FontWeight.w600 : null,
              color: x.link == null ? null : Ui.accent,
            ),
            x.link,
          ),
      ],
    ),
  );

  Widget _table(List<HelpBlock> rows) => Table(
    columnWidths: const {0: IntrinsicColumnWidth(), 1: FlexColumnWidth()},
    border: TableBorder(horizontalInside: BorderSide(color: Ui.border)),
    children: [
      for (final r in rows)
        TableRow(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 5, 20, 5),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 230),
                child: _line(r.texts[0]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: _line(r.texts[1]),
            ),
          ],
        ),
    ],
  );

  Widget _block(HelpBlock b) => switch (b.kind) {
    HelpKind.heading => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Text.rich(
        TextSpan(
          children: _marked(
            b.texts[0],
            _body.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    ),
    HelpKind.code => Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: Ui.surfaceAlt,
        border: Border.all(color: Ui.border),
        borderRadius: BorderRadius.circular(Ui.radius),
      ),
      child: Text.rich(TextSpan(children: _marked(b.texts[0], _code))),
    ),
    HelpKind.entry => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 16, child: Text('•', style: _body)),
        Expanded(child: _line(b.texts[0])),
      ],
    ),
    _ => _line(b.texts[0]),
  };

  Widget _text() {
    _clearLinks();
    final widgets = <Widget>[], rows = <HelpBlock>[];
    void table() {
      if (rows.isEmpty) return;
      widgets.add(_table([...rows]));
      rows.clear();
    }

    for (final b in _topic.blocks) {
      if (b.kind == HelpKind.row) {
        rows.add(b);
      } else {
        table();
        widgets.add(_block(b));
      }
    }
    table();
    return SelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          Text(
            _topic.title,
            style: _body.copyWith(fontSize: 19, fontWeight: FontWeight.w600),
          ),
          ...widgets,
        ],
      ),
    );
  }

  //*********** window ************

  Widget _topics() {
    final found = _found;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            autofocus: true,
            decoration: InputDecoration(
              hintText: s('help.search'),
              prefixIcon: const Icon(Icons.search, size: 17),
              prefixIconConstraints: const BoxConstraints(minWidth: 32),
            ),
            onChanged: _search,
          ),
        ),
        Expanded(
          child: found.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Text(s('help.none'), style: Ui.small),
                )
              : ListView(
                  children: [
                    for (final t in found)
                      InkWell(
                        onTap: () => _show(t),
                        child: Container(
                          color: t == _topic ? Ui.accentLight : null,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          child: Text(
                            t.title,
                            style: TextStyle(
                              fontWeight: t == _topic ? FontWeight.w600 : null,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: Ui.surface,
    clipBehavior: Clip.antiAlias,
    insetPadding: const EdgeInsets.all(24),
    child: SizedBox(
      width: 940,
      height: 680,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    s('help'),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (widget.manual case final open?)
                  TextButton.icon(
                    onPressed: open,
                    icon: const Icon(Icons.menu_book_outlined, size: 17),
                    label: Text(s('manual')),
                  ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  tooltip: s('close'),
                  icon: const Icon(Icons.close, size: 19),
                ),
              ],
            ),
          ),
          const Divider(),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: MediaQuery.sizeOf(context).width < 700 ? 170 : 250,
                  child: ColoredBox(color: Ui.surfaceAlt, child: _topics()),
                ),
                const VerticalDivider(width: 1),
                Expanded(
                  child: Scrollbar(
                    controller: _scroll,
                    child: SingleChildScrollView(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(24, 18, 24, 28),
                      child: _text(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
