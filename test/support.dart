import 'package:kenken/app_controller.dart';
import 'package:kenken/game/puzzle.dart';

class MemoryGameStorage implements GameStorage {
  String? value;
  bool failWrites = false;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String value) async {
    if (failWrites) throw StateError('Storage unavailable');
    this.value = value;
  }
}

Puzzle fixturePuzzle(int size) {
  final solution = List.generate(
    size * size,
    (i) => (i ~/ size + i % size) % size + 1,
  );
  return Puzzle(
    size: size,
    solution: solution,
    cages: [
      for (var i = 0; i < size * size; i++)
        Cage(cells: [i], target: solution[i], operation: ''),
    ],
  );
}

AppController testController(MemoryGameStorage storage) => AppController(
  storage: storage,
  puzzleFactory: (size) async => fixturePuzzle(size),
  startTimer: false,
);
