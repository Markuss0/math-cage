import 'dart:convert';

import 'package:test/test.dart';
import 'package:kenken/game/game_session.dart';
import 'package:kenken/game/puzzle.dart';

Puzzle _rowSumPuzzle() => Puzzle(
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

GameSession _session() => GameSession(puzzle: _rowSumPuzzle());

void main() {
  test(
    'selection, repeated numbers, notes, and erasing behave like the app',
    () {
      final session = _session();
      session.input(1);
      expect(session.grid, everyElement(0));
      session.selected = 0;
      session.input(2);
      expect(session.grid[0], 2);
      session.input(2);
      expect(session.grid[0], 0);
      session.noteMode = true;
      session.input(1);
      session.input(3);
      session.input(1);
      expect(session.notes[0], {3});
      session.noteMode = false;
      session.input(1);
      expect(session.notes[0], isEmpty);
      session.clearSelected();
      expect(session.grid[0], 0);
      expect(session.hasProgress, isFalse);
    },
  );

  test('undo and redo restore independent deep snapshots of notes', () {
    final session = _session()..selected = 2;
    session.noteMode = true;
    session.input(1);
    session.input(2);
    session.undo();
    expect(session.notes[2], {1});
    session.undo();
    expect(session.notes[2], isEmpty);
    session.redo();
    expect(session.notes[2], {1});
    session.input(3);
    expect(session.notes[2], {1, 3});
    expect(session.canRedo, isFalse);
  });

  test('JSON round-trip preserves progress, elapsed time, and redo branch', () {
    final session = _session()..selected = 0;
    session.input(1);
    session.selected = 1;
    session.noteMode = true;
    session.input(2);
    session.input(3);
    session.undo();
    session.elapsedSeconds = 123;
    final json =
        jsonDecode(jsonEncode(session.toJson())) as Map<String, dynamic>;
    final restored = GameSession.fromJson(json);
    expect(restored.grid[0], 1);
    expect(restored.notes[1], {2});
    expect(restored.elapsedSeconds, 123);
    expect(restored.selected, 1);
    expect(restored.noteMode, isTrue);
    expect(restored.canRedo, isTrue);
    restored.redo();
    expect(restored.notes[1], {2, 3});
    expect(session.notes[1], {2});
  });

  test('clear-board can be undone without deleting the elapsed time', () {
    final session = _session()..selected = 0;
    session.input(1);
    session.elapsedSeconds = 50;
    session.clearBoard();
    expect(session.grid, everyElement(0));
    session.undo();
    expect(session.grid[0], 1);
    expect(session.elapsedSeconds, 50);
  });

  test('valid alternative completion is accepted, and undo reopens it', () {
    final session = _session();
    final alternative = [3, 2, 1, 1, 3, 2, 2, 1, 3];
    for (var cell = 0; cell < alternative.length; cell++) {
      session.selected = cell;
      session.input(alternative[cell]);
    }
    expect(session.completed, isTrue);
    session.input(1);
    expect(session.grid, alternative);
    session.undo();
    expect(session.completed, isFalse);
    expect(session.grid.last, 0);
    session.redo();
    expect(session.completed, isTrue);
  });

  test('corrupt optional history does not lose a valid current game', () {
    final session = _session()..selected = 0;
    session.input(1);
    final json = session.toJson();
    json['history'] = [
      null,
      {'grid': [], 'notes': []},
    ];
    json['historyStep'] = 1000;
    final restored = GameSession.fromJson(json);
    expect(restored.grid[0], 1);
    expect(restored.canUndo, isFalse);
    restored.selected = 999;
    restored.elapsedSeconds = -10;
    expect(restored.selected, -1);
    expect(restored.elapsedSeconds, 0);
  });

  test(
    'invalid board data is rejected rather than silently changing progress',
    () {
      final json = _session().toJson();
      json['grid'] = [99];
      expect(() => GameSession.fromJson(json), throwsFormatException);
    },
  );
}
