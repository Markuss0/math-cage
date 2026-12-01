import 'dart:convert';

import 'package:test/test.dart';
import 'package:kenken/game/puzzle.dart';

Puzzle rowSumPuzzle() => Puzzle(
  size: 3,
  solution: [1, 2, 3, 2, 3, 1, 3, 1, 2],
  cages: [
    for (var row = 0; row < 3; row++)
      Cage(
        cells: [row * 3, row * 3 + 1, row * 3 + 2],
        target: 6,
        operation: '+',
      ),
  ],
);

void main() {
  group('cage arithmetic', () {
    test(
      'supports every operation, including unordered subtraction/division',
      () {
        expect(
          Cage(cells: [0], target: 4, operation: '').isSatisfied([4]),
          isTrue,
        );
        expect(
          Cage(
            cells: [0, 1, 2],
            target: 9,
            operation: '+',
          ).isSatisfied([2, 3, 4]),
          isTrue,
        );
        expect(
          Cage(
            cells: [0, 1, 2],
            target: 24,
            operation: 'x',
          ).isSatisfied([2, 3, 4]),
          isTrue,
        );
        expect(
          Cage(cells: [0, 1], target: 3, operation: '-').isSatisfied([2, 5]),
          isTrue,
        );
        expect(
          Cage(cells: [0, 1], target: 3, operation: '-').isSatisfied([5, 2]),
          isTrue,
        );
        expect(
          Cage(cells: [0, 1], target: 3, operation: '/').isSatisfied([2, 6]),
          isTrue,
        );
        expect(
          Cage(cells: [0, 1], target: 3, operation: '/').isSatisfied([6, 2]),
          isTrue,
        );
        expect(
          Cage(cells: [0, 1], target: 2, operation: '/').isSatisfied([5, 2]),
          isFalse,
        );
        expect(
          Cage(cells: [0, 1], target: 3, operation: '+').isSatisfied([0, 3]),
          isFalse,
        );
      },
    );

    test('rejects malformed cages and renders arithmetic symbols', () {
      expect(
        () => Cage(cells: [0, 0], target: 2, operation: '+'),
        throwsArgumentError,
      );
      expect(
        () => Cage(cells: [0], target: 2, operation: '+'),
        throwsArgumentError,
      );
      expect(
        () => Cage(cells: [0, 1, 2], target: 2, operation: '/'),
        throwsArgumentError,
      );
      expect(Cage(cells: [0, 1], target: 6, operation: 'x').label, '6×');
      expect(Cage(cells: [0, 1], target: 2, operation: '/').label, '2÷');
    });
  });

  group('validation and solver', () {
    test('accepts any valid Latin-square solution, not only the witness', () {
      final puzzle = rowSumPuzzle();
      expect(puzzle.isSolved([3, 2, 1, 1, 3, 2, 2, 1, 3]), isTrue);
      expect(puzzle.isSolved(List<int>.filled(9, 0)), isFalse);
      expect(puzzle.isSolved([1, 2, 3, 2, 3, 1, 1, 2, 3]), isFalse);
    });

    test('reports both cells of row and column duplicates', () {
      final errors = rowSumPuzzle().conflictingCells([
        1,
        1,
        0,
        1,
        0,
        0,
        0,
        0,
        0,
      ]);
      expect(errors, containsAll([0, 1, 3]));
      expect(errors, isNot(contains(8)));
    });

    test('knows all twelve order-three Latin squares', () {
      final search = solvePuzzle(rowSumPuzzle(), maxSolutions: 20);
      expect(search.limitReached, isFalse);
      expect(search.solutions.length, 12);
      expect(search.isUnique, isFalse);
    });

    test('never treats an unfinished search as a uniqueness proof', () {
      final search = solvePuzzle(rowSumPuzzle(), maxNodes: 1);
      expect(search.limitReached, isTrue);
      expect(search.isUnique, isFalse);
    });

    test('round-trips JSON and rejects corrupt coverage', () {
      final puzzle = rowSumPuzzle();
      final decoded =
          jsonDecode(jsonEncode(puzzle.toJson())) as Map<String, dynamic>;
      final restored = Puzzle.fromJson(decoded);
      expect(restored.toJson(), puzzle.toJson());
      decoded['cages'] = [decoded['cages'][0]];
      expect(() => Puzzle.fromJson(decoded), throwsArgumentError);
    });
  });

  group('generator', () {
    for (var size = 3; size <= 9; size++) {
      for (final seed in [11, 73]) {
        test(
          '$size×$size seed $seed is valid, connected, and proven unique',
          () {
            final puzzle = generatePuzzle(size, seed: seed);
            expect(puzzle.isSolved(puzzle.solution), isTrue);
            expect(
              puzzle.cages.expand((cage) => cage.cells).toSet().length,
              size * size,
            );
            expect(
              puzzle.cages.expand((cage) => cage.cells).length,
              size * size,
            );
            final search = solvePuzzle(puzzle);
            expect(search.limitReached, isFalse);
            expect(search.solutions.length, 1);
            expect(search.solutions.single, puzzle.solution);
            for (final cage in puzzle.cages) {
              final reached = {cage.cells.first};
              var previousCount = 0;
              while (previousCount != reached.length) {
                previousCount = reached.length;
                for (final cell in cage.cells) {
                  if (reached.any(
                    (other) =>
                        (cell ~/ size == other ~/ size &&
                            (cell - other).abs() == 1) ||
                        (cell - other).abs() == size,
                  )) {
                    reached.add(cell);
                  }
                }
              }
              expect(reached, cage.cells.toSet());
            }
          },
        );
      }
    }

    test('seed is reproducible and unsupported sizes fail early', () {
      expect(
        generatePuzzle(5, seed: 18).toJson(),
        generatePuzzle(5, seed: 18).toJson(),
      );
      expect(() => generatePuzzle(2), throwsRangeError);
      expect(() => generatePuzzle(10), throwsRangeError);
    });
  });
}
