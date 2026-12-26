import 'package:cmpl_excel_prototype/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('edit a cell, solve with the value in the window', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    String? sent;
    await tester.pumpWidget(PrototypeApp(solve: (model, data) async {
      sent = data;
      throw Exception('Test: kein Solver');
    }));
    await tester.runAsync(() async {
      await tester.tap(find.text('Beispiel laden'));
      await Future<void>.delayed(const Duration(seconds: 1));
    });
    await tester.pumpAndSettle();
    await tester.tap(find.text('8').last);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus, isTrue);
    await tester.enterText(find.byType(TextField), '20');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Transport!B4 geändert, Formeln neu berechnet.'), findsOneWidget);
    await tester.tap(find.text('Lösen'));
    await tester.pumpAndSettle();
    expect(sent, contains('%c[S,D] <\n20 6 10 9\n'));
    expect(find.text('Test: kein Solver'), findsOneWidget);
  });
}
