import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cmpl_ide/widgets/cmpl_highlighting_controller.dart';

// Standalone copy of _MainWindowState._buildEditorPane() (main_window.dart)
// so it can be pumped without the plugin-heavy MainWindow shell (window
// manager / platform menu bar, which don't work under `flutter test`).
// Keep this in sync with the production widget when that method changes.
class _EditorPaneHarness extends StatefulWidget {
  const _EditorPaneHarness();

  @override
  State<_EditorPaneHarness> createState() => _EditorPaneHarnessState();
}

class _EditorPaneHarnessState extends State<_EditorPaneHarness> {
  final CmplEditingController editorController = CmplEditingController();
  final FocusNode editorFocusNode = FocusNode();
  final UndoHistoryController editorUndoController = UndoHistoryController();
  final ScrollController editorHorizontalScrollController =
      ScrollController();
  final double fontSize = 13;

  @override
  void initState() {
    super.initState();
    // Mirrors _MainWindowState.initState() wiring _onEditorChanged: without
    // this, editing the controller never rebuilds the LayoutBuilder that
    // recomputes the no-wrap width.
    editorController.addListener(() => setState(() {}));
  }

  String get _editorFontFamily => Platform.isMacOS ? 'Menlo' : 'monospace';

  TextStyle get _editorTextStyle => TextStyle(
        fontFamily: _editorFontFamily,
        fontSize: fontSize,
        height: 1.0,
        letterSpacing: 0,
      );

  double _maxLineWidth(String text, TextStyle style, TextScaler textScaler) {
    if (text.isEmpty) return 0;
    var longest = '';
    for (final line in text.split('\n')) {
      if (line.length > longest.length) longest = line;
    }
    return (TextPainter(
      text: TextSpan(text: longest, style: style),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout())
        .width;
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final contentWidth = _maxLineWidth(editorController.text,
                      _editorTextStyle, MediaQuery.textScalerOf(context)) +
                  48;
              final width = contentWidth > constraints.maxWidth
                  ? contentWidth
                  : constraints.maxWidth;
              return Scrollbar(
                controller: editorHorizontalScrollController,
                thumbVisibility: true,
                child: SingleChildScrollView(
                  controller: editorHorizontalScrollController,
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: width,
                    height: constraints.maxHeight,
                    child: TextField(
                      controller: editorController,
                      focusNode: editorFocusNode,
                      undoController: editorUndoController,
                      maxLines: null,
                      expands: true,
                      textAlignVertical: TextAlignVertical.top,
                      style: _editorTextStyle,
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.all(8),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Finds the widest rendered line in [span] when laid out at [maxWidth] and
/// returns how many hard/soft line breaks resulted - more than the number of
/// '\n' characters in the source means something wrapped.
int _renderedLineCount(InlineSpan span, double maxWidth) {
  final painter = TextPainter(text: span, textDirection: TextDirection.ltr)
    ..layout(maxWidth: maxWidth);
  return painter.computeLineMetrics().length;
}

void main() {
  testWidgets(
      'a long first line does not wrap inside a narrow viewport, '
      'and scrolls horizontally instead', (tester) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: SizedBox(height: 700, child: _EditorPaneHarness()),
      ),
    ));
    await tester.pumpAndSettle();

    // Deliberately keyword-heavy and much wider than the 900-wide viewport,
    // mirroring a typical .cmpl file's first line (e.g. a long %data
    // declaration).
    const longLine =
        '%data : plants set, centers set, edges set[2], c[edges] , s[plants] , d[centers] extra_long_tail_to_make_this_line_clearly_the_widest_one_in_the_document_1234567890';
    const sourceText = '$longLine\nvar:\nobj:\ncon:\n';
    await tester.enterText(find.byType(TextField), sourceText);
    await tester.pumpAndSettle();

    RenderEditable? renderEditable;
    void visit(Element el) {
      final ro = el.renderObject;
      if (ro is RenderEditable) renderEditable = ro;
      el.visitChildren(visit);
    }

    tester.element(find.byType(TextField)).visitChildren(visit);
    final re = renderEditable!;

    final sourceLineCount = '\n'.allMatches(sourceText).length + 1;
    final renderedLineCount = _renderedLineCount(re.text!, re.size.width);

    expect(renderedLineCount, equals(sourceLineCount),
        reason:
            '$sourceLineCount source lines were entered; a higher rendered '
            'line count at the applied width ($renderedLineCount) means the '
            'long first line wrapped instead of scrolling horizontally');

    // The pane should be horizontally scrollable to reach the long line.
    final scrollView = tester.widget<SingleChildScrollView>(
        find.byType(SingleChildScrollView));
    expect(scrollView.scrollDirection, Axis.horizontal);
    expect(re.size.width, greaterThan(900));
  });
}
