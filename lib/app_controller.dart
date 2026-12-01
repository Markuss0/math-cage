import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'game/game_session.dart';
import 'game/puzzle.dart';

abstract interface class GameStorage {
  Future<String?> read();
  Future<void> write(String value);
}

class PreferencesGameStorage implements GameStorage {
  final SharedPreferencesAsync _preferences = SharedPreferencesAsync();
  static const _key = 'math_cage.flutter.state.v1';

  @override
  Future<String?> read() => _preferences.getString(_key);

  @override
  Future<void> write(String value) => _preferences.setString(_key, value);
}

int _nonnegative(dynamic value) =>
    value is num && value.isFinite ? value.toInt().clamp(0, 1 << 53) : 0;

class StatsBucket {
  StatsBucket({this.solved = 0, this.totalSeconds = 0, this.bestSeconds});

  factory StatsBucket.fromJson(Map<String, dynamic> json) {
    final solved = _nonnegative(json['solved']);
    return StatsBucket(
      solved: solved,
      totalSeconds: solved == 0 ? 0 : _nonnegative(json['totalSeconds']),
      bestSeconds: solved == 0 || json['bestSeconds'] is! num
          ? null
          : _nonnegative(json['bestSeconds']),
    );
  }

  int solved;
  int totalSeconds;
  int? bestSeconds;
  int? get averageSeconds =>
      solved == 0 ? null : (totalSeconds / solved).round();

  void add(int seconds) {
    final safeSeconds = seconds.clamp(0, 1 << 53);
    solved++;
    totalSeconds += safeSeconds;
    final best = bestSeconds;
    bestSeconds = best == null || safeSeconds < best ? safeSeconds : best;
  }

  Map<String, dynamic> toJson() => {
    'solved': solved,
    'totalSeconds': totalSeconds,
    'bestSeconds': bestSeconds,
  };
}

class Statistics {
  Statistics()
    : total = StatsBucket(),
      bySize = {for (var size = 3; size <= 9; size++) size: StatsBucket()};

  factory Statistics.fromJson(Map<String, dynamic> json) {
    final stats = Statistics();
    if (json['total'] case final Map<String, dynamic> bucket) {
      stats.total = StatsBucket.fromJson(bucket);
    }
    if (json['bySize'] case final Map<String, dynamic> sizes) {
      for (var size = 3; size <= 9; size++) {
        if (sizes['$size'] case final Map<String, dynamic> bucket) {
          stats.bySize[size] = StatsBucket.fromJson(bucket);
        }
      }
    }
    return stats;
  }

  StatsBucket total;
  final Map<int, StatsBucket> bySize;

  void add(int size, int seconds) {
    total.add(seconds);
    bySize[size]!.add(seconds);
  }

  Map<String, dynamic> toJson() => {
    'total': total.toJson(),
    'bySize': {
      for (final entry in bySize.entries) '${entry.key}': entry.value.toJson(),
    },
  };
}

class _SavedGame {
  _SavedGame(this.session, {this.statsRecorded = false});
  final GameSession session;
  bool statsRecorded;

  bool get hasProgress =>
      session.grid.any((value) => value != 0) ||
      session.notes.any((notes) => notes.isNotEmpty);

  Map<String, dynamic> toJson() => {
    'session': session.toJson(),
    'statsRecorded': statsRecorded,
  };
}

typedef PuzzleFactory = Future<Puzzle> Function(int size);
Puzzle _generate(int size) => generatePuzzle(size);

class AppController extends ChangeNotifier {
  AppController({
    GameStorage? storage,
    PuzzleFactory? puzzleFactory,
    bool startTimer = true,
  }) : _storage = storage ?? PreferencesGameStorage(),
       _puzzleFactory = puzzleFactory ?? ((size) => compute(_generate, size)),
       _enableTimer = startTimer;

  final GameStorage _storage;
  final PuzzleFactory _puzzleFactory;
  final bool _enableTimer;
  final Map<int, _SavedGame> _saves = {};
  final Stopwatch _stopwatch = Stopwatch();
  Future<void> _pendingWrite = Future<void>.value();
  Timer? _ticker;
  bool _active = true;
  bool _disposed = false;
  bool _initializing = false;
  int _generationId = 0;
  int _elapsedBase = 0;

  bool ready = false;
  bool generating = false;
  String? error;
  GameSession? game;
  Statistics statistics = Statistics();

  bool get hasGame => game != null;
  List<int> get savedSizes =>
      _saves.entries
          .where((entry) => entry.value.hasProgress)
          .map((entry) => entry.key)
          .toList()
        ..sort();

  Future<void> initialize() async {
    if (ready || _initializing) return;
    _initializing = true;
    try {
      final saved = await _storage.read();
      if (saved != null) {
        final json = jsonDecode(saved);
        if (json is! Map<String, dynamic> || json['version'] != 1) {
          throw const FormatException('Unsupported save format');
        }
        if (json['statistics'] case final Map<String, dynamic> stats) {
          statistics = Statistics.fromJson(stats);
        }
        if (json['saves'] case final Map<String, dynamic> saves) {
          for (var size = 3; size <= 9; size++) {
            if (saves['$size'] case final Map<String, dynamic> record) {
              try {
                final session = GameSession.fromJson(
                  Map<String, dynamic>.from(record['session'] as Map),
                );
                if (session.size == size) {
                  _saves[size] = _SavedGame(
                    session,
                    statsRecorded: record['statsRecorded'] == true,
                  );
                }
              } on Object {
                error =
                    'One saved puzzle could not be restored. Other saves are available.';
              }
            }
          }
        }
      }
    } on Object {
      error =
          'Saved progress could not be loaded. You can still start a new game.';
    }
    if (_disposed) return;
    ready = true;
    _initializing = false;
    _notify();
  }

  Future<void> startGame(int size, {bool forceNew = false}) async {
    if (!ready || generating || size < 3 || size > 9) return;
    _pauseClock();
    _saveCurrent();
    final generation = ++_generationId;
    final saved = forceNew ? null : _saves[size];
    if (saved != null && saved.hasProgress) {
      game = saved.session;
      _startClock();
      _notify();
      return;
    }
    generating = true;
    error = null;
    _notify();
    try {
      final puzzle = await _puzzleFactory(size);
      if (_disposed || generation != _generationId) return;
      game = GameSession(puzzle: puzzle);
      _saves[size] = _SavedGame(game!);
      _startClock();
      _scheduleSave();
    } on Object {
      if (!_disposed && generation == _generationId) {
        error = 'This puzzle could not be created. Please try again.';
        _startClock();
      }
    } finally {
      if (!_disposed && generation == _generationId) {
        generating = false;
        _notify();
      }
    }
  }

  void exitGame() {
    _pauseClock();
    _saveCurrent();
    _generationId++;
    generating = false;
    game = null;
    _scheduleSave();
    _notify();
  }

  void selectCell(int index) {
    final session = game;
    if (session == null || index < 0 || index >= session.size * session.size) {
      return;
    }
    session.selected = index;
    _notify();
  }

  void toggleNotes() {
    final session = game;
    if (session == null) return;
    session.noteMode = !session.noteMode;
    _scheduleSave();
    _notify();
  }

  void input(int value) => _edit((session) => session.input(value));
  void clearSelected() => _edit((session) => session.clearSelected());
  void clearBoard() => _edit((session) => session.clearBoard());
  void undo() => _edit((session) => session.undo());
  void redo() => _edit((session) => session.redo());

  void _edit(void Function(GameSession) edit) {
    final session = game;
    if (session == null || generating) return;
    _updateElapsed();
    final wasCompleted = session.completed;
    edit(session);
    final record = _saves[session.size];
    if (session.completed) {
      _pauseClock();
      if (record != null && !record.statsRecorded) {
        statistics.add(session.size, session.elapsedSeconds);
        record.statsRecorded = true;
      }
    } else if (wasCompleted) {
      _startClock();
    }
    _saveCurrent();
    _scheduleSave();
    _notify();
  }

  Future<void> resetStats() async {
    statistics = Statistics();
    _notify();
    await _persistSafely();
  }

  void dismissError() {
    error = null;
    _notify();
  }

  void setActive(bool active) {
    if (_active == active) return;
    _active = active;
    if (active) {
      _startClock();
    } else {
      _pauseClock();
      _saveCurrent();
      _scheduleSave();
    }
    _notify();
  }

  void _startClock() {
    _ticker?.cancel();
    _stopwatch.stop();
    _stopwatch.reset();
    _elapsedBase = game?.elapsedSeconds ?? 0;
    if (!_enableTimer || !_active || game == null || game!.completed) return;
    _stopwatch.start();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      _updateElapsed();
      if ((game?.elapsedSeconds ?? 0) % 5 == 0) _scheduleSave();
      _notify();
    });
  }

  void _updateElapsed() {
    if (_enableTimer && game != null && _stopwatch.isRunning) {
      game!.elapsedSeconds = _elapsedBase + _stopwatch.elapsed.inSeconds;
    }
  }

  void _pauseClock() {
    _updateElapsed();
    _stopwatch.stop();
    _ticker?.cancel();
    _ticker = null;
  }

  void _saveCurrent() {
    final session = game;
    if (session == null) return;
    _saves.putIfAbsent(session.size, () => _SavedGame(session));
  }

  void _scheduleSave() => unawaited(_persistSafely());

  Future<void> _persistSafely() async {
    if (!ready || _disposed) return;
    _saveCurrent();
    final snapshot = jsonEncode({
      'version': 1,
      'statistics': statistics.toJson(),
      'saves': {
        for (final entry in _saves.entries)
          '${entry.key}': entry.value.toJson(),
      },
    });
    final write = _pendingWrite.then((_) => _storage.write(snapshot));
    // Keep the queue usable after a failed write, while reporting the failure.
    _pendingWrite = write.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    try {
      await write;
    } on Object {
      error =
          'Progress could not be saved on this device. Please check available storage.';
      _notify();
    }
  }

  Future<void> flush() async {
    _updateElapsed();
    await _persistSafely();
    await _pendingWrite;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generationId++;
    _ticker?.cancel();
    _stopwatch.stop();
    super.dispose();
  }
}
