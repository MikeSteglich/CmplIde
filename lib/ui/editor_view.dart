/// Text editor for models and data files.
library;

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:re_editor/re_editor.dart';
import 'package:re_highlight/re_highlight.dart';

import '../app_state.dart';
import '../document.dart';
import '../model/cmpl_data.dart';
import '../model/cmpl_model.dart';
import '../model/cmpl_result.dart';
import '../model/cmpl_syntax.dart';
import 'theme.dart';

final _numberMode = Mode(
  scope: 'number',
  begin: r'\b\d+(\.\d+)?([eE][+-]?\d+)?',
  relevance: 0,
);

final cdatLanguage = _dataLanguage('CmplData');
final xdatLanguage = _dataLanguage('XlsData', [
  Mode(scope: 'directive', begin: r'^\s*(@\w+|(source|input|output)\s*$)'),
  Mode(scope: 'directive', begin: r'^[ \t]*%?(file|sheet)\b(?=[^<\n]*<)'),
  ..._heads(r'^[ \t]*%?[A-Za-z_$][\w.]*'),
]);

/// names of sets and parameters
List<Mode> _heads(String name) => [
  Mode(scope: 'set', begin: '$name(?=[^<"\\n]*\\bset\\b[^<\\n]*<)'),
  Mode(scope: 'parameter', begin: '$name(?=[^<\\n]*<)'),
];

Mode _dataLanguage(String name, [List<Mode> more = const []]) => Mode(
  name: name,
  contains: [
    ...more,
    Mode(scope: 'comment', begin: r'^\s*#', end: r'$'),
    ..._heads(r'^[ \t]*%[^\s\[<]+'),
    Mode(scope: 'parameter', begin: r'^[ \t]*%[^\s\[<]+'),
    Mode(scope: 'set', begin: '$plainHead(?=[^<"\\n]*\\bset\\b)'),
    Mode(scope: 'parameter', begin: plainHead),
    Mode(scope: 'keyword', begin: r'\bset\b(?=[^<>\n]*<)'),
    Mode(scope: 'keyword', begin: r'\bindices\b(?=[^<>\n]*<)'),
    // the sets in %c[S, D] <
    Mode(
      scope: 'set',
      begin: r'\b[A-Za-z_$][\w.]*(?=[^\[\]<>"\n]*\][^<>"\n]*<)',
    ),
    Mode(scope: 'text', begin: '"', end: '"'),
    Mode(scope: 'text', begin: "'", end: "'"),
    _numberMode,
  ],
);

/// Colours of the words, the same in models, CmplData and XlsData; the names are those of [Meaning].
/// Only words of the language are bold and only functions italic. Names of constraints and loop indices have the colour
/// of the text: too many marks disturb.
Map<String, TextStyle> _theme() {
  TextStyle c(int light, int dark) =>
      TextStyle(color: Color(Ui.dark ? dark : light));
  return {
    'comment': c(0xFF6B7785, 0xFF8B95A3),
    for (final s in ['directive', 'keyword'])
      s: c(0xFF174BA6, 0xFF8AB4F8).copyWith(fontWeight: FontWeight.bold),
    'function': c(0xFF00728F, 0xFF56C7E0).copyWith(fontStyle: FontStyle.italic),
    for (final s in ['value', 'number']) s: c(0xFF9A5B13, 0xFFD9A866),
    'text': c(0xFF1F7A45, 0xFF7FCB9B),
    for (final s in ['parameter', 'set']) s: c(0xFF65548C, 0xFFBBAEDB),
    'variable': c(0xFF9C3B2E, 0xFFE6A396),
  };
}

const _fontSize = 13.0;

class EditorView extends StatelessWidget {
  final AppState state;
  final Document document;
  const EditorView({super.key, required this.state, required this.document});

  @override
  Widget build(BuildContext context) {
    final d = document;
    final messages = state.messagesFor(d);
    final theme = _theme();
    if (d.colours case final c?) {
      c.styles = theme;
      c.names = {
        for (final n in state.namesFrom(d.name).values) n.name: n.meaning,
      };
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: CodeAutocomplete(
            promptsBuilder: _Prompts(state, d),
            viewBuilder: (context, notifier, onSelected) =>
                _PromptList(notifier: notifier, onSelected: onSelected),
            child: CodeEditor(
              key: ObjectKey(d),
              controller: d.editor,
              scrollController: d.scroll,
              findController: d.find,
              wordWrap: false,
              // the editor would take the keys and do nothing, they belong to the menu
              shortcutOverrideActions: {CodeShortcutSaveIntent: _LeaveToMenu()},
              autofocus: true,
              commentFormatter: d.kind == FileKind.data
                  ? DefaultCodeCommentFormatter(singleLinePrefix: '#')
                  : DefaultCodeCommentFormatter(
                      singleLinePrefix: '#',
                      multiLinePrefix: '/*',
                      multiLineSuffix: '*/',
                    ),
              style: CodeEditorStyle(
                fontSize: _fontSize,
                fontFamily: Ui.monospace,
                fontHeight: 1.45,
                textColor: Ui.text,
                backgroundColor: Ui.surface,
                cursorColor: Ui.accent,
                cursorLineColor: Ui.surfaceAlt,
                selectionColor: Ui.selection,
                codeTheme: CodeHighlightTheme(
                  languages: {
                    d.kind.name: CodeHighlightThemeMode(
                      mode: switch (d.kind) {
                        FileKind.data => cdatLanguage,
                        FileKind.xls => xdatLanguage,
                        _ => d.colours!.mode,
                      },
                    ),
                  },
                  theme: theme,
                ),
              ),
              indicatorBuilder: (context, editor, chunks, notifier) =>
                  _Lines(editor, notifier, messages, _fontSize),
              findBuilder: (context, controller, readOnly) =>
                  FindPanel(controller: controller, state: state),
              toolbarController: _ContextMenu(state),
            ),
          ),
        ),
        for (final m in messages.take(3)) _message(m),
      ],
    );
  }

  Widget _message(CmplMessage m) => InkWell(
    onTap: () => document.goTo(m.line, m.column),
    child: Container(
      color: m.isError ? Ui.errorLight : Ui.warningLight,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Text(
        '${state.strings('line', {'n': m.line})}: ${m.description}',
        style: TextStyle(color: m.isError ? Ui.error : Ui.warning),
      ),
    ),
  );
}

/// line numbers, those with a message are marked
class _Lines extends StatelessWidget {
  final CodeLineEditingController editor;
  final CodeIndicatorValueNotifier notifier;
  final List<CmplMessage> messages;
  final double fontSize;
  const _Lines(this.editor, this.notifier, this.messages, this.fontSize);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: editor,
    builder: (context, _) => Container(
      width: fontSize * 0.62 * max(3, '${editor.lineCount}'.length) + 22,
      color: Ui.surfaceAlt,
      child: ClipRect(
        child: CustomPaint(size: Size.infinite, painter: _LinesPainter(this)),
      ),
    ),
  );
}

/// paints only: the lines in sight change while the editor is laid out
class _LinesPainter extends CustomPainter {
  final _Lines lines;
  _LinesPainter(this.lines)
    : super(repaint: Listenable.merge([lines.editor, lines.notifier]));

  @override
  void paint(Canvas canvas, Size size) {
    final current = lines.editor.selection.extentIndex;
    for (final p
        in lines.notifier.value?.paragraphs ??
            const <CodeLineRenderParagraph>[]) {
      final n = lines.editor.index2lineIndex(p.index) + 1;
      final m = lines.messages.where((m) => m.line == n).firstOrNull;
      if (m != null) {
        final color = m.isError ? Ui.error : Ui.warning;
        canvas.drawRect(
          Rect.fromLTWH(0, p.offset.dy, size.width, p.height),
          Paint()..color = color,
        );
      }
      final text = TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: '$n',
          style: TextStyle(
            fontFamily: Ui.monospace,
            fontSize: lines.fontSize - 1,
            color: m != null
                ? Ui.surface
                : p.index == current
                ? Ui.text
                : Ui.faint,
          ),
        ),
      )..layout();
      text.paint(
        canvas,
        Offset(
          size.width - 9 - text.width,
          p.offset.dy + (p.preferredLineHeight - text.height) / 2,
        ),
      );
      text.dispose();
    }
  }

  @override
  bool shouldRepaint(_LinesPainter old) => true;
}

//*********** suggestions ************

class _Prompts implements CodeAutocompletePromptsBuilder {
  final AppState state;
  final Document document;
  _Prompts(this.state, this.document);

  @override
  CodeAutocompleteEditingValue? build(
    BuildContext context,
    CodeLine codeLine,
    CodeLineSelection selection,
  ) {
    if (document.kind != FileKind.model) return null;
    final before = codeLine.text.substring(0, selection.extentOffset);
    final input = RegExp(r'[A-Za-z_]\w*$').firstMatch(before)?[0];
    if (input == null || input.length < 2) return null;
    if (withoutComments('${before}x').length != before.length + 1 ||
        withoutComments('${before}x').endsWith(' ')) {
      return null; // in a comment
    }
    if ('"'.allMatches(before).length.isOdd) return null;
    final names =
        {
          ...state.namesFrom(document.name),
          for (final n in namesOfModel(document.text)) n.name: n,
        }.values.toList()..sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
    final lower = input.toLowerCase();
    bool fits(String n) => n != input && n.toLowerCase().startsWith(lower);
    final prompts = <CodePrompt>[
      for (final n in names)
        if (fits(n.name)) _Name(n.name, _origin(n), input),
      for (final k in cmplWords)
        if (k.startsWith(input) && k != input && !names.any((n) => n.name == k))
          CodeKeywordPrompt(word: k),
    ];
    return prompts.isEmpty
        ? null
        : CodeAutocompleteEditingValue(
            input: input,
            prompts: prompts.take(40).toList(),
            index: 0,
          );
  }

  String _origin(CmplName n) =>
      '${state.strings('name.${n.kind}')}${n.origin.isEmpty ? '' : ' · ${n.origin}'}';
}

class _Name extends CodeFieldPrompt {
  _Name(String word, String type, String input) : super(word: word, type: type);

  @override
  bool match(String input) =>
      word != input && word.toLowerCase().startsWith(input.toLowerCase());
}

class _PromptList extends StatelessWidget implements PreferredSizeWidget {
  static const _height = 26.0;
  final ValueNotifier<CodeAutocompleteEditingValue> notifier;
  final ValueChanged<CodeAutocompleteResult> onSelected;
  const _PromptList({required this.notifier, required this.onSelected});

  @override
  Size get preferredSize =>
      Size(340, min(_height * notifier.value.prompts.length, 8 * _height) + 2);

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: notifier,
    builder: (context, v, _) => Material(
      elevation: 4,
      color: Ui.surface,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: Ui.border),
        borderRadius: BorderRadius.circular(Ui.radius),
      ),
      clipBehavior: Clip.antiAlias,
      child: SizedBox.fromSize(
        size: preferredSize,
        child: ListView.builder(
          key: ValueKey(v.index), // the chosen one is always in sight
          controller: ScrollController(
            initialScrollOffset: max(0, v.index - 7) * _height,
          ),
          itemCount: v.prompts.length,
          itemBuilder: (context, i) {
            final p = v.prompts[i];
            return InkWell(
              onTap: () => onSelected(v.copyWith(index: i).autocomplete),
              child: Container(
                height: _height,
                color: i == v.index ? Ui.accentLight : null,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        p.word,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: Ui.monospace,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                    if (p is CodeFieldPrompt)
                      Flexible(
                        child: Text(
                          p.type,
                          overflow: TextOverflow.ellipsis,
                          style: Ui.small,
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}

//*********** find and replace ************

class FindPanel extends StatelessWidget implements PreferredSizeWidget {
  final CodeFindController controller;
  final AppState state;
  const FindPanel({super.key, required this.controller, required this.state});

  @override
  Size get preferredSize {
    final v = controller.value;
    return Size(double.infinity, v == null ? 0 : (v.replaceMode ? 84 : 44));
  }

  @override
  Widget build(BuildContext context) {
    final v = controller.value;
    if (v == null) return const SizedBox.shrink();
    final s = state.strings;
    final r = v.result;
    Widget button(
      IconData icon,
      String key,
      VoidCallback? f, {
      bool on = false,
    }) => IconButton(
      icon: Icon(icon, size: 17),
      tooltip: s(key),
      isSelected: on,
      style: on ? IconButton.styleFrom(backgroundColor: Ui.accentLight) : null,
      constraints: const BoxConstraints.tightFor(width: 30, height: 30),
      padding: EdgeInsets.zero,
      onPressed: f,
    );
    Widget field(
      TextEditingController c,
      FocusNode f,
      String key,
      VoidCallback submit,
    ) => SizedBox(
      width: 260,
      child: TextField(
        controller: c,
        focusNode: f,
        decoration: InputDecoration(hintText: s(key)),
        onSubmitted: (_) {
          submit();
          f.requestFocus();
        },
      ),
    );
    return Container(
      height: preferredSize.height,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Ui.surfaceAlt,
        border: Border(bottom: BorderSide(color: Ui.border)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            Row(
              spacing: 4,
              children: [
                field(
                  controller.findInputController,
                  controller.findInputFocusNode,
                  'find',
                  controller.nextMatch,
                ),
                button(
                  Icons.text_fields,
                  'find.case',
                  controller.toggleCaseSensitive,
                  on: v.option.caseSensitive,
                ),
                button(
                  Icons.emergency_outlined,
                  'find.regex',
                  controller.toggleRegex,
                  on: v.option.regex,
                ),
                SizedBox(
                  width: 70,
                  child: Text(
                    r == null || r.matches.isEmpty
                        ? s('find.none')
                        : '${r.index + 1} / ${r.matches.length}',
                    textAlign: TextAlign.center,
                    style: Ui.small,
                  ),
                ),
                button(
                  Icons.arrow_upward,
                  'find.previous',
                  r == null ? null : controller.previousMatch,
                ),
                button(
                  Icons.arrow_downward,
                  'find.next',
                  r == null ? null : controller.nextMatch,
                ),
                button(Icons.close, 'close', controller.close),
              ],
            ),
            if (v.replaceMode)
              Row(
                spacing: 4,
                children: [
                  field(
                    controller.replaceInputController,
                    controller.replaceInputFocusNode,
                    'replace',
                    controller.replaceMatch,
                  ),
                  TextButton(
                    onPressed: r == null ? null : controller.replaceMatch,
                    child: Text(s('replace')),
                  ),
                  TextButton(
                    onPressed: r == null ? null : controller.replaceAllMatches,
                    child: Text(s('replace.all')),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

//*********** context menu ************

class _ContextMenu implements SelectionToolbarController {
  final AppState state;
  _ContextMenu(this.state);

  @override
  void hide(BuildContext context) {}

  @override
  void show({
    required BuildContext context,
    required CodeLineEditingController controller,
    required TextSelectionToolbarAnchors anchors,
    Rect? renderRect,
    required LayerLink layerLink,
    required ValueNotifier<bool> visibility,
  }) {
    final s = state.strings;
    // the position is one of the window, the menu is laid out in the enlarged area
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final o = overlay.globalToLocal(anchors.primaryAnchor);
    showMenu<VoidCallback>(
      context: context,
      position: RelativeRect.fromSize(
        o & Size.zero,
        MediaQuery.sizeOf(context),
      ),
      items: [
        for (final (key, f) in [
          ('edit.cut', controller.cut),
          ('edit.copy', () => controller.copy()),
          ('edit.paste', controller.paste),
          ('edit.selectAll', controller.selectAll),
        ])
          PopupMenuItem(value: f, height: Ui.menuItem, child: Text(s(key))),
      ],
    ).then((f) => f?.call());
  }
}

class _LeaveToMenu extends Action<CodeShortcutSaveIntent> {
  @override
  bool isEnabled(CodeShortcutSaveIntent intent) => false;
  @override
  void invoke(CodeShortcutSaveIntent intent) {}
}
