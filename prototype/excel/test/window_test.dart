import 'package:cmpl_excel_prototype/main.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> openExample(WidgetTester tester, Future<(String, String)> Function(String, String) solve) async {
  tester.view.physicalSize = const Size(1200, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(PrototypeApp(solve: solve));
  await tester.runAsync(() async {
    await tester.tap(find.text('Beispiel laden'));
    await Future<void>.delayed(const Duration(seconds: 1));
  });
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('edit a cell, solve with the value in the window', (tester) async {
    String? sent;
    await openExample(tester, (model, data) async {
      sent = data;
      throw Exception('Test: kein Solver');
    });
    await tester.tap(find.text('8').last);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus, isTrue);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.selection, const TextSelection(baseOffset: 0, extentOffset: 1));
    await tester.enterText(find.byType(TextField), '20');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Transport!B4 geändert, Formeln neu berechnet.'), findsOneWidget);
    await tester.tap(find.text('Lösen'));
    await tester.pumpAndSettle();
    expect(sent, contains('%c[S,D] <\n20 6 10 9\n'));
    expect(find.text('Test: kein Solver'), findsOneWidget);
  });

  testWidgets('delete cells, take references over with the mouse', (tester) async {
    await openExample(tester, (_, _) async => ('', ''));
    // row heights 24, first column 52; positions relative to the texts of the example
    Offset cell(String text) => tester.getCenter(find.text(text).last);
    TextField field() => tester.widget<TextField>(find.byType(TextField));
    Future<void> drag(Offset a, Offset b) async {
      final g = await tester.startGesture(a, kind: PointerDeviceKind.mouse);
      await tester.pump();
      await g.moveTo(Offset.lerp(a, b, 0.5)!);
      await tester.pump();
      await g.moveTo(b);
      await tester.pump();
      await g.up();
      await g.removePointer();
      await tester.pumpAndSettle();
    }

    final b4 = cell('8'), c5 = cell('12'), a18 = cell('Rang der Lager') + const Offset(0, 24);
    await tester.tapAt(a18);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '=sum(');
    await tester.pump();
    await drag(b4, c5);
    expect(field().controller!.text, '=sum(B4:C5');
    await tester.tapAt(b4); // another click replaces the reference
    await tester.pumpAndSettle();
    expect(field().controller!.text, '=sum(B4');
    await drag(b4, c5);
    await tester.enterText(find.byType(TextField), '=sum(B4:C5)*');
    await tester.tapAt(c5);
    await tester.pumpAndSettle();
    expect(field().controller!.text, '=sum(B4:C5)*C5');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('420'), findsOneWidget); // (8+6+9+12)*12
    await tester.tapAt(a18);
    await tester.pumpAndSettle();
    expect(field().controller!.text, '=SUM(B4:C5)*C5');

    await drag(b4, c5);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect(find.text('4 Zellen gelöscht, Formeln neu berechnet.'), findsOneWidget);
    expect(find.text('420'), findsNothing);
    await tester.tapAt(a18);
    await tester.pump(const Duration(seconds: 1));
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pumpAndSettle();
    expect(field().controller!.text, '');
  });

  testWidgets('German window: input, display, switch to English', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('de');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await openExample(tester, (_, _) async => ('', ''));
    TextField field() => tester.widget<TextField>(find.byType(TextField));
    final b4 = tester.getCenter(find.text('8').last), a18 = tester.getCenter(find.text('Rang der Lager')) + const Offset(0, 24);
    expect(find.text('0,00'), findsOneWidget);
    await tester.tapAt(a18);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '=summe(1,5;');
    await tester.tapAt(b4);
    await tester.pumpAndSettle();
    expect(field().controller!.text, '=summe(1,5;B4');
    await tester.enterText(find.byType(TextField), '=summe(1,5;B4)');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('9,5'), findsOneWidget);
    await tester.tapAt(a18);
    await tester.pumpAndSettle();
    expect(field().controller!.text, '=SUMME(1,5;B4)');
    await tester.tap(find.text('Formeln: Deutsch'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Formeln: Englisch').last);
    await tester.pumpAndSettle();
    expect(field().controller!.text, '=SUM(1.5,B4)');
    expect(find.text('9.5'), findsOneWidget);
  });
}
