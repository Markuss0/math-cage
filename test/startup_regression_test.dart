import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kenken/app_controller.dart';
import 'package:kenken/main.dart' as app_entry;
import 'package:material_ui/material_ui.dart';

import 'support.dart';

class _DelayedStorage implements GameStorage {
  final initialRead = Completer<String?>();
  String? savedValue;

  @override
  Future<String?> read() => initialRead.future;

  @override
  Future<void> write(String value) async => savedValue = value;
}

void _phoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(576, 1280);
  tester.view.devicePixelRatio = 1.5;
  tester.view.padding = const FakeViewPadding(top: 60, bottom: 72);
  tester.view.viewPadding = const FakeViewPadding(top: 60, bottom: 72);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPadding);
  addTearDown(tester.view.resetViewPadding);
  addTearDown(tester.view.resetViewInsets);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
}

void main() {
  testWidgets('cold bootstrap survives focus, metrics, lifecycle and dialogs', (
    tester,
  ) async {
    _phoneViewport(tester);
    final storage = _DelayedStorage();
    final controller = AppController(
      storage: storage,
      puzzleFactory: (size) async => fixturePuzzle(size),
      startTimer: false,
    );

    final booting = app_entry.bootstrap(controller: controller);
    await tester.pump();
    expect(controller.ready, isFalse);
    expect(find.byKey(const ValueKey('stats-button')), findsNothing);

    // Android can report display metrics while the first preferences read is
    // still pending. No partially mounted focus tree should be exposed here.
    tester.view.viewInsets = const FakeViewPadding(bottom: 360);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    await tester.pump();
    storage.initialRead.complete(null);
    await booting;
    tester.view.viewInsets = const FakeViewPadding();
    await tester.pumpAndSettle();

    expect(controller.ready, isTrue);
    expect(find.byKey(const ValueKey('stats-button')), findsOneWidget);
    expect(tester.takeException(), isNull);

    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
      await tester.pump();
      expect(tester.takeException(), isNull);
    }

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    tester.platformDispatcher.textScaleFactorTestValue = 1;
    tester.view.padding = const FakeViewPadding(top: 40, bottom: 48);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('size-3')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Keep a single real runApp/bootstrap per test engine. Repeating runApp
    // across separate fake-clock tests can itself invalidate ticker epochs.
    for (var iteration = 0; iteration < 6; iteration++) {
      final size = 3 + iteration % 3;
      await tester.ensureVisible(find.byKey(ValueKey('size-$size')));
      await tester.tap(find.byKey(ValueKey('size-$size')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cell-0')));
      final previousValue = controller.game!.grid[0];
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1, character: '1');
      await tester.pump();
      expect(controller.game!.grid[0], previousValue == 1 ? 0 : 1);

      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      tester.view.viewInsets = const FakeViewPadding();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const ValueKey('back-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('stats-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('stats-close-button')), findsOneWidget);

      if (iteration == 2) {
        await tester.ensureVisible(
          find.byKey(const ValueKey('stats-reset-button')),
        );
        await tester.tap(find.byKey(const ValueKey('stats-reset-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('confirm-action-button')));
        await tester.pumpAndSettle();
      }

      tester.platformDispatcher.textScaleFactorTestValue = iteration.isEven
          ? 1.2
          : 1;
      await tester.pump();
      await tester.ensureVisible(
        find.byKey(const ValueKey('stats-close-button')),
      );
      await tester.tap(find.byKey(const ValueKey('stats-close-button')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    await controller.flush();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
