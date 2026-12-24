// Smoke test: home screen shows the game title and PLAY button.
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_pop/main.dart';

void main() {
  testWidgets('home screen loads', (tester) async {
    await tester.pumpWidget(const PrismPopApp());
    await tester.pump();
    // Splash screen first (professional animated intro).
    expect(find.text('PRISM POP!'), findsOneWidget);
    expect(find.text('Loading...'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 2600));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('PLAY'), findsOneWidget);
  });
}

// Instant drag: touching a tray piece and moving up must start the
// drag immediately (no long-press) and never throw.
