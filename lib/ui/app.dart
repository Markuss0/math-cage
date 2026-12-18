import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../game/game_session.dart';
import 'board.dart';
import 'palette.dart';

String? get _appFontFamily => switch (defaultTargetPlatform) {
  TargetPlatform.android => 'sans-serif',
  TargetPlatform.windows => 'Segoe UI',
  _ => null,
};

class MathCageApp extends StatelessWidget {
  const MathCageApp({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Math Cage',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      fontFamily: _appFontFamily,
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: backgroundColor,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xff9b87f5),
        brightness: Brightness.dark,
        surface: panelColor,
      ),
      textTheme: ThemeData.dark().textTheme.apply(
        fontFamily: _appFontFamily,
        bodyColor: primaryTextColor,
        displayColor: primaryTextColor,
      ),
      tooltipTheme: const TooltipThemeData(
        waitDuration: Duration(milliseconds: 500),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(44, 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      dialogTheme: const DialogThemeData(backgroundColor: Color(0xff202026)),
    ),
    home: _Home(controller: controller),
  );
}

class _Home extends StatefulWidget {
  const _Home({required this.controller});
  final AppController controller;

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  final FocusNode _keyboardFocus = FocusNode(debugLabel: 'Math Cage keyboard');
  GameSession? _observedGame;
  GameSession? _announcedGame;
  bool _previouslyCompleted = false;

  AppController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    controller.addListener(_observeCompletion);
    _observeCompletion();
  }

  @override
  void didUpdateWidget(_Home oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != controller) {
      oldWidget.controller.removeListener(_observeCompletion);
      _observedGame = null;
      _announcedGame = null;
      controller.addListener(_observeCompletion);
      _observeCompletion();
    }
  }

  @override
  void dispose() {
    controller.removeListener(_observeCompletion);
    _keyboardFocus.dispose();
    super.dispose();
  }

  void _observeCompletion() {
    final game = controller.game;
    if (!identical(game, _observedGame)) {
      _observedGame = game;
      // A completed save is already acknowledged; only a live transition wins.
      _previouslyCompleted = game?.completed ?? false;
      return;
    }
    if (game != null &&
        game.completed &&
        !_previouslyCompleted &&
        !identical(game, _announcedGame)) {
      _announcedGame = game;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(controller.game, game) && game.completed) {
          unawaited(_showCompletion(game));
        }
      });
    }
    _previouslyCompleted = game?.completed ?? false;
  }

  Future<void> _showCompletion(GameSession game) async {
    final newGame = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => Theme(
        data: _puzzleDialogTheme(dialogContext, game.size),
        child: AlertDialog(
          icon: Icon(
            Icons.check_circle_outline_rounded,
            size: 44,
            color: paletteFor(game.size).accent,
          ),
          title: const Text('Solved!'),
          content: Text(
            'Great job! You solved this ${game.size}×${game.size} puzzle '
            'in ${formatDuration(game.elapsedSeconds)}.',
            textAlign: TextAlign.center,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Back to menu'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('New game'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || !identical(controller.game, game)) return;
    if (newGame == true) {
      await _startGame(context, controller, game.size, forceNew: true);
    } else {
      controller.exitGame();
    }
  }

  KeyEventResult _handleKey(FocusNode _, KeyEvent event) {
    final game = controller.game;
    if (game == null ||
        controller.generating ||
        ModalRoute.of(context)?.isCurrent == false ||
        (event is! KeyDownEvent && event is! KeyRepeatEvent)) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final modifier =
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    if (modifier && key == LogicalKeyboardKey.keyZ) {
      if (HardwareKeyboard.instance.isShiftPressed) {
        controller.redo();
      } else {
        controller.undo();
      }
    } else if (modifier && key == LogicalKeyboardKey.keyY) {
      controller.redo();
    } else if (key == LogicalKeyboardKey.escape) {
      controller.exitGame();
    } else if (key == LogicalKeyboardKey.keyN && !modifier) {
      controller.toggleNotes();
    } else if (key == LogicalKeyboardKey.backspace ||
        key == LogicalKeyboardKey.delete) {
      controller.clearSelected();
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      _moveSelection(game, -1);
    } else if (key == LogicalKeyboardKey.arrowRight) {
      _moveSelection(game, 1);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      _moveSelection(game, -game.size);
    } else if (key == LogicalKeyboardKey.arrowDown) {
      _moveSelection(game, game.size);
    } else {
      if (modifier) return KeyEventResult.ignored;
      final value = int.tryParse(event.character ?? key.keyLabel);
      if (value == null || value < 1 || value > game.size) {
        return KeyEventResult.ignored;
      }
      controller.input(value);
    }
    return KeyEventResult.handled;
  }

  void _moveSelection(GameSession game, int delta) {
    if (game.selected < 0) {
      controller.selectCell(0);
      return;
    }
    final next = game.selected + delta;
    if (next < 0 || next >= game.grid.length) return;
    if (delta.abs() == 1 && next ~/ game.size != game.selected ~/ game.size) {
      return;
    }
    controller.selectCell(next);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) => PopScope(
      canPop: !controller.hasGame && !controller.generating,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !controller.generating && controller.hasGame) {
          controller.exitGame();
        }
      },
      child: Scaffold(
        body: Focus(
          focusNode: _keyboardFocus,
          onKeyEvent: _handleKey,
          child: _OriginalSystemFrame(
            child: Stack(
              children: [
                Column(
                  children: [
                    if (controller.error != null)
                      _ErrorBanner(
                        message: controller.error!,
                        dismiss: controller.dismissError,
                      ),
                    Expanded(
                      child: !controller.ready
                          ? const Center(
                              child: CircularProgressIndicator(
                                semanticsLabel: 'Loading saved games',
                              ),
                            )
                          : controller.game == null
                          ? _MenuScreen(controller: controller)
                          : _GameScreen(
                              controller: controller,
                              game: controller.game!,
                              requestKeyboardFocus: _keyboardFocus.requestFocus,
                            ),
                    ),
                  ],
                ),
                if (controller.generating)
                  const Positioned.fill(child: _GeneratingOverlay()),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _startGame(
  BuildContext context,
  AppController controller,
  int size, {
  bool forceNew = false,
}) async {
  try {
    await controller.startGame(size, forceNew: forceNew);
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not create a puzzle. Please try again.'),
        ),
      );
    }
  }
}

class _MenuScreen extends StatelessWidget {
  const _MenuScreen({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      const Positioned.fill(child: _MenuBackground()),
      LayoutBuilder(
        builder: (context, constraints) {
          final viewportWidth = MediaQuery.sizeOf(context).width;
          final phone = viewportWidth <= 420;
          final padding = phone ? 18.0 : 22.0;
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Align(
                alignment: phone ? Alignment.topCenter : Alignment.center,
                child: Padding(
                  padding: EdgeInsets.all(padding),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 620),
                    child: LayoutBuilder(
                      builder: (context, menuConstraints) {
                        final columns = viewportWidth >= 500 ? 3 : 2;
                        final tileWidth =
                            (menuConstraints.maxWidth - 12 * (columns - 1)) /
                            columns;
                        return Stack(
                          children: [
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  height: phone ? 135 : 150,
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const _Kicker('Logic Puzzle'),
                                        const SizedBox(height: 12),
                                        FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.centerLeft,
                                          child: Text(
                                            'Math Cage',
                                            style: TextStyle(
                                              fontSize: phone ? 43.2 : 52,
                                              fontWeight: FontWeight.w800,
                                              height: .95,
                                              letterSpacing: 0,
                                              color: const Color(0xfff5f1e8),
                                              shadows: const [
                                                Shadow(
                                                  color: Color(0x73000000),
                                                  offset: Offset(0, 10),
                                                  blurRadius: 34,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 18),
                                Wrap(
                                  spacing: 12,
                                  runSpacing: 12,
                                  children: [
                                    for (var size = 3; size <= 9; size++)
                                      SizedBox(
                                        width: tileWidth,
                                        child: _SizeCard(
                                          key: ValueKey('size-$size'),
                                          size: size,
                                          compact: phone,
                                          hasSave: controller.savedSizes
                                              .contains(size),
                                          onPressed: () => _startGame(
                                            context,
                                            controller,
                                            size,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                            Positioned(
                              top: 0,
                              right: 0,
                              child: _MenuStatisticsButton(
                                key: const ValueKey('stats-button'),
                                onPressed: () => showDialog<void>(
                                  context: context,
                                  barrierColor: Colors.transparent,
                                  builder: (_) =>
                                      _StatisticsDialog(controller: controller),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ],
  );
}

class _MenuStatisticsButton extends StatelessWidget {
  const _MenuStatisticsButton({super.key, required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Statistics',
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        boxShadow: const [
          BoxShadow(
            color: Color(0x38000000),
            offset: Offset(0, 14),
            blurRadius: 26,
          ),
        ],
      ),
      child: Material(
        color: panelColor,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0x1affffff)),
            gradient: const RadialGradient(
              center: Alignment(.4, -.6),
              radius: .8,
              colors: [Color(0x2e4fd1c5), Color(0x004fd1c5)],
            ),
          ),
          child: InkWell(
            onTap: onPressed,
            child: const SizedBox(
              width: 46,
              height: 46,
              child: Center(
                child: CustomPaint(
                  size: Size(23, 23),
                  painter: _StatisticsIconPainter(),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _StatisticsIconPainter extends CustomPainter {
  const _StatisticsIconPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xffe0e0e0)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.square
      ..style = PaintingStyle.stroke;
    final path = Path()
      ..moveTo(3, 3)
      ..lineTo(3, 21)
      ..lineTo(21, 21)
      ..moveTo(7, 16)
      ..lineTo(7, 11)
      ..moveTo(12, 16)
      ..lineTo(12, 8)
      ..moveTo(17, 16)
      ..lineTo(17, 5);
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    canvas.drawPath(path, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StatisticsIconPainter oldDelegate) => false;
}

class _SizeCard extends StatelessWidget {
  const _SizeCard({
    super.key,
    required this.size,
    required this.compact,
    required this.hasSave,
    required this.onPressed,
  });
  final int size;
  final bool compact;
  final bool hasSave;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = paletteFor(size);
    final miniSize = math.min(size, 5);
    final padding = compact ? 13.0 : 14.0;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final height =
        math
            .max(
              compact ? 120.0 : 132.0,
              padding * 2 + 25.6 * scale + 15.36 * scale + 54,
            )
            .ceilToDouble() +
        1;
    return Semantics(
      label: '${hasSave ? 'Continue' : 'Start'} $size by $size',
      button: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withAlpha(hasSave ? 66 : 56),
              offset: Offset(0, hasSave ? 16 : 14),
              blurRadius: hasSave ? 30 : 26,
            ),
          ],
        ),
        child: Material(
          color: panelColor,
          borderRadius: BorderRadius.circular(8),
          clipBehavior: Clip.antiAlias,
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: hasSave ? palette.accent : palette.accent.withAlpha(107),
                width: hasSave ? 1.5 : 1,
              ),
              gradient: RadialGradient(
                center: const Alignment(.7, -.7),
                radius: .85,
                colors: [
                  palette.accent.withAlpha(46),
                  palette.accent.withAlpha(0),
                ],
              ),
            ),
            child: InkWell(
              onTap: onPressed,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: height),
                child: Padding(
                  padding: EdgeInsets.all(padding),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                '$size'
                                'x$size',
                                style: const TextStyle(
                                  fontSize: 25.6,
                                  fontWeight: FontWeight.w800,
                                  height: 1,
                                  letterSpacing: 0,
                                  color: Color(0xfff5f1e8),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          MediaQuery.withClampedTextScaling(
                            maxScaleFactor: 1.2,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: hasSave ? palette.light : palette.accent,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 5,
                                ),
                                child: Text(
                                  hasSave ? 'CONTINUE' : 'NEW',
                                  style: const TextStyle(
                                    color: backgroundColor,
                                    fontSize: 10.56,
                                    fontWeight: FontWeight.w700,
                                    height: 1,
                                    letterSpacing: 0,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        sizeDescription(size).toUpperCase(),
                        style: const TextStyle(
                          fontSize: 12.8,
                          height: 1.2,
                          letterSpacing: 0,
                          fontWeight: FontWeight.w800,
                          color: secondaryTextColor,
                        ),
                      ),
                      SizedBox(
                        height: 54,
                        width: 54,
                        child: Column(
                          children: [
                            for (var row = 0; row < miniSize; row++)
                              Expanded(
                                child: Row(
                                  children: [
                                    for (
                                      var column = 0;
                                      column < miniSize;
                                      column++
                                    )
                                      Expanded(
                                        child: Container(
                                          margin: EdgeInsets.only(
                                            right: column < miniSize - 1
                                                ? 2
                                                : 0,
                                            bottom: row < miniSize - 1 ? 2 : 0,
                                          ),
                                          decoration: BoxDecoration(
                                            borderRadius: BorderRadius.circular(
                                              2,
                                            ),
                                            color:
                                                (row * miniSize +
                                                            column +
                                                            size) %
                                                        4 ==
                                                    0
                                                ? palette.accent
                                                : Colors.white.withAlpha(33),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GameScreen extends StatelessWidget {
  const _GameScreen({
    required this.controller,
    required this.game,
    required this.requestKeyboardFocus,
  });
  final AppController controller;
  final GameSession game;
  final VoidCallback requestKeyboardFocus;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, viewport) {
      final desktop =
          viewport.maxWidth >= 760 &&
          viewport.maxWidth > viewport.maxHeight * 1.15;
      final availableHeight = viewport.maxHeight;
      return Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: desktop ? 1100 : 600),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 10, bottom: 30),
                  child: _header(),
                ),
                Expanded(
                  child: desktop
                      ? Row(
                          children: [
                            Expanded(child: _board(context, availableHeight)),
                            const SizedBox(width: 32),
                            SizedBox(
                              width: 280,
                              child: SingleChildScrollView(
                                child: _controls(context),
                              ),
                            ),
                          ],
                        )
                      : Column(
                          children: [
                            Expanded(child: _board(context, availableHeight)),
                            Padding(
                              padding: const EdgeInsets.only(bottom: 20),
                              child: _controls(context),
                            ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _header() => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      _ControlButton(
        key: const ValueKey('back-button'),
        icon: Icons.arrow_back,
        tooltip: 'Back to menu',
        onPressed: controller.exitGame,
      ),
      Row(
        children: [
          _ControlButton(
            key: const ValueKey('notes-button'),
            icon: Icons.edit_square,
            tooltip: game.noteMode ? 'Notes on (N)' : 'Notes off (N)',
            selected: game.noteMode,
            accent: paletteFor(game.size).accent,
            onPressed: controller.toggleNotes,
          ),
          const SizedBox(width: 12),
          Container(
            constraints: const BoxConstraints(minWidth: 90),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xff2d2d2d),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xff3d3d3d)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CustomPaint(
                  size: const Size(16, 16),
                  painter: _FeatherIconPainter(
                    Icons.schedule,
                    paletteFor(game.size).light,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${(game.elapsedSeconds ~/ 60).toString().padLeft(2, '0')}:${(game.elapsedSeconds % 60).toString().padLeft(2, '0')}',
                  style: TextStyle(
                    fontSize: 16,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0,
                    color: paletteFor(game.size).light,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ],
  );

  Widget _board(BuildContext context, double viewportHeight) => LayoutBuilder(
    builder: (context, constraints) {
      final desired = math.min(
        560.0,
        math.min(MediaQuery.sizeOf(context).width * .92, viewportHeight * .72),
      );
      final edge = math.min(
        desired,
        math.min(constraints.maxWidth, constraints.maxHeight),
      );
      return Center(
        child: SizedBox(
          width: edge,
          height: edge,
          child: GameBoard(
            game: game,
            onSelect: (index) {
              controller.selectCell(index);
              requestKeyboardFocus();
            },
          ),
        ),
      );
    },
  );

  Widget _controls(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      LayoutBuilder(
        builder: (context, constraints) {
          final scale = math.min(1.0, constraints.maxWidth / 330);
          return Center(
            child: SizedBox(
              width: 330 * scale,
              height: 50 * scale,
              child: FittedBox(
                fit: BoxFit.contain,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _ControlButton(
                      key: const ValueKey('undo-button'),
                      size: 50,
                      radius: 16,
                      icon: Icons.undo,
                      tooltip: 'Undo (Ctrl+Z)',
                      onPressed: game.canUndo ? controller.undo : null,
                      foreground: secondaryTextColor,
                    ),
                    const SizedBox(width: 20),
                    _ControlButton(
                      size: 50,
                      radius: 16,
                      icon: Icons.refresh,
                      tooltip: 'New puzzle',
                      onPressed: () => _newPuzzle(context),
                      foreground: secondaryTextColor,
                    ),
                    const SizedBox(width: 20),
                    Material(
                      color: const Color(0xff2d2d2d),
                      borderRadius: BorderRadius.circular(16),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => _clearBoard(context),
                        child: const SizedBox(
                          width: 120,
                          height: 50,
                          child: Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CustomPaint(
                                    size: Size(18, 18),
                                    painter: _FeatherIconPainter(
                                      Icons.close,
                                      primaryTextColor,
                                    ),
                                  ),
                                  SizedBox(width: 8),
                                  Text(
                                    'CLEAR',
                                    style: TextStyle(
                                      fontSize: 14.4,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 1,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 20),
                    _ControlButton(
                      key: const ValueKey('redo-button'),
                      size: 50,
                      radius: 16,
                      icon: Icons.redo,
                      tooltip: 'Redo (Ctrl+Y)',
                      onPressed: game.canRedo ? controller.redo : null,
                      foreground: secondaryTextColor,
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
      const SizedBox(height: 24),
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Wrap(
          spacing: 12,
          runSpacing: 12,
          alignment: WrapAlignment.center,
          children: [
            for (var value = 1; value <= game.size; value++)
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: const [
                    BoxShadow(color: Color(0x33000000), offset: Offset(0, 4)),
                  ],
                ),
                child: Material(
                  color: paletteFor(game.size).light,
                  borderRadius: BorderRadius.circular(12),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: ValueKey('number-$value'),
                    onTap: () {
                      controller.input(value);
                      requestKeyboardFocus();
                    },
                    child: SizedBox(
                      width: 56,
                      height: 56,
                      child: Center(
                        child: Text(
                          '$value',
                          style: const TextStyle(
                            fontSize: 24,
                            height: 1,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0,
                            color: Colors.black,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ],
  );

  Future<void> _newPuzzle(BuildContext context) async {
    final confirmed = await _confirm(
      context,
      title: 'New puzzle?',
      message: 'Replace this Math Cage puzzle with a new one?',
      confirmLabel: 'New puzzle',
      puzzleSize: game.size,
    );
    if (confirmed && context.mounted) {
      await _startGame(context, controller, game.size, forceNew: true);
    }
  }

  Future<void> _clearBoard(BuildContext context) async {
    if (await _confirm(
      context,
      title: 'Clear the board?',
      message:
          'Remove all entered numbers and notes? You can undo this action.',
      confirmLabel: 'Clear board',
      puzzleSize: game.size,
    )) {
      controller.clearBoard();
    }
  }
}

class _StatisticsDialog extends StatelessWidget {
  const _StatisticsDialog({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final viewport = MediaQuery.sizeOf(context);
    final phone = viewport.width <= 420;
    return SafeArea(
      child: ColoredBox(
        color: const Color(0xf00a0a0c),
        child: Padding(
          padding: EdgeInsets.all(phone ? 12 : 20),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 680,
                maxHeight: phone
                    ? double.infinity
                    : math.min(viewport.height * .92, 820),
              ),
              child: Material(
                color: const Color(0xff202026),
                borderRadius: BorderRadius.circular(8),
                clipBehavior: Clip.antiAlias,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0x1affffff)),
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(18),
                    child: AnimatedBuilder(
                      animation: controller,
                      builder: (context, _) {
                        final stats = controller.statistics;
                        final summary = [
                          _SummaryTile(
                            label: 'SOLVED',
                            value: '${stats.total.solved}',
                          ),
                          _SummaryTile(
                            label: 'BEST TIME',
                            value: formatDuration(stats.total.bestSeconds),
                          ),
                          _SummaryTile(
                            label: 'AVG TIME',
                            value: formatDuration(stats.total.averageSeconds),
                          ),
                        ];
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      _Kicker('Math Cage'),
                                      SizedBox(height: 12),
                                      Text(
                                        'Statistics',
                                        style: TextStyle(
                                          fontSize: 32,
                                          height: 1,
                                          letterSpacing: 0,
                                          color: Color(0xfff5f1e8),
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 16),
                                _ControlButton(
                                  key: const ValueKey('stats-close-button'),
                                  icon: Icons.close,
                                  tooltip: 'Close statistics',
                                  onPressed: () => Navigator.pop(context),
                                ),
                              ],
                            ),
                            const SizedBox(height: 18),
                            if (phone)
                              Column(
                                children: [
                                  for (
                                    var index = 0;
                                    index < summary.length;
                                    index++
                                  ) ...[
                                    if (index > 0) const SizedBox(height: 10),
                                    summary[index],
                                  ],
                                ],
                              )
                            else
                              Row(
                                children: [
                                  for (
                                    var index = 0;
                                    index < summary.length;
                                    index++
                                  ) ...[
                                    if (index > 0) const SizedBox(width: 10),
                                    Expanded(child: summary[index]),
                                  ],
                                ],
                              ),
                            const SizedBox(height: 16),
                            const _StatsTableRow(
                              values: ['SIZE', 'SOLVED', 'BEST', 'AVG TIME'],
                              header: true,
                            ),
                            for (var size = 3; size <= 9; size++) ...[
                              if (size > 3) const SizedBox(height: 8),
                              _StatsTableRow(
                                values: [
                                  '$size'
                                      'x$size',
                                  '${stats.bySize[size]?.solved ?? 0}',
                                  formatDuration(
                                    stats.bySize[size]?.bestSeconds,
                                  ),
                                  formatDuration(
                                    stats.bySize[size]?.averageSeconds,
                                  ),
                                ],
                                accent: paletteFor(size).accent,
                              ),
                            ],
                            const SizedBox(height: 16),
                            Material(
                              color: wrongColor.withAlpha(36),
                              borderRadius: BorderRadius.circular(8),
                              clipBehavior: Clip.antiAlias,
                              child: Ink(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: wrongColor.withAlpha(115),
                                  ),
                                ),
                                child: InkWell(
                                  key: const ValueKey('stats-reset-button'),
                                  onTap: () async {
                                    if (await _confirm(
                                      context,
                                      title: 'Reset statistics?',
                                      message:
                                          'All recorded times and solved-puzzle counts will be removed. Your saved games will stay.',
                                      confirmLabel: 'Reset statistics',
                                    )) {
                                      await controller.resetStats();
                                    }
                                  },
                                  child: const SizedBox(
                                    width: double.infinity,
                                    height: 48,
                                    child: Center(
                                      child: Text(
                                        'RESET STATISTICS',
                                        style: TextStyle(
                                          color: Color(0xffffb1b1),
                                          fontSize: 14.4,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 0,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SummaryTile extends StatelessWidget {
  const _SummaryTile({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    constraints: const BoxConstraints(minHeight: 82),
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: const Color(0xff28282f),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: const Color(0x17ffffff)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: secondaryTextColor,
            fontSize: 11.52,
            height: 1.2,
            fontWeight: FontWeight.w800,
            letterSpacing: 0,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          value,
          style: const TextStyle(
            fontSize: 20.8,
            height: 1.2,
            fontWeight: FontWeight.w800,
            letterSpacing: 0,
            color: Color(0xfff5f1e8),
          ),
        ),
      ],
    ),
  );
}

class _StatsTableRow extends StatelessWidget {
  const _StatsTableRow({
    required this.values,
    this.accent,
    this.header = false,
  });
  final List<String> values;
  final Color? accent;
  final bool header;

  @override
  Widget build(BuildContext context) {
    final phone = MediaQuery.sizeOf(context).width <= 420;
    final gap = phone ? 6.0 : 10.0;
    final row = Container(
      constraints: BoxConstraints(minHeight: header ? 24 : 54),
      padding: EdgeInsets.fromLTRB(
        header ? 12 : 15,
        header ? 0 : 10,
        12,
        header ? 8 : 10,
      ),
      decoration: header
          ? null
          : BoxDecoration(
              color: const Color(0xff28282f),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0x14ffffff)),
              gradient: RadialGradient(
                center: const Alignment(-.9, 0),
                radius: 2.4,
                colors: [accent!.withAlpha(46), accent!.withAlpha(0)],
              ),
            ),
      child: Row(
        children: [
          for (var index = 0; index < values.length; index++) ...[
            if (index > 0) SizedBox(width: gap),
            Expanded(
              flex: phone ? [9, 7, 10, 10][index] : [10, 8, 10, 10][index],
              child: Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    values[index],
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: header
                          ? 11.2
                          : index == 0
                          ? 16.8
                          : phone
                          ? 13.76
                          : 16,
                      height: 1.2,
                      letterSpacing: 0,
                      color: header
                          ? secondaryTextColor
                          : index == 0
                          ? const Color(0xfff5f1e8)
                          : primaryTextColor,
                      fontWeight: header || index == 0
                          ? FontWeight.w800
                          : FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
    if (header) return row;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Stack(
        children: [
          row,
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 4,
            child: ColoredBox(color: accent!),
          ),
        ],
      ),
    );
  }
}

class _ControlButton extends StatelessWidget {
  const _ControlButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.selected = false,
    this.accent,
    this.size = 44,
    this.radius = 12,
    this.foreground = primaryTextColor,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool selected;
  final Color? accent;
  final double size;
  final double radius;
  final Color foreground;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Material(
      color: selected
          ? accent ?? const Color(0xff9b87f5)
          : const Color(0xff2d2d2d),
      borderRadius: BorderRadius.circular(radius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: SizedBox(
          width: size,
          height: size,
          child: Center(
            child: CustomPaint(
              size: const Size(24, 24),
              painter: _FeatherIconPainter(
                icon,
                selected
                    ? const Color(0xff1e1e1e)
                    : onPressed == null
                    ? foreground.withAlpha(85)
                    : foreground,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _Kicker extends StatelessWidget {
  const _Kicker(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Text(
    text.toUpperCase(),
    style: const TextStyle(
      color: Color(0xff4fd1c5),
      fontWeight: FontWeight.w800,
      fontSize: 12.48,
      height: 1.5,
      letterSpacing: 0,
    ),
  );
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.dismiss});
  final String message;
  final VoidCallback dismiss;
  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xff432b31),
    child: Padding(
      padding: const EdgeInsets.only(left: 16, right: 4, top: 4, bottom: 4),
      child: Row(
        children: [
          const Icon(Icons.info_outline, size: 20, color: Color(0xffffb1b1)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(fontSize: 12, color: Color(0xffffd8dd)),
            ),
          ),
          IconButton(
            onPressed: dismiss,
            icon: const Icon(Icons.close_rounded),
            tooltip: 'Dismiss',
          ),
        ],
      ),
    ),
  );
}

class _GeneratingOverlay extends StatelessWidget {
  const _GeneratingOverlay();
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: backgroundColor.withAlpha(240),
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Semantics(
          liveRegion: true,
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 24),
              Text(
                'Creating your puzzle…',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
              SizedBox(height: 8),
              Text(
                'Finding a fresh challenge for you.',
                textAlign: TextAlign.center,
                style: TextStyle(color: secondaryTextColor),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

ThemeData _puzzleDialogTheme(BuildContext context, int size) {
  final theme = Theme.of(context);
  return theme.copyWith(
    colorScheme: theme.colorScheme.copyWith(
      primary: paletteFor(size).light,
      onPrimary: backgroundColor,
    ),
  );
}

Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  int? puzzleSize,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Theme(
        data: puzzleSize == null
            ? Theme.of(dialogContext)
            : _puzzleDialogTheme(dialogContext, puzzleSize),
        child: AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const ValueKey('confirm-action-button'),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(confirmLabel),
            ),
          ],
        ),
      ),
    ) ??
    false;

class _OriginalSystemFrame extends StatelessWidget {
  const _OriginalSystemFrame({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.paddingOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.black,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.white,
        systemNavigationBarDividerColor: Colors.white,
        systemNavigationBarIconBrightness: Brightness.dark,
        systemNavigationBarContrastEnforced: false,
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: backgroundColor),
          if (insets.top > 0)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: insets.top,
              child: const ColoredBox(color: Colors.black),
            ),
          if (insets.bottom > 0)
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              height: insets.bottom,
              child: const ColoredBox(color: Colors.white),
            ),
          SafeArea(child: child),
        ],
      ),
    );
  }
}

class _FeatherIconPainter extends CustomPainter {
  const _FeatherIconPainter(this.icon, this.color);
  final IconData icon;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.butt
      ..strokeJoin = StrokeJoin.miter
      ..style = PaintingStyle.stroke;
    final path = Path();
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    if (icon == Icons.arrow_back) {
      path
        ..moveTo(19, 12)
        ..lineTo(5, 12)
        ..moveTo(12, 19)
        ..lineTo(5, 12)
        ..lineTo(12, 5);
    } else if (icon == Icons.edit_square) {
      path
        ..moveTo(11, 4)
        ..lineTo(4, 4)
        ..arcToPoint(
          const Offset(2, 6),
          radius: const Radius.circular(2),
          clockwise: false,
        )
        ..lineTo(2, 20)
        ..arcToPoint(
          const Offset(4, 22),
          radius: const Radius.circular(2),
          clockwise: false,
        )
        ..lineTo(18, 22)
        ..arcToPoint(
          const Offset(20, 20),
          radius: const Radius.circular(2),
          clockwise: false,
        )
        ..lineTo(20, 13)
        ..moveTo(18.5, 2.5)
        ..cubicTo(19.33, 1.67, 20.67, 1.67, 21.5, 2.5)
        ..cubicTo(22.33, 3.33, 22.33, 4.67, 21.5, 5.5)
        ..lineTo(12, 15)
        ..lineTo(8, 16)
        ..lineTo(9, 12)
        ..close();
    } else if (icon == Icons.undo) {
      path
        ..moveTo(3, 7)
        ..lineTo(3, 13)
        ..lineTo(9, 13)
        ..moveTo(21, 17)
        ..arcToPoint(
          const Offset(12, 8),
          radius: const Radius.circular(9),
          clockwise: false,
        )
        ..arcToPoint(
          const Offset(6, 10.3),
          radius: const Radius.circular(9),
          clockwise: false,
        )
        ..lineTo(3, 13);
    } else if (icon == Icons.redo) {
      path
        ..moveTo(21, 7)
        ..lineTo(21, 13)
        ..lineTo(15, 13)
        ..moveTo(3, 17)
        ..arcToPoint(const Offset(12, 8), radius: const Radius.circular(9))
        ..arcToPoint(const Offset(18, 10.3), radius: const Radius.circular(9))
        ..lineTo(21, 13);
    } else if (icon == Icons.refresh) {
      path
        ..moveTo(21, 12)
        ..arcToPoint(
          const Offset(18.36, 5.64),
          radius: const Radius.circular(9),
          largeArc: true,
        )
        ..moveTo(21, 3)
        ..lineTo(21, 9)
        ..lineTo(15, 9);
    } else if (icon == Icons.schedule) {
      canvas.drawCircle(const Offset(12, 12), 10, paint);
      path
        ..moveTo(12, 6)
        ..lineTo(12, 12)
        ..lineTo(16, 14);
    } else {
      path
        ..moveTo(18, 6)
        ..lineTo(6, 18)
        ..moveTo(6, 6)
        ..lineTo(18, 18);
    }
    canvas.drawPath(path, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FeatherIconPainter oldDelegate) =>
      oldDelegate.icon != icon || oldDelegate.color != color;
}

class _MenuBackground extends StatelessWidget {
  const _MenuBackground();
  @override
  Widget build(BuildContext context) => const Stack(
    fit: StackFit.expand,
    children: [
      ColoredBox(color: backgroundColor),
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0x249b87f5), Color(0x009b87f5)],
            stops: [0, .38],
          ),
        ),
      ),
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomRight,
            end: Alignment.topLeft,
            colors: [Color(0x1a4fd1c5), Color(0x004fd1c5)],
            stops: [0, .34],
          ),
        ),
      ),
      CustomPaint(painter: _BackgroundGridPainter()),
    ],
  );
}

class _BackgroundGridPainter extends CustomPainter {
  const _BackgroundGridPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final horizontal = Paint()
      ..color = const Color(0x09ffffff)
      ..strokeWidth = 1;
    final vertical = Paint()
      ..color = const Color(0x07ffffff)
      ..strokeWidth = 1;
    for (var x = 0.0; x < size.width; x += 46) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), vertical);
    }
    for (var y = 0.0; y < size.height; y += 46) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), horizontal);
    }
  }

  @override
  bool shouldRepaint(_BackgroundGridPainter oldDelegate) => false;
}
