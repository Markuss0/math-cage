import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../game/game_session.dart';
import 'palette.dart';

class GameBoard extends StatelessWidget {
  const GameBoard({super.key, required this.game, required this.onSelect});

  final GameSession game;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final palette = paletteFor(game.size);
    final grid = game.grid;
    final notes = game.notes;
    final cageForCell = List<int>.filled(game.size * game.size, -1);
    final labels = <int, String>{};
    for (var cageIndex = 0; cageIndex < game.puzzle.cages.length; cageIndex++) {
      final cage = game.puzzle.cages[cageIndex];
      if (cage.cells.isEmpty) continue;
      labels[cage.cells.reduce(math.min)] = cage.label.replaceAll('×', 'x');
      for (final cell in cage.cells) {
        cageForCell[cell] = cageIndex;
      }
    }
    final conflicts = game.puzzle.conflictingCells(grid);
    final selectedValue = game.selected >= 0 ? grid[game.selected] : 0;
    return AspectRatio(
      key: const ValueKey('game-board'),
      aspectRatio: 1,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final cellSide = constraints.maxWidth / game.size;
          final numberSize = const <int, double>{
            3: 38.4,
            4: 34.4,
            5: 31.2,
            6: 28,
            7: 24,
            8: 20.8,
            9: 18.4,
          }[game.size]!;
          final labelSize = const <int, double>{
            3: 13.12,
            4: 12.16,
            5: 11.2,
            6: 10.24,
            7: 9.28,
            8: 8.32,
            9: 7.68,
          }[game.size]!;
          final labelHeight = math.min(
            MediaQuery.textScalerOf(context).scale(labelSize),
            cellSide / 3,
          );
          final notesTop = 3 + labelHeight + 3;
          return DecoratedBox(
            decoration: BoxDecoration(color: const Color(0xff1b1b20)),
            child: Stack(
              children: [
                for (var index = 0; index < grid.length; index++)
                  Positioned(
                    left: (index % game.size) * cellSide,
                    top: (index ~/ game.size) * cellSide,
                    width: cellSide,
                    height: cellSide,
                    child: Semantics(
                      label:
                          'Row ${index ~/ game.size + 1}, '
                          'column ${index % game.size + 1}'
                          '${labels[index] == null ? '' : ', cage ${labels[index]}'}'
                          '${grid[index] == 0 ? ', empty' : ', ${grid[index]}'}',
                      button: true,
                      selected: game.selected == index,
                      child: Material(
                        color: game.selected == index
                            ? palette.selected
                            : conflicts.contains(index)
                            ? wrongColor.withAlpha(45)
                            : selectedValue != 0 && grid[index] == selectedValue
                            ? const Color(0xff333344)
                            : const Color(0xff1b1b20),
                        child: InkWell(
                          key: ValueKey('cell-$index'),
                          onTap: () => onSelect(index),
                          canRequestFocus: false,
                          splashColor: palette.accent.withAlpha(40),
                          child: ExcludeSemantics(
                            child: Stack(
                              children: [
                                if (grid[index] != 0)
                                  Positioned.fill(
                                    top: 0,
                                    child: Center(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          '${grid[index]}',
                                          style: TextStyle(
                                            fontSize: numberSize,
                                            height: 1,
                                            fontWeight: FontWeight.w700,
                                            color: conflicts.contains(index)
                                                ? wrongColor
                                                : palette.light,
                                          ),
                                        ),
                                      ),
                                    ),
                                  )
                                else if (notes[index].isNotEmpty)
                                  Positioned.fill(
                                    top: notesTop,
                                    left: 2,
                                    right: 2,
                                    bottom: 2,
                                    child: _Notes(
                                      size: game.size,
                                      notes: notes[index],
                                    ),
                                  ),
                                if (labels.containsKey(index))
                                  Positioned(
                                    top: 3,
                                    left: 5,
                                    right: 3,
                                    height: labelHeight,
                                    child: Align(
                                      alignment: Alignment.topLeft,
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.topLeft,
                                        child: Text(
                                          labels[index]!,
                                          maxLines: 1,
                                          style: TextStyle(
                                            color: secondaryTextColor,
                                            fontSize: labelSize,
                                            height: 1,
                                            fontWeight: FontWeight.w400,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _CagePainter(
                        size: game.size,
                        cageForCell: cageForCell,
                        color: palette.accent,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Notes extends StatelessWidget {
  const _Notes({required this.size, required this.notes});
  final int size;
  final Set<int> notes;

  @override
  Widget build(BuildContext context) {
    final columns = size <= 4 ? 2 : 3;
    final rows = (size / columns).ceil();
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        children: [
          for (var row = 0; row < rows; row++)
            Expanded(
              child: Row(
                children: [
                  for (var column = 0; column < columns; column++)
                    Expanded(
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            notes.contains(row * columns + column + 1)
                                ? '${row * columns + column + 1}'
                                : '',
                            style: TextStyle(
                              color: secondaryTextColor,
                              fontSize: const <int, double>{
                                3: 13.12,
                                4: 11.52,
                                5: 10.24,
                                6: 9.28,
                                7: 8,
                                8: 7.36,
                                9: 6.72,
                              }[size]!,
                              height: 1,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _CagePainter extends CustomPainter {
  const _CagePainter({
    required this.size,
    required this.cageForCell,
    required this.color,
  });

  final int size;
  final List<int> cageForCell;
  final Color color;

  @override
  void paint(Canvas canvas, Size dimensions) {
    final cell = dimensions.width / size;
    final thin = Paint()
      ..color = const Color(0xff4a4a4a)
      ..strokeWidth = 2;
    for (var line = 1; line < size; line++) {
      canvas.drawLine(
        Offset(line * cell, 0),
        Offset(line * cell, dimensions.height),
        thin,
      );
      canvas.drawLine(
        Offset(0, line * cell),
        Offset(dimensions.width, line * cell),
        thin,
      );
    }
    final thick = Paint()
      ..color = color
      ..strokeWidth = 4
      ..style = PaintingStyle.stroke;
    for (var row = 0; row < size; row++) {
      for (var column = 0; column < size; column++) {
        final index = row * size + column;
        if (row > 0 && cageForCell[index] != cageForCell[index - size]) {
          canvas.drawLine(
            Offset(column * cell, row * cell),
            Offset((column + 1) * cell, row * cell),
            thick,
          );
        }
        if (column > 0 && cageForCell[index] != cageForCell[index - 1]) {
          canvas.drawLine(
            Offset(column * cell, row * cell),
            Offset(column * cell, (row + 1) * cell),
            thick,
          );
        }
      }
    }
    canvas.drawRect(
      Rect.fromLTWH(2, 2, dimensions.width - 4, dimensions.height - 4),
      thick,
    );
  }

  @override
  bool shouldRepaint(_CagePainter oldDelegate) =>
      oldDelegate.size != size ||
      oldDelegate.color != color ||
      !_sameCells(oldDelegate.cageForCell, cageForCell);

  bool _sameCells(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
