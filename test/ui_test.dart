import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kenken/ui/app.dart';

import 'support.dart';

void main() {
  for (final viewport in [
    const Size(360, 800),
    const Size(320, 640),
    const Size(1280, 720),
  ]) {
    testWidgets('menu, statistics and 9x9 board fit $viewport', (tester) async {
      tester.view.physicalSize = viewport;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      if (viewport.width == 320) {
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }
      final controller = testController(MemoryGameStorage());
      await controller.initialize();
      await tester.pumpWidget(MathCageApp(controller: controller));
      await tester.pumpAndSettle();
      expect(find.text('Math Cage'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('stats-button')));
      await tester.pumpAndSettle();
      expect(find.text('Statistics'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Close statistics'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('size-9')));
      await tester.tap(find.byKey(const ValueKey('size-9')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('game-board')), findsOneWidget);
      expect(find.byKey(const ValueKey('number-9')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    });
  }

  testWidgets('touch and keyboard input, notes, undo, redo and resume', (
    tester,
  ) async {
    final controller = testController(MemoryGameStorage());
    await controller.initialize();
    await tester.pumpWidget(MathCageApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('size-3')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('cell-0')));
    await tester.tap(find.byKey(const ValueKey('number-1')));
    await tester.pump();
    expect(controller.game!.grid[0], 1);
    await tester.tap(find.byKey(const ValueKey('notes-button')));
    await tester.tap(find.byKey(const ValueKey('cell-1')));
    await tester.tap(find.byKey(const ValueKey('number-2')));
    await tester.pump();
    expect(controller.game!.notes[1], {2});
    await tester.tap(find.byKey(const ValueKey('undo-button')));
    await tester.pump();
    expect(controller.game!.notes[1], isEmpty);
    await tester.tap(find.byKey(const ValueKey('redo-button')));
    await tester.pump();
    expect(controller.game!.notes[1], {2});
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2, character: '2');
    await tester.pump();
    expect(controller.game!.grid[1], 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();
    expect(controller.game!.grid[1], 0);
    await tester.tap(find.byKey(const ValueKey('back-button')));
    await tester.pumpAndSettle();
    expect(find.text('CONTINUE'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('size-3')));
    await tester.pumpAndSettle();
    expect(controller.game!.grid[0], 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('solving shows a completion dialog and records statistics', (
    tester,
  ) async {
    final controller = testController(MemoryGameStorage());
    await controller.initialize();
    await tester.pumpWidget(MathCageApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('size-3')));
    await tester.pumpAndSettle();
    for (var cell = 0; cell < 9; cell++) {
      controller.selectCell(cell);
      controller.input(controller.game!.puzzle.solution[cell]);
    }
    await tester.pumpAndSettle();
    expect(find.text('Solved!'), findsOneWidget);
    expect(controller.statistics.total.solved, 1);
    await tester.tap(find.text('Back to menu'));
    await tester.pumpAndSettle();
    expect(controller.hasGame, isFalse);
    expect(find.text('CONTINUE'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('size-3')));
    await tester.pumpAndSettle();
    expect(find.text('Solved!'), findsNothing);
    expect(controller.game!.grid, everyElement(0));
    expect(controller.game!.completed, isFalse);
    expect(controller.game!.canUndo, isFalse);
    expect(controller.statistics.total.solved, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });
}
