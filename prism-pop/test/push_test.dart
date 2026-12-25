// Foreground push toast text: notification payload, data payload
// fallback (dashboard may send either), and defaults.
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_pop/push.dart';

void main() {
  test('pushToastText notification payload', () {
    expect(
        pushToastText(title: 'Level 12 baki!', body: 'Score 3400 beat korun'),
        'Level 12 baki! — Score 3400 beat korun');
  });
  test('pushToastText data payload fallback', () {
    expect(pushToastText(data: {'title': 'Fire asun!', 'body': 'Best 1200'}),
        'Fire asun! — Best 1200');
  });
  test('pushToastText defaults', () {
    expect(pushToastText(), 'Prism Pop!');
    expect(pushToastText(title: 'Hi'), 'Hi');
  });
}
