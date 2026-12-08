import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kenken/app_controller.dart';
import 'package:kenken/game/puzzle.dart';

import 'support.dart';

void main() {
  test('progress, notes, time and undo survive an app restart', () async {
    final storage = MemoryGameStorage();
    final controller = testController(storage);
    await controller.initialize();
    await controller.startGame(4);
    controller.selectCell(0);
    controller.input(1);
    controller.selectCell(1);
    controller.toggleNotes();
    controller.input(2);
    controller.game!.elapsedSeconds = 73;
    await controller.flush();
    controller.dispose();

    final restored = testController(storage);
    addTearDown(restored.dispose);
    await restored.initialize();
    expect(restored.savedSizes, [4]);
    await restored.startGame(4);
    expect(restored.game!.grid[0], 1);
    expect(restored.game!.notes[1], {2});
    expect(restored.game!.elapsedSeconds, 73);
    expect(restored.game!.noteMode, isTrue);
    restored.undo();
    expect(restored.game!.notes[1], isEmpty);
    expect(restored.game!.grid[0], 1);
    restored.redo();
    expect(restored.game!.notes[1], {2});
  });

  test(
    'a solved puzzle is counted once even after undo and redo or restart',
    () async {
      final storage = MemoryGameStorage();
      final controller = testController(storage);
      await controller.initialize();
      await controller.startGame(3);
      controller.game!.elapsedSeconds = 92;
      for (var cell = 0; cell < 9; cell++) {
        controller.selectCell(cell);
        controller.input(controller.game!.puzzle.solution[cell]);
      }
      expect(controller.game!.completed, isTrue);
      expect(controller.statistics.total.solved, 1);
      expect(controller.statistics.total.bestSeconds, 92);
      expect(controller.statistics.bySize[3]!.averageSeconds, 92);
      controller.undo();
      expect(controller.game!.completed, isFalse);
      controller.redo();
      expect(controller.statistics.total.solved, 1);
      controller.undo();
      await controller.flush();
      controller.dispose();

      final restored = testController(storage);
      addTearDown(restored.dispose);
      await restored.initialize();
      await restored.startGame(3);
      expect(restored.game!.completed, isFalse);
      restored.redo();
      restored.undo();
      restored.redo();
      expect(restored.statistics.total.solved, 1);
      expect(restored.game!.completed, isTrue);
    },
  );

  for (var size = 3; size <= 9; size++) {
    test('a completed ${size}x$size save starts fresh after restart', () async {
      final storage = MemoryGameStorage();
      final controller = testController(storage);
      await controller.initialize();
      await controller.startGame(size);
      controller.game!.elapsedSeconds = 92;
      for (var cell = 0; cell < size * size; cell++) {
        controller.selectCell(cell);
        controller.input(controller.game!.puzzle.solution[cell]);
      }
      expect(controller.game!.completed, isTrue);
      expect(controller.savedSizes, isEmpty);
      await controller.flush();
      controller.dispose();

      var generated = 0;
      final restored = AppController(
        storage: storage,
        puzzleFactory: (requestedSize) async {
          generated++;
          return fixturePuzzle(requestedSize);
        },
        startTimer: false,
      );
      addTearDown(restored.dispose);
      await restored.initialize();
      expect(restored.savedSizes, isEmpty);
      expect(generated, 0);
      await restored.startGame(size);
      expect(generated, 1);
      expect(restored.game!.grid, everyElement(0));
      expect(restored.game!.notes, everyElement(isEmpty));
      expect(restored.game!.elapsedSeconds, 0);
      expect(restored.game!.completed, isFalse);
      expect(restored.game!.canUndo, isFalse);
      expect(restored.game!.canRedo, isFalse);
      expect(restored.statistics.total.solved, 1);
      expect(restored.statistics.bySize[size]!.totalSeconds, 92);

      restored.game!.elapsedSeconds = 110;
      for (var cell = 0; cell < size * size; cell++) {
        restored.selectCell(cell);
        restored.input(restored.game!.puzzle.solution[cell]);
      }
      expect(restored.game!.completed, isTrue);
      expect(restored.statistics.total.solved, 2);
      expect(restored.statistics.bySize[size]!.totalSeconds, 202);
      expect(restored.statistics.bySize[size]!.bestSeconds, 92);
      await restored.flush();
    });
  }

  test('different board sizes keep independent games', () async {
    final controller = testController(MemoryGameStorage());
    addTearDown(controller.dispose);
    await controller.initialize();
    await controller.startGame(3);
    controller.selectCell(0);
    controller.input(1);
    controller.exitGame();
    await controller.startGame(9);
    controller.selectCell(0);
    controller.input(7);
    controller.exitGame();
    expect(controller.savedSizes, [3, 9]);
    await controller.startGame(3);
    expect(controller.game!.grid[0], 1);
    await controller.startGame(9);
    expect(controller.game!.grid[0], 7);
    await controller.startGame(9, forceNew: true);
    expect(controller.game!.grid.every((value) => value == 0), isTrue);
  });

  test('leaving during generation does not open the late puzzle', () async {
    final pending = Completer<Puzzle>();
    final controller = AppController(
      storage: MemoryGameStorage(),
      puzzleFactory: (_) => pending.future,
      startTimer: false,
    );
    addTearDown(controller.dispose);
    await controller.initialize();
    final started = controller.startGame(3);
    expect(controller.generating, isTrue);
    controller.exitGame();
    pending.complete(fixturePuzzle(3));
    await started;
    expect(controller.hasGame, isFalse);
    expect(controller.generating, isFalse);
  });

  test('write failures are visible and do not prevent playing', () async {
    final storage = MemoryGameStorage()..failWrites = true;
    final controller = testController(storage);
    addTearDown(controller.dispose);
    await controller.initialize();
    await controller.startGame(3);
    controller.selectCell(0);
    controller.input(1);
    await controller.flush();
    expect(controller.error, contains('could not be saved'));
    expect(controller.game!.grid[0], 1);
    storage.failWrites = false;
    controller.dismissError();
    await controller.flush();
    expect(storage.value, isNotNull);
    expect(controller.error, isNull);
  });

  test(
    'corrupt saved data is reported without preventing a new game',
    () async {
      final storage = MemoryGameStorage()..value = '{broken';
      final controller = testController(storage);
      addTearDown(controller.dispose);
      await controller.initialize();
      expect(controller.ready, isTrue);
      expect(controller.error, isNotNull);
      await controller.startGame(3);
      expect(controller.game, isNotNull);
    },
  );
}
