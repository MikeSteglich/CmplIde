import 'package:flutter_test/flutter_test.dart';

import 'package:cmpl_ide/main.dart';

void main() {
  testWidgets('CmplIde starts up and shows the toolbar', (tester) async {
    await tester.pumpWidget(const CmplIdeApp());
    await tester.pump();

    expect(find.byTooltip('Solve'), findsOneWidget);
    expect(find.byTooltip('Cancel'), findsOneWidget);
  });
}
