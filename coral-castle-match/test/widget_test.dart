import 'package:coral_castle_match/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('splash opens, then home with Play (launch smoke)',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: GamePage()));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Coral Castle Match'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.textContaining('PLAY'), findsWidgets);
    expect(find.text('More Games'), findsOneWidget);
    expect(find.text('Music'), findsOneWidget);
    expect(find.text('Sound'), findsOneWidget);
  });
}
