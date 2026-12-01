import 'dart:math';

/// An immutable, connected arithmetic cage. Cell indices are row-major.
class Cage {
  Cage({
    required List<int> cells,
    required this.target,
    required this.operation,
  }) : cells = List<int>.unmodifiable(cells) {
    if (cells.isEmpty || cells.toSet().length != cells.length) {
      throw ArgumentError('A cage needs distinct cells.');
    }
    if (!const ['', '+', '-', 'x', '/'].contains(operation) || target < 0) {
      throw ArgumentError('Invalid cage operation or target.');
    }
    if ((operation.isEmpty && cells.length != 1) ||
        (operation.isNotEmpty && cells.length == 1) ||
        ((operation == '-' || operation == '/') && cells.length != 2) ||
        (operation != '-' && target == 0)) {
      throw ArgumentError('The operation does not fit the cage.');
    }
  }

  factory Cage.fromJson(Map<String, dynamic> json) => Cage(
    cells: _integerList(json['cells'], 'cage cells'),
    target: _integer(json['target'], 'cage target'),
    operation: json['operation'] is String
        ? json['operation'] as String
        : throw const FormatException('Invalid cage operation.'),
  );

  final List<int> cells;
  final int target;
  final String operation;

  String get label =>
      '$target${switch (operation) {
        'x' => '×',
        '/' => '÷',
        _ => operation,
      }}';

  Map<String, dynamic> toJson() => {
    'cells': cells,
    'target': target,
    'operation': operation,
  };

  bool isSatisfied(List<int> grid) {
    final values = [for (final cell in cells) grid[cell]];
    if (values.any((value) => value <= 0)) return false;
    return switch (operation) {
      '' => values.single == target,
      '+' => values.fold(0, (int sum, int value) => sum + value) == target,
      'x' =>
        values.fold(1, (int product, int value) => product * value) == target,
      '-' => (values[0] - values[1]).abs() == target,
      '/' => max(values[0], values[1]) == min(values[0], values[1]) * target,
      _ => false,
    };
  }
}

/// A complete puzzle with a witness solution, independent of any UI framework.
/// The witness is for generation/validation; any legal solution is accepted.
class Puzzle {
  Puzzle({
    required this.size,
    required List<int> solution,
    required List<Cage> cages,
  }) : solution = List<int>.unmodifiable(solution),
       cages = List<Cage>.unmodifiable(cages) {
    if (size < 3 || size > 9 || solution.length != size * size) {
      throw ArgumentError('Puzzle size must be between 3 and 9.');
    }
    final covered = <int>{};
    for (final cage in cages) {
      for (final cell in cage.cells) {
        if (cell < 0 || cell >= size * size || !covered.add(cell)) {
          throw ArgumentError('Cages must cover each cell exactly once.');
        }
      }
      if (_components(cage.cells.toSet(), size).length != 1) {
        throw ArgumentError('Cage cells must be connected.');
      }
    }
    if (covered.length != size * size || !isSolved(this.solution)) {
      throw ArgumentError('Invalid puzzle solution or cage coverage.');
    }
  }

  factory Puzzle.fromJson(Map<String, dynamic> json) {
    final rawCages = json['cages'];
    if (rawCages is! List) throw const FormatException('Invalid cages.');
    return Puzzle(
      size: _integer(json['size'], 'size'),
      solution: _integerList(json['solution'], 'solution'),
      cages: [
        for (final cage in rawCages) Cage.fromJson(_jsonMap(cage, 'cage')),
      ],
    );
  }

  final int size;
  final List<int> solution;
  final List<Cage> cages;

  Map<String, dynamic> toJson() => {
    'size': size,
    'solution': solution,
    'cages': [for (final cage in cages) cage.toJson()],
  };

  bool isSolved(List<int> grid) =>
      grid.length == size * size &&
      grid.every((value) => value >= 1 && value <= size) &&
      conflictingCells(grid).isEmpty;

  /// Duplicate row/column entries, invalid numbers, and completed wrong cages.
  /// Empty cells are represented by zero and are never themselves errors.
  Set<int> conflictingCells(List<int> grid) {
    if (grid.length != size * size) {
      throw ArgumentError('Grid length does not match puzzle size.');
    }
    final errors = <int>{};
    for (var index = 0; index < grid.length; index++) {
      if (grid[index] < 0 || grid[index] > size) errors.add(index);
    }
    void markDuplicates(Iterable<int> indices) {
      final seen = <int, List<int>>{};
      for (final index in indices) {
        final value = grid[index];
        if (value != 0) (seen[value] ??= []).add(index);
      }
      for (final duplicates in seen.values) {
        if (duplicates.length > 1) errors.addAll(duplicates);
      }
    }

    for (var row = 0; row < size; row++) {
      markDuplicates(List.generate(size, (col) => row * size + col));
    }
    for (var col = 0; col < size; col++) {
      markDuplicates(List.generate(size, (row) => row * size + col));
    }
    for (final cage in cages) {
      if (cage.cells.every((cell) => grid[cell] != 0) &&
          !cage.isSatisfied(grid)) {
        errors.addAll(cage.cells);
      }
    }
    return errors;
  }
}

/// A bounded search result. A timed-out search never claims uniqueness.
class SolutionSearch {
  SolutionSearch({
    required this.solutions,
    required this.limitReached,
    required this.visitedNodes,
  });

  final List<List<int>> solutions;
  final bool limitReached;
  final int visitedNodes;
  bool get isUnique => !limitReached && solutions.length == 1;
}

/// Solve with row/column bit masks, cage arithmetic bounds and MRV branching.
/// This API deliberately exposes whether a proof ran out of its node budget.
SolutionSearch solvePuzzle(
  Puzzle puzzle, {
  int maxSolutions = 2,
  int maxNodes = 200000,
}) {
  if (maxSolutions < 2 || maxNodes < 1) {
    throw ArgumentError(
      'Use at least two solutions and a positive node budget.',
    );
  }
  final size = puzzle.size;
  final grid = List<int>.filled(size * size, 0);
  final rows = List<int>.filled(size, 0);
  final cols = List<int>.filled(size, 0);
  final cageForCell = List<Cage?>.filled(size * size, null);
  final solutions = <List<int>>[];
  var visitedNodes = 0;
  var limitReached = false;
  var initialFilled = 0;
  for (final cage in puzzle.cages) {
    for (final cell in cage.cells) {
      cageForCell[cell] = cage;
    }
    if (cage.cells.length == 1) {
      final cell = cage.cells.single;
      final value = cage.target;
      final bit = 1 << value;
      final row = cell ~/ size;
      final col = cell % size;
      if (((rows[row] | cols[col]) & bit) != 0) {
        return SolutionSearch(
          solutions: [],
          limitReached: false,
          visitedNodes: 0,
        );
      }
      grid[cell] = value;
      rows[row] |= bit;
      cols[col] |= bit;
      initialFilled++;
    }
  }

  bool visit(int filled) {
    visitedNodes++;
    if (visitedNodes > maxNodes) {
      limitReached = true;
      return false;
    }
    if (filled == grid.length) {
      // Validate at the boundary as well, including singleton-only puzzles.
      if (puzzle.isSolved(grid)) solutions.add(List<int>.of(grid));
      return solutions.length < maxSolutions;
    }
    var bestCell = -1;
    var bestBits = 0;
    var bestCount = size + 1;
    for (var cell = 0; cell < grid.length; cell++) {
      if (grid[cell] != 0) continue;
      final used = rows[cell ~/ size] | cols[cell % size];
      var bits = 0;
      var count = 0;
      for (var value = 1; value <= size; value++) {
        final bit = 1 << value;
        if ((used & bit) != 0) continue;
        grid[cell] = value;
        if (_cagePossible(cageForCell[cell]!, grid, size)) {
          bits |= bit;
          count++;
        }
      }
      grid[cell] = 0;
      if (count == 0) return true;
      if (count < bestCount) {
        bestCell = cell;
        bestBits = bits;
        bestCount = count;
        if (count == 1) break;
      }
    }
    final row = bestCell ~/ size;
    final col = bestCell % size;
    for (var value = 1; value <= size; value++) {
      final bit = 1 << value;
      if ((bestBits & bit) == 0) continue;
      grid[bestCell] = value;
      rows[row] |= bit;
      cols[col] |= bit;
      final keepSearching = visit(filled + 1);
      grid[bestCell] = 0;
      rows[row] &= ~bit;
      cols[col] &= ~bit;
      if (!keepSearching) return false;
    }
    return true;
  }

  visit(initialFilled);
  return SolutionSearch(
    solutions: solutions,
    limitReached: limitReached,
    visitedNodes: visitedNodes,
  );
}

/// Generate a fresh, proven-unique puzzle for every supported board size.
/// If the bounded proof fails, split a cage and retry; each retry increases
/// the number of cages, so even the worst case terminates at singleton clues.
Puzzle generatePuzzle(int size, {int? seed}) {
  if (size < 3 || size > 9) throw RangeError.range(size, 3, 9, 'size');
  final random = seed == null ? Random() : Random(seed);
  final solution = _latinSquare(size, random);
  var cages = _randomCages(size, solution, random);
  while (true) {
    final puzzle = Puzzle(size: size, solution: solution, cages: cages);
    final search = solvePuzzle(puzzle, maxNodes: size <= 6 ? 12000 : 3500);
    if (search.isUnique) return puzzle;

    int? differentCell;
    for (final alternative in search.solutions) {
      for (var cell = 0; cell < solution.length; cell++) {
        if (alternative[cell] != solution[cell]) {
          differentCell = cell;
          break;
        }
      }
      if (differentCell != null) break;
    }
    Cage? selectedCage;
    if (differentCell != null) {
      for (final cage in cages) {
        if (cage.cells.contains(differentCell)) {
          selectedCage = cage;
          break;
        }
      }
    }
    selectedCage ??= (List<Cage>.of(
      cages,
    )..sort((a, b) => b.cells.length.compareTo(a.cells.length))).first;
    if (selectedCage.cells.length < 2) {
      throw StateError('Singleton clues did not prove their own solution.');
    }
    final replacement = <Cage>[];
    if (search.limitReached) {
      // A whole-cage split makes progress faster on difficult large boards.
      for (final cell in selectedCage.cells) {
        replacement.add(
          Cage(cells: [cell], target: solution[cell], operation: ''),
        );
      }
    } else {
      final cell =
          differentCell ??
          selectedCage.cells[random.nextInt(selectedCage.cells.length)];
      replacement.add(
        Cage(cells: [cell], target: solution[cell], operation: ''),
      );
      final remainder = selectedCage.cells.toSet()..remove(cell);
      for (final component in _components(remainder, size)) {
        replacement.add(
          _makeCage(
            component,
            solution,
            random,
            preferredOperation: selectedCage.operation,
          ),
        );
      }
    }
    cages = [
      for (final cage in cages)
        if (!identical(cage, selectedCage)) cage,
      ...replacement,
    ];
  }
}

List<int> _latinSquare(int size, Random random) {
  // Every Latin rectangle extends by a perfect matching between columns and
  // unused symbols. Random augmenting paths avoid limiting all boards to
  // permutations of one cyclic Latin square.
  final square = List<int>.filled(size * size, 0);
  final usedInColumn = List<int>.filled(size, 0);
  for (var row = 0; row < size; row++) {
    final symbolAtColumn = List<int>.filled(size, 0);
    final symbols = List.generate(size, (index) => index + 1)..shuffle(random);
    final columnOrder = List.generate(size, (index) => index)..shuffle(random);
    bool place(int symbol, List<bool> visited) {
      for (final col in columnOrder) {
        if (visited[col] || (usedInColumn[col] & (1 << symbol)) != 0) continue;
        visited[col] = true;
        if (symbolAtColumn[col] == 0 || place(symbolAtColumn[col], visited)) {
          symbolAtColumn[col] = symbol;
          return true;
        }
      }
      return false;
    }

    for (final symbol in symbols) {
      if (!place(symbol, List<bool>.filled(size, false))) {
        throw StateError('Unable to extend a Latin rectangle.');
      }
    }
    for (var col = 0; col < size; col++) {
      square[row * size + col] = symbolAtColumn[col];
      usedInColumn[col] |= 1 << symbolAtColumn[col];
    }
  }
  return square;
}

List<Cage> _randomCages(int size, List<int> solution, Random random) {
  final available = {for (var index = 0; index < size * size; index++) index};
  final cages = <Cage>[];
  while (available.isNotEmpty) {
    final first = available.first;
    available.remove(first);
    final cells = [first];
    final roll = random.nextDouble();
    final targetSize = size <= 3
        ? (roll < 0.2 ? 1 : 2)
        : size <= 6
        ? (roll < 0.1 ? 1 : (roll < 0.52 ? 2 : (roll < 0.88 ? 3 : 4)))
        : (roll < 0.08 ? 1 : (roll < 0.42 ? 2 : (roll < 0.83 ? 3 : 4)));
    while (cells.length < targetSize) {
      final candidates = <int>{
        for (final cell in cells)
          for (final neighbor in _neighbors(cell, size))
            if (available.contains(neighbor)) neighbor,
      }.toList();
      if (candidates.isEmpty) break;
      final next = candidates[random.nextInt(candidates.length)];
      cells.add(next);
      available.remove(next);
    }
    cages.add(_makeCage(cells, solution, random));
  }
  return cages;
}

Cage _makeCage(
  List<int> rawCells,
  List<int> solution,
  Random random, {
  String? preferredOperation,
}) {
  final cells = List<int>.of(rawCells)..sort();
  final values = [for (final cell in cells) solution[cell]];
  if (cells.length == 1) {
    return Cage(cells: cells, target: values.single, operation: '');
  }
  if (preferredOperation == '+' || preferredOperation == 'x') {
    return Cage(
      cells: cells,
      target: preferredOperation == '+'
          ? values.fold(0, (int sum, int value) => sum + value)
          : values.fold(1, (int product, int value) => product * value),
      operation: preferredOperation!,
    );
  }
  if (cells.length == 2) {
    final operations = ['+', 'x'];
    if (values[0] != values[1]) operations.add('-');
    if (max(values[0], values[1]) % min(values[0], values[1]) == 0) {
      operations.add('/');
    }
    final operation = operations[random.nextInt(operations.length)];
    return Cage(
      cells: cells,
      target: switch (operation) {
        '+' => values[0] + values[1],
        'x' => values[0] * values[1],
        '-' => (values[0] - values[1]).abs(),
        _ => max(values[0], values[1]) ~/ min(values[0], values[1]),
      },
      operation: operation,
    );
  }
  final multiply = random.nextBool();
  return Cage(
    cells: cells,
    target: multiply
        ? values.fold(1, (int product, int value) => product * value)
        : values.fold(0, (int sum, int value) => sum + value),
    operation: multiply ? 'x' : '+',
  );
}

bool _cagePossible(Cage cage, List<int> grid, int size) {
  var missing = 0;
  var sum = 0;
  var product = 1;
  var firstValue = 0;
  var secondValue = 0;
  for (final cell in cage.cells) {
    final value = grid[cell];
    if (value == 0) {
      missing++;
    } else {
      sum += value;
      product *= value;
      if (firstValue == 0) {
        firstValue = value;
      } else {
        secondValue = value;
      }
    }
  }
  switch (cage.operation) {
    case '':
      return missing == 1 || firstValue == cage.target;
    case '+':
      return sum + missing <= cage.target &&
          sum + missing * size >= cage.target;
    case 'x':
      if (product > cage.target || cage.target % product != 0) return false;
      var largestProduct = product;
      for (var index = 0; index < missing; index++) {
        largestProduct *= size;
      }
      return largestProduct >= cage.target;
    case '-':
      if (missing == 2) return cage.target < size;
      if (missing == 1) {
        return firstValue + cage.target <= size ||
            firstValue - cage.target >= 1;
      }
      return (firstValue - secondValue).abs() == cage.target;
    case '/':
      if (missing == 2) return cage.target <= size;
      if (missing == 1) {
        return firstValue * cage.target <= size ||
            (firstValue % cage.target == 0 && firstValue ~/ cage.target >= 1);
      }
      return max(firstValue, secondValue) ==
          min(firstValue, secondValue) * cage.target;
    default:
      return false;
  }
}

Iterable<int> _neighbors(int index, int size) sync* {
  if (index >= size) yield index - size;
  if (index < size * (size - 1)) yield index + size;
  if (index % size > 0) yield index - 1;
  if (index % size < size - 1) yield index + 1;
}

List<List<int>> _components(Set<int> cells, int size) {
  final remaining = Set<int>.of(cells);
  final result = <List<int>>[];
  while (remaining.isNotEmpty) {
    final queue = [remaining.first];
    remaining.remove(queue.first);
    for (var index = 0; index < queue.length; index++) {
      for (final neighbor in _neighbors(queue[index], size)) {
        if (remaining.remove(neighbor)) queue.add(neighbor);
      }
    }
    result.add(queue..sort());
  }
  return result;
}

int _integer(Object? value, String name) {
  if (value is! int) throw FormatException('Invalid $name.');
  return value;
}

List<int> _integerList(Object? value, String name) {
  if (value is! List || value.any((entry) => entry is! int)) {
    throw FormatException('Invalid $name.');
  }
  return value.cast<int>();
}

Map<String, dynamic> _jsonMap(Object? value, String name) {
  if (value is! Map) throw FormatException('Invalid $name.');
  return Map<String, dynamic>.from(value);
}
