import 'dart:collection';

import 'puzzle.dart';

/// Mutable play state with deep snapshots; the app owns timers and persistence.
class GameSession {
  GameSession({required this.puzzle})
    : _grid = List<int>.filled(puzzle.size * puzzle.size, 0),
      _notes = List.generate(puzzle.size * puzzle.size, (_) => <int>{}) {
    _history.add(_capture());
  }

  factory GameSession.fromJson(Map<String, dynamic> json) {
    if (json['version'] != 1 || json['puzzle'] is! Map) {
      throw const FormatException('Unsupported saved game.');
    }
    final puzzle = Puzzle.fromJson(
      Map<String, dynamic>.from(json['puzzle'] as Map),
    );
    final session = GameSession(puzzle: puzzle);
    session._grid = _readGrid(json['grid'], puzzle.size);
    session._notes = _readNotes(json['notes'], puzzle.size);
    session.selected = json['selected'] is int ? json['selected'] as int : -1;
    session.noteMode = json['noteMode'] == true;
    session.elapsedSeconds = json['elapsedSeconds'] is int
        ? json['elapsedSeconds'] as int
        : 0;

    // History is optional recovery metadata: malformed entries must not discard
    // a valid current board. Never trust an old history pointer over that board.
    final rawHistory = json['history'];
    final restoredHistory = <_Snapshot>[];
    if (rawHistory is List) {
      for (final raw in rawHistory.take(_historyLimit)) {
        if (raw is! Map) continue;
        try {
          restoredHistory.add(
            _Snapshot(
              _readGrid(raw['grid'], puzzle.size),
              _readNotes(raw['notes'], puzzle.size),
            ),
          );
        } on FormatException {
          // Keep valid progress even when one undo entry is corrupt.
        }
      }
    }
    final rawStep = json['historyStep'];
    final step = rawStep is int ? rawStep : restoredHistory.length - 1;
    if (restoredHistory.isNotEmpty &&
        step >= 0 &&
        step < restoredHistory.length &&
        restoredHistory[step].matches(session._capture())) {
      session._history
        ..clear()
        ..addAll(restoredHistory);
      session._historyStep = step;
    } else {
      session._history
        ..clear()
        ..add(session._capture());
      session._historyStep = 0;
    }
    return session;
  }

  static const _historyLimit = 300;
  final Puzzle puzzle;
  List<int> _grid;
  List<Set<int>> _notes;
  final List<_Snapshot> _history = [];
  int _historyStep = 0;
  int _selected = -1;
  int _elapsedSeconds = 0;
  bool noteMode = false;

  int get size => puzzle.size;
  List<int> get grid => UnmodifiableListView(_grid);
  List<Set<int>> get notes => List<Set<int>>.unmodifiable([
    for (final cell in _notes) Set<int>.unmodifiable(cell),
  ]);
  int get selected => _selected;
  set selected(int value) =>
      _selected = value >= 0 && value < _grid.length ? value : -1;
  int get elapsedSeconds => _elapsedSeconds;
  set elapsedSeconds(int value) => _elapsedSeconds = value < 0 ? 0 : value;
  bool get completed => puzzle.isSolved(_grid);
  bool get canUndo => _historyStep > 0;
  bool get canRedo => _historyStep < _history.length - 1;
  bool get hasProgress =>
      _grid.any((value) => value != 0) || _notes.any((cell) => cell.isNotEmpty);

  void input(int value) {
    if (_selected < 0 || value < 1 || value > size || completed) return;
    if (noteMode) {
      if (!_notes[_selected].add(value)) _notes[_selected].remove(value);
    } else {
      _grid[_selected] = _grid[_selected] == value ? 0 : value;
      if (_grid[_selected] != 0) _notes[_selected].clear();
    }
    _record();
  }

  void clearSelected() {
    if (_selected < 0 || completed) return;
    _grid[_selected] = 0;
    _notes[_selected].clear();
    _record();
  }

  void clearBoard() {
    if (completed) return;
    _grid = List<int>.filled(size * size, 0);
    _notes = List.generate(size * size, (_) => <int>{});
    _record();
  }

  void undo() {
    if (!canUndo) return;
    _historyStep--;
    _restore(_history[_historyStep]);
  }

  void redo() {
    if (!canRedo) return;
    _historyStep++;
    _restore(_history[_historyStep]);
  }

  Map<String, dynamic> toJson() => {
    'version': 1,
    'puzzle': puzzle.toJson(),
    'grid': List<int>.of(_grid),
    'notes': [for (final cell in _notes) cell.toList()..sort()],
    'selected': selected,
    'noteMode': noteMode,
    'elapsedSeconds': elapsedSeconds,
    'history': [for (final state in _history) state.toJson()],
    'historyStep': _historyStep,
  };

  _Snapshot _capture() => _Snapshot(_grid, _notes);

  void _restore(_Snapshot state) {
    _grid = List<int>.of(state.grid);
    _notes = [for (final cell in state.notes) Set<int>.of(cell)];
  }

  void _record() {
    final state = _capture();
    if (_history[_historyStep].matches(state)) return;
    if (canRedo) _history.removeRange(_historyStep + 1, _history.length);
    _history.add(state);
    if (_history.length > _historyLimit) _history.removeAt(0);
    _historyStep = _history.length - 1;
  }
}

class _Snapshot {
  _Snapshot(List<int> grid, List<Set<int>> notes)
    : grid = List<int>.of(grid),
      notes = [for (final cell in notes) Set<int>.of(cell)];

  final List<int> grid;
  final List<Set<int>> notes;

  bool matches(_Snapshot other) {
    if (grid.length != other.grid.length) return false;
    for (var index = 0; index < grid.length; index++) {
      if (grid[index] != other.grid[index] ||
          notes[index].length != other.notes[index].length ||
          !notes[index].containsAll(other.notes[index])) {
        return false;
      }
    }
    return true;
  }

  Map<String, dynamic> toJson() => {
    'grid': List<int>.of(grid),
    'notes': [for (final cell in notes) cell.toList()..sort()],
  };
}

List<int> _readGrid(Object? raw, int size) {
  if (raw is! List ||
      raw.length != size * size ||
      raw.any((value) => value is! int || value < 0 || value > size)) {
    throw const FormatException('Invalid saved grid.');
  }
  return raw.cast<int>().toList();
}

List<Set<int>> _readNotes(Object? raw, int size) {
  if (raw is! List || raw.length != size * size) {
    throw const FormatException('Invalid saved notes.');
  }
  final notes = <Set<int>>[];
  for (final cell in raw) {
    if (cell is! List ||
        cell.any((value) => value is! int || value < 1 || value > size)) {
      throw const FormatException('Invalid saved note.');
    }
    notes.add(cell.cast<int>().toSet());
  }
  return notes;
}
