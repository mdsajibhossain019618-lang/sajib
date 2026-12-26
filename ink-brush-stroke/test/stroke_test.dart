import 'package:flutter_test/flutter_test.dart';
import 'package:ink_brush_stroke/stroke.dart';

void main() {
  test('levels 1-200 are solvable by their solution path', () {
    for (var level = 1; level <= 200; level++) {
      final data = generateLevel(level);
      expect(data.cellCount, greaterThanOrEqualTo(8), reason: 'level $level');
      expect(data.paper.length, data.solution.length);
      final game = StrokeGame(data);
      for (final cell in data.solution.skip(1)) {
        expect(game.paint(cell), isTrue,
            reason: 'level $level cell $cell');
      }
      expect(game.isComplete, isTrue, reason: 'level $level');
      expect(game.stars, 3);
    }
  });

  test('paint rules: adjacency, paper only, no repaint', () {
    final data = generateLevel(5);
    final game = StrokeGame(data);
    // Far away cell cannot be painted.
    expect(game.paint(const Cell(99, 99)), isFalse);
    // Start cell cannot be repainted.
    expect(game.paint(data.start), isFalse);
    // Second solution cell is adjacent and paintable.
    expect(game.paint(data.solution[1]), isTrue);
    expect(game.painted, 2);
  });

  test('undo and restart', () {
    final data = generateLevel(3);
    final game = StrokeGame(data);
    game.paint(data.solution[1]);
    game.paint(data.solution[2]);
    expect(game.undo(), isTrue);
    expect(game.painted, 2);
    game.restart();
    expect(game.painted, 1);
    expect(game.head, data.start);
    expect(game.canUndo, isFalse);
  });

  test('hint follows solution and is a legal move', () {
    final data = generateLevel(10);
    final game = StrokeGame(data);
    expect(game.hint(), data.solution[1]);
    game.paint(data.solution[1]);
    final hint = game.hint();
    expect(hint, data.solution[2]);
    expect(game.canPaint(hint!), isTrue);
  });

  test('stuck detection', () {
    // Hand-made level: paper is an L; going right first strands top.
    final data = StrokeLevel(
      level: 1,
      cols: 2,
      rows: 2,
      paper: {const Cell(0, 1), const Cell(1, 1), const Cell(1, 0)},
      solution: [const Cell(0, 1), const Cell(1, 1), const Cell(1, 0)],
    );
    final game = StrokeGame(data);
    game.paint(const Cell(1, 1));
    expect(game.isStuck, isFalse);
    game.paint(const Cell(1, 0));
    expect(game.isComplete, isTrue);
  });

  test('difficulty grows then caps', () {
    expect(levelSpec(1).cells, lessThan(levelSpec(20).cells));
    expect(levelSpec(100).cols, lessThanOrEqualTo(6));
    expect(levelSpec(100).rows, lessThanOrEqualTo(7));
  });
}
