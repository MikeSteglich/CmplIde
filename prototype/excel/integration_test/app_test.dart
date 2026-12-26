// Runs the real desktop app: flutter test integration_test -d macos --dart-define=CMPL_HOME=...
import 'package:cmpl_excel_prototype/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('load the example and solve it with cmpl', (tester) async {
    await tester.pumpWidget(const PrototypeApp());
    await tester.tap(find.text('Beispiel laden'));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
    await tester.tap(find.text('Lösen'));
    for (var i = 0; i < 50 && find.textContaining('Zielwert').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.textContaining('OPTIMAL, Zielwert 1020'), findsOneWidget);
  });
}
