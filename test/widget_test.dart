import 'package:flutter_test/flutter_test.dart';
import 'package:waffleish/app/waffleish_app.dart';

void main() {
  testWidgets('renders the Waffleish editor', (tester) async {
    await tester.pumpWidget(const WaffleishApp());
    await tester.pumpAndSettle();

    expect(find.text('waffleish'), findsOneWidget);
    expect(find.text('Start writing…'), findsOneWidget);
  });
}
