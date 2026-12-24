// Smoke test: home screen shows the game title and PLAY button.
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_pop/main.dart';

void main() {
  testWidgets('home screen loads', (tester) async {
    await tester.pumpWidget(const PrismPopApp());
    await tester.pump();
    expect(find.text('PRISM POP!'), findsOneWidget);
    expect(find.text('PLAY'), findsOneWidget);
  });
}
