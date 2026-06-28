import 'package:flutter_test/flutter_test.dart';
import 'package:sage/main.dart';

void main() {
  testWidgets('App shell renders without crashing', (WidgetTester tester) async {
    await tester.pumpWidget(const SageApp());
    await tester.pumpAndSettle();

    // Bottom nav should be visible with all four tabs
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Accounts'), findsOneWidget);
    expect(find.text('Transactions'), findsOneWidget);
    expect(find.text('Insights'), findsOneWidget);
  });
}
